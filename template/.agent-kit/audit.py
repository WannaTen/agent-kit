"""按提交盘点项目检查。接入和升级后复查共用，不执行项目命令。"""

import re
import subprocess
import sys
from pathlib import Path

GROUPS = {
    "架构规范与检查": (
        r"(?:^|/)(?:architecture\.md|\.importlinter|\.?dependency-cruiser(?:\.config)?\.[cm]?js)$"
        r"|(?:^|[/._-])(?:test[._-](?:architecture|boundar(?:y|ies))|"
        r"(?:architecture|boundar(?:y|ies))[._-](?:test|spec))\."
    ),
    "项目规范": (
        r"^\.trellis/spec/.*\.md$|^\.agent-kit/project-rules\.md$"
        r"|(?:^|/)(?:agents|code-standards|contributing)\.md$"
    ),
    "测试与冒烟检查": r"(?:^|/)(?:test[^/]*\.py|[^/]+[._-](?:test|spec)\.[^/]+|smoke)$",
    "测试与构建入口": (
        r"^scripts/(?:check|verify)$|(?:^|/)(?:package\.json|pyproject\.toml|pytest\.ini|tox\.ini|Makefile"
        r"|(?:jest|vitest)\.config\.[cm]?[jt]s)$"
    ),
    "CI 配置": r"^(?:\.github/workflows/[^/]+\.ya?ml|\.gitlab-ci\.yml|\.gitlab/.*\.ya?ml)$",
    "交付与风险规则": (
        r"^(?:\.agent-kit/(?:branches\.json|risk-paths(?:\.local)?|(?:review|ci)-exempt)"
        r"|scripts/risk|\.githooks/pre-push|(?:\.git(?:hub|lab)/)?CODEOWNERS"
        r"|\.(?:claude|factory)/settings\.json|\.claude/hooks/stop-check\.sh)$"
    ),
}


def git(root, *args):
    return subprocess.check_output(
        ["git", *args], cwd=root, encoding="utf-8", errors="replace"
    )


def snapshot(root, revision):
    # 比较同名普通文件的模式和对象 ID。即使检查已经删除，也要出现在对比中。
    patterns = {
        key: re.compile(pattern, re.IGNORECASE) for key, pattern in GROUPS.items()
    }
    matches = {key: {} for key in GROUPS}
    for entry in git(root, "ls-tree", "-rz", revision).split("\0"):
        info, _, path = entry.partition("\t")
        if not info.startswith("100") or not path.isprintable() or "`" in path:
            continue
        for key, pattern in patterns.items():
            if pattern.search(path):
                matches[key][path] = info
    return matches


def sample(paths):
    # 多包仓库仍要看得到项目入口，不能让按名称排序的前几个包占满样本。
    if len(paths) > 10:
        entries = ("scripts/", ".trellis/spec/project/")
        paths = sorted(paths, key=lambda p: "/" in p and not p.startswith(entries))
    return "、".join(f"`{p}`" for p in paths[:10]) or "未识别，请核对实际入口"


def warnings(root, revision):
    # 只返回位置与固定词。允许失败的可能是可选作业，仍需追到实际测试。
    flags = r"(continue-on-error|allow_failure):[[:blank:]]*true|\|\|[[:blank:]]*true|--passWithNoTests|no test specified"
    try:
        result = git(
            root,
            "-c",
            "core.quotePath=false",
            "grep",
            "--no-color",
            "--no-textconv",
            "-nIoE",
            "-e",
            flags,
            revision,
            "--",
            ".github/workflows/",
            ".gitlab-ci.yml",
            ".gitlab/*.yml",
            ".gitlab/*.yaml",
            "package.json",
            "*/package.json",
            "scripts/check",
            "scripts/verify",
            "scripts/smoke",
        )
    except subprocess.CalledProcessError as exc:
        if exc.returncode != 1:
            yield "无法读取检查配置，失败能否阻止交付未知"
        return
    hits = [
        s.removeprefix(revision + ":").expandtabs()
        for s in result.splitlines()
        if "`" not in s
    ]
    if hits:
        yield "可能放行失败或没有用例，查对应作业和退出码（最多 10 处）：" + sample(
            hits
        )


def quality_evidence(root, revision, base=None):
    before = snapshot(root, base) if base else {}
    for label, files in snapshot(root, revision).items():
        hits = list(files)
        yield f"{label}候选（按文件名，共 {len(hits)} 项，最多列 10 项，执行情况待核实）：{sample(hits)}"
        if base:
            previous = before[label]
            for change, paths in [
                ("移除", [p for p in previous if p not in files]),
                ("新增", [p for p in hits if p not in previous]),
                (
                    "修改",
                    [p for p in hits if p in previous and previous[p] != files[p]],
                ),
            ]:
                if paths:
                    yield f"  {change} {len(paths)} 项（最多列 10 项） · {sample(paths)}"
    yield from warnings(root, revision)
    if base:
        for line in warnings(root, base):
            yield "基线 · " + line


def commit(root, ref):
    return git(
        root, "rev-parse", "--verify", "--end-of-options", ref + "^{commit}"
    ).strip()


def audit(args):
    if len(args) > 1:
        sys.exit("用法：align audit [项目基线提交]")
    root = Path.cwd()
    try:
        head = commit(root, "HEAD")
        base = commit(root, args[0]) if args else None
        print(f"只读盘点 HEAD {head}（不含未提交改动）")
        if base:
            print(f"对比项目基线 {base}，改名列为移除和新增。")
        for line in quality_evidence(root, head, base):
            print(line)
        print("以上仅为线索。未运行测试，平台设置和拦截效果未验证。")
        print(
            "按 docs/agent-kit.md「升级后全盘审核」用 gc 核对真实路径、历史反例和恢复结果。"
        )
    except subprocess.CalledProcessError:
        sys.exit("无法读取项目提交，请核对 HEAD、基线和本地历史。")


if __name__ == "__main__":
    audit(sys.argv[1:])
