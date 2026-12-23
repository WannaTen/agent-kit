"""只在 Copier 更新期间加载。清单是数据，不能提供可执行命令。"""

import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).parent
POLICY = ".agent-kit/branches.json"
LEVEL = {"light": 0, "adaptive": 1, "strict": 2}
CHOICES = {
    "team_mode": (True, False),
    "use_trellis": (True, False),
    "stack": ("python", "node", "other"),
    "vcs": ("github", "gitlab"),
    "review_mode": tuple(LEVEL),
}


def release(version):
    # Copier 的开发提交形如 v0.6.0-2-g1234567。只把可确定的发布标签计入范围。
    match = re.fullmatch(r"v(\d+)\.(\d+)\.(\d+)(?:-\d+-g[0-9a-f]+)?", version)
    return tuple(map(int, match.groups())) if match else None


def matches(when, options):
    """拼错条件会漏掉应处理的事项，不能悄悄跳过。"""
    applies = True
    for key, value in when.items():
        values = value if isinstance(value, list) else [value]
        if not values or any(
            item not in CHOICES[key] or type(item) is not type(CHOICES[key][0])
            for item in values
        ):
            raise ValueError(f"迁移条件无效：{key}={value}")
        applies &= options[key] in values
    return applies


def applicable(start, target, options):
    lower, upper = release(start), release(target)
    if lower is None or upper is None:
        return {
            "unversioned": {
                "type": "confirm",
                "title": "迁移范围未知",
                "check": "存在无法识别的开发版本。请对照提交记录和版本说明逐项核实。",
            }
        }
    if upper < lower:
        raise ValueError("不能用升级流程回退模板版本")
    items, seen = {}, set()
    for path in sorted(ROOT.glob("v*.json"), key=lambda p: release(p.stem) or ()):
        version = release(path.stem)
        if not version or "-" in path.stem:
            raise ValueError(f"迁移清单版本无效：{path.name}")
        if not lower < version <= upper:
            continue
        entries = json.loads(path.read_text())
        if not isinstance(entries, list):
            raise TypeError(f"{path.name} 应为迁移事项列表")
        for entry in entries:
            name = entry.pop("id")
            key = f"{path.stem}/{name}"
            when = entry.pop("when", {})
            if (
                not re.fullmatch("[a-z][a-z0-9-]*", name)
                or key in seen
                or name == "policy"
                or set(entry) != {"type", "title", "check"}
                or entry["type"] not in ("auto", "confirm", "optional")
                or not all(isinstance(v, str) and v.strip() for v in entry.values())
                or not isinstance(when, dict)
                or not when.keys() <= CHOICES.keys()
            ):
                raise ValueError(f"迁移事项无效或重复：{key}")
            seen.add(key)
            if matches(when, options):
                items[key] = entry
    return items


def original(path):
    result = subprocess.run(
        ["git", "show", "HEAD:" + path], capture_output=True, text=True, check=False
    )
    if result.returncode:
        if subprocess.check_output(["git", "ls-tree", "HEAD", "--", path]):
            raise ValueError(f"无法读取原项目配置 {path}")
        return ""
    return result.stdout


def exemptions(text):
    return {
        line.strip()
        for line in text.splitlines()
        if line.strip() and not line.lstrip().startswith("#")
    }


def compare(current, target):
    """核对实际合并结果。显式 set 仅提示，升级时不接受自动减弱。"""
    policy = json.loads(Path(POLICY).read_text())
    old = original(POLICY)
    before = json.loads(old) if old else {}
    before.setdefault("review_mode", "strict")
    changes, risks = [], []
    for key, label in [
        ("review_mode", "审核策略"),
        ("default", "默认分支"),
        ("push", "直推 CI"),
        ("require_target", "显式合并目标"),
    ]:
        if key not in before or before[key] == policy[key]:
            continue
        a, b = before[key], policy[key]
        changes.append(f"{label} {a} → {b}")
        if (
            (key == "review_mode" and LEVEL[b] < LEVEL[a])
            or (key == "require_target" and not b)
            or (key == "push" and set(a) - set(b))
        ):
            risks.append(label)
    for name, label in [("review-exempt", "审核白名单"), ("ci-exempt", "CI 白名单")]:
        path = ".agent-kit/" + name
        a, b = exemptions(original(path)), exemptions(Path(path).read_text())
        if a != b:
            changes.append(f"{label} 新增 {sorted(b - a)}，移除 {sorted(a - b)}")
            if b - a:
                risks.append(label)
    for change in changes:
        print("策略变化 ·", change)
    if risks:
        message = "可能降低保障：" + "、".join(risks)
        if current != target:
            raise ValueError(
                message + "。已停止升级，请先确认原策略和模板差异，单独处理策略变更。"
            )
        print(message + "。请核对本次显式改参的效果。")
    return changes
