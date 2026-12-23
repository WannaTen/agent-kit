"""接入前的只读评估必须能在没有 Copier、没有干净工作区时使用。"""

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

KIT = Path(__file__).resolve().parents[1]


class Assessment(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.git("init", "-q", "-b", "main")

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, text=True).strip()

    def put(self, name, contents):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(contents)

    def assess(self):
        return subprocess.check_output(
            [str(KIT / "adopt"), "--assess", str(self.root)],
            cwd=self.root,
            text=True,
            env=dict(os.environ, PATH="/usr/bin:/bin"),
        )

    def test_committed_snapshot_only(self):
        self.put("设计/architecture.md", "只允许服务层写入")
        self.put("tests/test_architecture.py", "raise AssertionError('不应运行测试')")
        self.put(".trellis/spec/backend/index.md", "现有规范")
        self.put("package.json", '{"scripts":{"test":"touch side_effect || true"}}')
        self.put(
            ".github/workflows/test.yml",
            "steps:\n  - run: npm test\n    continue-on-error: true # PRIVATE\n",
        )
        self.put(".gitlab-ci.yml", "test:\n  allow_failure: true\n")
        self.put("scripts/smoke", "touch side_effect")
        self.git("add", ".")
        self.git("commit", "-qm", "项目基线")
        self.put("tests/test_pending.py", "# untracked")
        self.put(".gitlab-ci.yml", "test:\n  script: npm test\n")
        self.git("add", ".gitlab-ci.yml")
        (self.root / ".github/workflows/test.yml").unlink()
        before = self.git("status", "--porcelain")
        head = self.git("rev-parse", "HEAD")
        result = self.assess()
        self.assertEqual(self.git("status", "--porcelain"), before)
        self.assertEqual(self.git("rev-parse", "HEAD"), head)
        self.assertEqual(self.git("branch", "--list"), "* main")
        for expected in (
            head,
            "设计/architecture.md",
            "tests/test_architecture.py",
            ".trellis/spec/backend/index.md",
            ".github/workflows/test.yml:3",
            ".gitlab-ci.yml:2",
            "package.json:1",
            "未验证",
        ):
            self.assertIn(expected, result)
        for excluded in ("PRIVATE", "side_effect", "test_pending.py"):
            self.assertNotIn(excluded, result)

    def test_sparse_evidence_is_not_a_verdict(self):
        self.put(".agent-kit/copier-answers.yml", "project_name: existing")
        self.put("README.md", "新项目")
        self.git("add", ".")
        self.git("commit", "-qm", "initial")
        out = self.assess()
        self.assertIn("未识别", out)
        self.assertIn("未知", out)
        self.assertNotIn("评估通过", out)

    def test_project_entrypoints_survive_sampling(self):
        for i in range(15):
            self.put(f"packages/p{i:02}/package.json", "{}")
            self.put(f"packages/p{i:02}/example.test.js", "test")
        self.put("scripts/verify", "npm test")
        self.put("scripts/smoke", "test -s file")
        self.git("add", ".")
        self.git("commit", "-qm", "many packages")
        report = self.assess()
        self.assertRegex(report, "测试与构建入口候选.*共 16 项.*scripts/verify")
        self.assertRegex(report, "测试与冒烟检查候选.*共 16 项.*scripts/smoke")
        self.assertEqual(report.count("packages/"), 18)

    def test_compare_commits(self):
        self.put("packages/old/legacy.test.js", "old")
        self.put("packages/ui/package.json", '{"scripts":{"test":"skip || true"}}')
        self.put(".gitlab-ci.yml", "test:\n  allow_failure: true # PRIVATE")
        self.put("scripts/smoke", "touch side_effect")
        self.git("add", ".")
        self.git("commit", "-qm", "before")
        base = self.git("rev-parse", "HEAD")
        self.git("rm", "-q", "packages/old/legacy.test.js")
        self.put("packages/ui/package.json", '{"scripts":{"test":"node --test"}}')
        self.put(".gitlab-ci.yml", "test:\n  script: npm test")
        self.put("packages/new/current.test.js", "new")
        self.put("scripts/smoke", "touch other_side_effect")
        self.git("add", ".")
        self.git("commit", "-qm", "after")
        self.put("tests/test_pending.py", "untracked")
        before = self.git("status", "--porcelain")
        report = subprocess.check_output(
            [sys.executable, "-I", KIT / "template/.agent-kit/audit.py", "HEAD^"],
            cwd=self.root,
            text=True,
        )
        self.assertIn(base, report)
        self.assertIn(self.git("rev-parse", "HEAD"), report)
        self.assertRegex(report, "移除 1 项.*legacy.test.js")
        self.assertRegex(report, "新增 1 项.*current.test.js")
        self.assertRegex(report, "修改 1 项.*scripts/smoke")
        self.assertRegex(report, "基线 .*packages/ui/package.json:1")
        self.assertEqual(report.count("allow_failure"), 1)
        for text in ("test_pending", "PRIVATE", "side_effect"):
            self.assertNotIn(text, report)
        self.assertEqual(self.git("status", "--porcelain"), before)

    def test_no_head_or_mixed_modes_leave_repository_alone(self):
        for extra, expected in (([], "没有可读的 HEAD"), (["--ref", "HEAD"], "用法")):
            with self.subTest(extra=extra):
                result = subprocess.run(
                    [str(KIT / "adopt"), "--assess", str(self.root), *extra],
                    check=False,
                    capture_output=True,
                    text=True,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(expected, result.stderr)
                self.assertEqual(self.git("status", "--porcelain"), "")
                self.assertEqual(self.git("branch", "--list"), "")


if __name__ == "__main__":
    unittest.main()
