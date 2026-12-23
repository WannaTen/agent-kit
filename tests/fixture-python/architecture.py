"""平铺模块示例。放到项目的 tests/test_architecture.py，由 unittest 发现。

cli*.py 只能经 service 访问 storage。这里只检查静态直接导入。
有包别名、动态加载或跨包重导出时，应复用项目自己的依赖分析工具。
"""

import ast
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
# 旧入口迁到 service 后同步移除这一项。新项目从空集开始。
EXCEPTIONS = {("cli_legacy.py", "storage")}


def imports(path):
    tree = ast.parse(path.read_text(encoding="utf-8"), filename=str(path))
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            yield from (item.name for item in node.names)
        elif isinstance(node, ast.ImportFrom) and node.module:
            yield node.module


class ArchitectureTest(unittest.TestCase):
    def test_cli_storage_boundary(self):
        entries = list(ROOT.glob("cli*.py"))
        self.assertTrue(entries, "未发现 CLI 入口，请核对扫描范围")
        actual = {
            (path.name, "storage")
            for path in entries
            for module in imports(path)
            if module.split(".")[0] == "storage"
        }
        added = actual - EXCEPTIONS
        stale = EXCEPTIONS - actual
        self.assertFalse(added, f"新增越界依赖 {sorted(added)}，请经 service 访问存储")
        self.assertFalse(stale, f"请移除已失效的例外 {sorted(stale)}")
