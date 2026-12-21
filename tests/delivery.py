"""Run with a generated project path. Exercise the target-branch rules in a temporary Git repo."""
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest

from review import HEAD, REPORT

PROJECT = Path(sys.argv.pop(1)).resolve() if __name__ == "__main__" else None


@unittest.skipUnless(PROJECT, "需要生成项目")
class DeliveryTest(unittest.TestCase):
    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, text=True).strip()

    def save(self):
        self.git("add", "-A")
        self.git("commit", "-qm", "fixture")
        return self.git("rev-parse", "HEAD")

    def put(self, name, content="sample"):
        p = self.root / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(content)

    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.git("init", "-q", "-b", "main")
        self.git("config", "user.name", "test")
        self.git("config", "user.email", "test@example.invalid")
        for name in ("scripts/risk", "scripts/review.py", ".agent-kit/risk-paths",
                     ".agent-kit/risk-paths.local"):
            self.put(name, (PROJECT / name).read_text())
        self.put(".agent-kit/review-exempt", "README.md\nnotes/\ntests/\n")
        self.put("tests/test_x.py", "assert 1\n")
        self.put("outside.md")
        self.set_mode("strict")

    def set_mode(self, mode):
        self.put(".agent-kit/branches.json", json.dumps({"review_mode": mode}))
        self.base = self.save()

    def assess(self, expected, required, body=None):
        head = self.git("rev-parse", "HEAD")
        cmd = [sys.executable, "-I", "scripts/review.py"]
        plan = subprocess.check_output(cmd + ["--plan", self.base], cwd=self.root, text=True)
        self.assertIn("独立审核：" + expected, plan)
        status = subprocess.run(cmd + ["--check", head, "--target", "main", "--base", self.base],
                                cwd=self.root, input=body or "", text=True, capture_output=True)
        self.assertEqual(status.returncode, int(required), status)
        if required and not body:
            self.assertIn("需要一份独立代码审核报告", status.stderr)

    def test_whole_batch(self):
        self.put("README.md")
        self.save()
        self.put("notes/子目录/a b.txt")
        self.save()
        self.assess("白名单免审", False)
        self.assess("白名单免审", True, REPORT)
        self.put("notes-other/x")
        head = self.save()
        self.assess("必须", True)
        self.assess("必须", False, REPORT.replace(HEAD, head))

    def test_rename_into_directory(self):
        (self.root / "notes").mkdir()
        self.git("mv", "outside.md", "notes/moved.md")
        self.save()
        self.assess("必须", True)

    def test_adaptive(self):
        self.set_mode("adaptive")
        self.put("outside.md", "updated")
        self.save()
        self.assess("可选", False)
        self.put("src/app.py")
        self.save()
        self.assess("建议", False)
        self.put("notes/auth.md")
        self.save()
        self.assess("必须", True)

    def test_light(self):
        self.set_mode("light")
        self.put("src/app.py")
        self.save()
        self.assess("可选", False)
        self.put(".agent-kit/review-exempt", "src/\n")
        self.put("scripts/risk", "echo 0")
        self.save()
        self.assess("必须", True)

    def test_weakened(self):
        self.set_mode("light")
        (self.root / "tests/test_x.py").unlink()
        self.save()
        self.assess("必须", True)

    def test_file_is_not_a_directory(self):
        self.put("README.md/child")
        self.save()
        self.assess("必须", True)

    def test_old_target(self):
        (self.root / ".agent-kit/review-exempt").unlink()
        self.base = self.save()
        self.put("README.md")
        self.save()
        head = self.git("rev-parse", "HEAD")
        result = subprocess.run([sys.executable, "scripts/review.py", "--check", head,
                                 "--target", "main", "--base", self.base],
                                cwd=self.root, input="", text=True, capture_output=True)
        self.assertIn("需要一份独立代码审核报告", result.stderr)

    def test_invalid_paths(self):
        for path in ("/", "./", "../", "*", "docs//", "docs/../", "a\\b"):
            self.put("invalid", path)
            result = subprocess.run([sys.executable, "scripts/review.py", "--lint-exempt", "invalid"],
                                    cwd=self.root, capture_output=True)
            self.assertNotEqual(result.returncode, 0, path)


if __name__ == "__main__":
    unittest.main()
