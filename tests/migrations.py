"""验证发布清单、版本边界以及升级过程中不能自动减弱的规则。"""

import json
import runpy
import tempfile
from pathlib import Path
from unittest import TestCase, main
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
plan = runpy.run_path(str(ROOT / "migrations/plan.py"))
applicable = plan["applicable"]
compare = plan["compare"]
options = {
    "stack": "node",
    "team_mode": True,
    "use_trellis": False,
    "vcs": "gitlab",
    "review_mode": "strict",
}


class Migrations(TestCase):
    def test_published(self):
        result = applicable("v0.4.0", "v0.6.1", options)
        self.assertIn("v0.5.0/owners", result)
        self.assertNotIn("v0.5.1/docs", result)
        self.assertNotIn("v0.6.0/trellis", result)
        self.assertEqual(applicable("v0.6.1", "v0.6.1", options), {})
        self.assertIn("unversioned", applicable("HEAD", "v0.6.1", options))
        with self.assertRaises(ValueError):
            applicable("v0.6.1", "v0.6.0", options)

    def test_range_and_conditions(self):
        item = {
            "id": "check",
            "title": "验收",
            "type": "confirm",
            "check": "核对",
            "when": {"stack": ["node", "other"], "vcs": "gitlab", "team_mode": True},
        }
        with (
            tempfile.TemporaryDirectory() as tmp,
            patch.dict(applicable.__globals__, ROOT=Path(tmp)),
        ):
            for version in ("v1.9.0", "v1.10.0", "v2.0.0"):
                (Path(tmp) / f"{version}.json").write_text(json.dumps([item]))
            result = applicable("v1.8.0", "v1.10.0", options)
            self.assertEqual(list(result), ["v1.9.0/check", "v1.10.0/check"])
            for change in (
                {"vcs": "github"},
                {"stack": "python"},
                {"team_mode": False},
            ):
                self.assertFalse(applicable("v1.9.0", "v2.0.0", {**options, **change}))
            for invalid in (
                [item, item],
                [dict(item, id="policy")],
                [dict(item, when={"stack": "nodd"})],
                [dict(item, when={"team_mode": 1})],
                [dict(item, command="ignored")],
            ):
                (Path(tmp) / "v2.0.0.json").write_text(json.dumps(invalid))
                with self.assertRaises(ValueError):
                    applicable("v1.9.0", "v2.0.0", options)

    def test_changes(self):
        path = plan["POLICY"]
        old = {
            "review_mode": "adaptive",
            "default": "main",
            "push": ["main", "dev"],
            "require_target": True,
        }
        before = {path: json.dumps(old)}
        after = {path: json.dumps(dict(old, review_mode="strict"))}
        with (
            patch.dict(compare.__globals__, original=lambda p: before.get(p, "")),
            patch.object(Path, "read_text", lambda p: after.get(str(p), "# 说明\n")),
        ):
            self.assertIn("审核策略 adaptive → strict", compare("v1", "v2"))
            for label, changes in (
                ("直推 CI", {path: json.dumps(dict(old, push=["main"]))}),
                ("显式合并目标", {path: json.dumps(dict(old, require_target=False))}),
                ("审核白名单", {".agent-kit/review-exempt": "docs/\n"}),
                ("CI 白名单", {".agent-kit/ci-exempt": "@native\n"}),
            ):
                with (
                    patch.dict(after, changes),
                    self.assertRaisesRegex(ValueError, label),
                ):
                    compare("v1", "v2")


if __name__ == "__main__":
    main()
