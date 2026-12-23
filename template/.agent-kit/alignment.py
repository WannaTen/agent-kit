"""Copier 升级后只留一条待办。日常开发和 CI 不运行审核。"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

LIGHT = Path(".agent-kit/UPDATE.md")
TASKS = Path(".trellis/tasks")
TITLE = "项目工作流与质量体系对齐"
MARKER = "<!-- agent-kit:alignment -->"
RANGE = re.compile(r"^模板范围 `([^`\n]+)` → `([^`\n]+)`\r?$", re.MULTILINE)


def pending():
    """只认自己生成的任务，跳过已归档及已完成的任务。"""
    # 任务可能由项目重命名，使用标记识别，不依赖生成时的目录名。
    for path in [LIGHT, *TASKS.glob("*/prd.md")]:
        if not path.is_file():
            continue
        if path.resolve() != path.absolute():
            if path == LIGHT or "align-agent-kit" in path.parent.name:
                raise SystemExit(f"对齐任务不能是符号链接：{path}")
            continue
        with path.open("rb") as stream:
            if stream.read(len(MARKER)) != MARKER.encode():
                continue
        if path != LIGHT:
            task = json.loads(path.with_name("task.json").read_text())
            if task.get("status") in ("done", "completed", "archived"):
                continue
        yield path


def seed_context(task):
    """仅补齐 Trellis 本次创建的空清单，保留平台自己选择的上下文模式。"""
    for role, spec, reason in [
        ("implement", "index", "按职责核对架构、编码规范和各层约束"),
        ("check", "verification", "核实验证入口、正常路径和误改拦截证据"),
    ]:
        manifest = task / f"{role}.jsonl"
        if manifest.is_file() and not manifest.stat().st_size:
            entries = [
                (".agent-kit/project-rules.md", "遵守本项目的禁区和交付限制"),
                (f".trellis/spec/project/{spec}.md", reason),
            ]
            with manifest.open("w", encoding="utf-8") as stream:
                for path, why in entries:
                    print(
                        json.dumps({"file": path, "reason": why}, ensure_ascii=False),
                        file=stream,
                    )


def create_task():
    if not Path(".agent-kit/AGENTS.kit.md").exists():
        return LIGHT
    if TASKS.resolve() != TASKS.absolute():
        raise SystemExit(f"任务目录不能是符号链接：{TASKS}")

    # 只让 Trellis 在隔离目录生成任务骨架。不加载项目的 after_create 钩子、
    # 活动会话或本地身份文件，也不把临时副本设为当前任务。
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        trellis = root / ".trellis"
        scripts = Path(".trellis/scripts")
        if (scripts / "task.py").is_file():
            shutil.copytree(scripts, trellis / "scripts", symlinks=True)
            # Trellis 按配置目录是否存在决定要不要创建上下文清单，目录内容无需复制。
            for folder in (".claude", ".codex", ".factory"):
                if Path(folder).is_dir():
                    (root / folder).mkdir()
            name = subprocess.run(
                ["git", "config", "user.name"],
                capture_output=True,
                check=False,
                text=True,
            )
            developer = (
                os.environ.get("TRELLIS_DEVELOPER")
                or name.stdout.strip()
                or os.environ.get("GIT_AUTHOR_NAME")
                or "agent-kit"
            )
            branch = json.loads(Path(".agent-kit/branches.json").read_text())["default"]
            # 同一天已归档的同名任务仍归历史记录所有。
            slug = "align-agent-kit"
            if list(TASKS.glob("*-align-agent-kit")) or list(
                TASKS.glob("archive/*/*-align-agent-kit")
            ):
                slug += "-" + re.sub(r"[^A-Za-z0-9]+", "-", os.environ["VERSION_TO"])
            result = subprocess.run(
                [
                    sys.executable,
                    "-B",
                    ".trellis/scripts/task.py",
                    "create",
                    TITLE,
                    "--slug",
                    slug,
                    "--description",
                    "按当前 agent-kit 规范审核并改进项目工作流",
                    "--base-branch",
                    branch,
                    "--no-start",
                ],
                env={**os.environ, "TRELLIS_DEVELOPER": developer},
                cwd=root,
                check=False,
                capture_output=True,
            )
            dirs = list((root / TASKS).glob("*-" + slug))
            if (
                result.returncode == 0
                and len(dirs) == 1
                and (dirs[0] / "task.json").is_file()
            ):
                dest = TASKS / dirs[0].name
                # Trellis 在新目录中填充了占位 PRD。已有目录由 copytree 拒绝覆盖。
                shutil.copytree(dirs[0], dest, ignore=shutil.ignore_patterns("prd.md"))
                seed_context(dest)
                return dest / "prd.md"
    print("Trellis 未能创建待办，改用轻量任务", file=sys.stderr)
    return LIGHT


def record():
    old, new = os.environ["VERSION_FROM"], os.environ["VERSION_TO"]
    tasks = list(pending())
    if len(tasks) > 1:
        raise SystemExit(
            "发现多个工作流对齐任务，请先合并进度：" + "、".join(map(str, tasks))
        )
    if tasks:
        path = tasks[0]
        text = path.read_bytes().decode("utf-8")
        match = RANGE.search(text)
        if not match:
            raise SystemExit(f"请先恢复 {path} 中的模板范围行，保留已有进度")
        # 只替换终点，不动项目修改过的说明、决定和进度。
        path.write_text(text[: match.start(2)] + new + text[match.end(2) :])
    else:
        path = create_task()
        if path.is_symlink() or path.exists():
            raise SystemExit(f"{path} 已有项目内容，不能覆盖。请先核对并迁移。")
        finish = (
            "将结论和未完成项交接后按 Trellis 流程归档本任务。"
            if path != LIGHT
            else "将结论写入原有记录，交接未完成项后删除本待办。"
        )
        path.write_text(f"""{MARKER}
# {TITLE}

模板范围 `{old}` → `{new}`

由用户决定何时开始。升级工具本身不授权修改项目规范、放宽门禁或推送。

## 目标和验收

- [ ] 阅读当前项目 `AGENTS.md`、`scripts/kit rules` 和 `docs/agent-kit.md` 的「升级后全盘审核」。按当前要求审核整条开发工作流，包括本次升级没有修改的领域。
- [ ] 用 `gc` 先只读核对规范、代码、测试与实际执行证据。列出缺口、保留依据、未覆盖范围和待确认事项，区分文档过时与实现违规。
- [ ] 按授权落实必要调整。有效或更严格的能力保留，局部漏检补强，反复失效时分阶段重构。无需改动也说明依据。
- [ ] 核对差异，验证正常路径、典型误改和恢复。记录结果、剩余风险及回退办法，按项目交付流程审核。{finish}

## 进度与决定
""")
    files = [path] if path == LIGHT else [path, path.with_name("task.json")]
    subprocess.run(
        ["git", "add", "--dry-run", "--", *files], stdout=subprocess.DEVNULL, check=True
    )
    print(f"工作流对齐待办（随升级写回） · {path}")


if __name__ == "__main__":
    try:
        if sys.argv[1:] == ["--status"]:
            tasks = list(pending())
            if not tasks:
                print("工作流对齐 · 无待办")
            for task in tasks:
                match = RANGE.search(task.read_text())
                print("工作流对齐待办 ·", task, match[0] if match else "模板范围待核对")
        elif not sys.argv[1:]:
            record()
        else:
            sys.exit("用法：alignment.py --status")
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(f"处理工作流对齐任务失败：{exc}")
