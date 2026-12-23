"""Discover review skills, plan a delivery, or check a PR/MR description from stdin."""

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path


def discover(project):
    seen = set()
    for base in (project, Path.home()):
        for directory in (".agents", ".claude", ".factory", ".codex"):
            root = base / directory / "skills"
            for pattern in ("*/SKILL.md", ".system/*/SKILL.md"):
                for path in sorted(root.glob(pattern)):
                    try:
                        if not path.is_file() or path.resolve() in seen:
                            continue
                        with path.open(encoding="utf-8") as stream:
                            header = stream.read(4096).split("\n---", 1)[0]
                        seen.add(path.resolve())
                    except (OSError, UnicodeError, RuntimeError):
                        print(f"无法读取 {path}", file=sys.stderr)
                        continue
                    if re.search(
                        r"(^|[-_])review($|[-_])", path.parent.name, re.IGNORECASE
                    ) or re.search(
                        r"code[ -]review|review of a .*code change|代码审[核查]|代码评审",
                        header,
                        re.IGNORECASE,
                    ):
                        print(path)


def exemptions(text):
    entries = set()
    for n, raw in enumerate(text.splitlines(), 1):
        path = raw.strip()
        if not path or path.startswith("#"):
            continue
        parts = path.split("/")
        if path.endswith("/"):
            parts.pop()
        if (
            any(part in {"", ".", ".."} for part in parts)
            or any(c in path for c in "*?[]\\")
            or any(ord(c) < 32 for c in path)
        ):
            sys.exit(f"review-exempt 第 {n} 行不是有效的仓库相对路径")
        entries.add(path)
    return entries


def git(*args):
    return subprocess.check_output(["git", *args])


def delivery(base, head):
    """只取目标提交中的策略、风险脚本和规则。按整个待交付差异判定。"""
    base = (
        git("rev-parse", "--verify", "--end-of-options", base + "^{commit}")
        .decode()
        .strip()
    )
    start = git("merge-base", base, head).decode().strip()
    files = git("diff", "--no-renames", "--name-only", "-z", start, head, "--")
    paths = [os.fsdecode(p) for p in files.split(b"\0") if p]
    if not paths:
        sys.exit("无待交付差异，请核对目标和源提交")
    policy = ".agent-kit/branches.json"
    if not git("ls-tree", base, "--", policy):
        print("目标尚无交付策略，按严格模式审核")
        return True
    mode = json.loads(git("show", f"{base}:{policy}")).get("review_mode", "strict")
    if mode not in ("light", "adaptive", "strict"):
        sys.exit("目标分支 review_mode 无效")
    allow = ".agent-kit/review-exempt"
    if not git("ls-tree", base, "--", allow):
        print("目标尚无白名单配置，按严格模式审核")
        return True
    entries = exemptions(git("show", f"{base}:{allow}").decode())
    with tempfile.TemporaryDirectory() as tmp:
        risk = Path(tmp) / "risk"
        risk.write_bytes(git("show", f"{base}:scripts/risk"))
        env = os.environ.copy()
        for key, name in (
            ("AGENT_KIT_RISK_RULES", "risk-paths"),
            ("AGENT_KIT_LOCAL_RULES", "risk-paths.local"),
        ):
            path = Path(tmp) / name
            path.write_bytes(git("show", f"{base}:.agent-kit/{name}"))
            env[key] = str(path)
        level = subprocess.check_output(
            ["bash", str(risk), "--base", base, "--level-at", head], env=env, text=True
        ).strip()
    if level not in ("0", "1", "2"):
        sys.exit("无法确定交付风险")
    # 审核机制自身的修改不能依靠项目路径规则降低要求。
    critical = any(
        p.startswith(
            (
                ".agent-kit/",
                ".github/",
                ".gitlab/",
                ".githooks/",
                ".agents/skills/",
                ".claude/skills/",
            )
        )
        or p in {"scripts/review.py", "scripts/risk", ".gitlab-ci.yml"}
        for p in paths
    )
    high = level == "2" or critical
    directories = tuple(entry for entry in entries if entry.endswith("/"))
    exempt = not high and all(p in entries or p.startswith(directories) for p in paths)
    required = high or (mode == "strict" and not exempt)
    request = "必须" if high or mode == "strict" else "按项目约定"
    if required:
        review = "必须"
    elif exempt:
        review = "白名单免审"
    elif mode == "adaptive" and level == "1":
        review = "建议"
    else:
        review = "可选"
    print(
        f"交付策略 {mode}，共 {len(paths)} 个路径，独立审核：{review}，PR/MR：{request}"
    )
    return required


def check(body, head, target):
    body = body.replace("\r\n", "\n")
    sections = re.split(r"^## 独立代码审核[ \t]*$", body, flags=re.MULTILINE)
    if len(sections) != 2:
        sys.exit("需要一份独立代码审核报告")
    report = re.split(r"^## ", sections[1], maxsplit=1, flags=re.MULTILINE)[0]
    fields = {}
    for key in (
        "提交",
        "目标",
        "审核者",
        "技能",
        "检查范围",
        "发现与处置",
        "剩余风险",
        "阻塞数",
        "结论",
    ):
        values = re.findall(r"^- " + key + r"：([^\n]*)$", report, re.MULTILINE)
        if (
            len(values) != 1
            or not values[0].strip()
            or values[0].strip().startswith("<")
        ):
            sys.exit(f"审核字段缺失、重复或未填写：{key}")
        fields[key] = values[0].strip()
    if not re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", head) or fields["提交"] != head:
        sys.exit("审核提交与当前源分支 HEAD 不一致，请复审")
    if fields["目标"] != target:
        sys.exit("审核目标分支不一致，请复审")
    if fields["阻塞数"] != "0" or fields["结论"] != "通过":
        sys.exit("独立审核未通过或存在阻塞问题")
    print("审核报告格式与提交匹配")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--scan", type=Path, metavar="PROJECT")
    mode.add_argument("--lint-exempt", type=Path)
    mode.add_argument(
        "--plan", metavar="BASE", help="按目标版本判断当前 HEAD 的交付要求"
    )
    mode.add_argument("--check", metavar="HEAD")
    parser.add_argument("--base", help="CI 按此基线决定是否必须提供报告")
    parser.add_argument("--target", help="目标分支名")
    args = parser.parse_args()
    if args.scan is not None:
        discover(args.scan)
    elif args.lint_exempt:
        if not args.lint_exempt.is_file() or args.lint_exempt.is_symlink():
            sys.exit("白名单须为普通文件")
        exemptions(args.lint_exempt.read_text(encoding="utf-8"))
    elif args.plan:
        delivery(args.plan, "HEAD")
    else:
        if not args.target:
            parser.error("--check 需要 --target")
        if not re.fullmatch(r"[0-9a-f]{40}|[0-9a-f]{64}", args.check):
            parser.error("需要完整源提交 SHA")
        body = sys.stdin.read()
        if (
            args.base
            and not delivery(args.base, args.check)
            and not re.search(r"^## 独立代码审核[ \t]*\r?$", body, re.MULTILINE)
        ):
            sys.exit(0)
        check(body, args.check, args.target)
