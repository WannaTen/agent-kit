"""Discover local code-review skills or check a PR/MR description from stdin."""
import argparse
import re
import sys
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
                    if re.search(r"(^|[-_])review($|[-_])", path.parent.name, re.I) or re.search(
                        r"code[ -]review|review of a .*code change|代码审[核查]|代码评审", header, re.I
                    ):
                        print(path)


def check(body, head, target):
    body = body.replace("\r\n", "\n")
    sections = re.split(r"^## 独立代码审核[ \t]*$", body, flags=re.M)
    if len(sections) != 2:
        sys.exit("需要一份独立代码审核报告")
    report = re.split(r"^## ", sections[1], maxsplit=1, flags=re.M)[0]
    fields = {}
    for key in (
        "提交", "目标", "审核者", "技能", "检查范围", "发现与处置", "剩余风险", "阻塞数", "结论"
    ):
        values = re.findall(r"^- " + key + r"：([^\n]*)$", report, re.M)
        if len(values) != 1 or not values[0].strip() or values[0].strip().startswith("<"):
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
    mode.add_argument("--check", metavar="HEAD")
    parser.add_argument("--target", help="目标分支名")
    args = parser.parse_args()
    if args.scan is not None:
        discover(args.scan)
    else:
        if not args.target:
            parser.error("--check 需要 --target")
        check(sys.stdin.read(), args.check, args.target)
