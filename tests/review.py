"""Run with python3 tests/review.py from the kit source."""
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "template/scripts/review.py"
HEAD = "a" * 40
REPORT = f"""## 独立代码审核

- 提交：{HEAD}
- 目标：main
- 审核者：test-session
- 技能：kit-review
- 检查范围：完整差异
- 发现与处置：未发现
- 剩余风险：未跑 CI
- 阻塞数：0
- 结论：通过
"""


class ReviewTest(unittest.TestCase):
    def check_report(self, body):
        return subprocess.run(
            [sys.executable, str(SCRIPT), "--check", HEAD, "--target", "main"],
            input=body, text=True, capture_output=True,
        ).returncode

    def test_report(self):
        self.assertEqual(self.check_report(REPORT.replace("\n", "\r\n") + "## 风险\n"), 0)
        for invalid in (
            "", REPORT * 2, REPORT.replace(HEAD, "b" * 40), REPORT.replace("main", "other"),
            REPORT.replace("：0", "：1"), REPORT.replace("通过", "未通过"),
            REPORT.replace("test-session", "<审核者>"), REPORT.replace("技能：kit-review", "技能："),
        ):
            with self.subTest(body=invalid):
                self.assertNotEqual(self.check_report(invalid), 0)

    def test_scan(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            for name in ("project/.agents/skills/code-review", ".codex/skills/.system/review-agent",
                         ".factory/skills/preview", ".claude/skills/custom"):
                path = root / name
                path.mkdir(parents=True)
                text = "description: 代码评审" if name.endswith("custom") else "description: other"
                (path / "SKILL.md").write_text(text)
            output = subprocess.check_output(
                [sys.executable, str(SCRIPT), "--scan", str(root / "project")],
                env=dict(os.environ, HOME=tmp), text=True,
            )
            self.assertEqual({Path(p).parent.name for p in output.splitlines()},
                             {"code-review", "review-agent", "custom"})


if __name__ == "__main__":
    unittest.main()
