"""Exercise rendered CI filters and verify scripts against real Git histories."""

import os
import re
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

import yaml


class ScopeTest(unittest.TestCase):
    def execute(self, *args, ok=True, **env):
        result = subprocess.run(
            args,
            check=False,
            cwd=self.project,
            env=dict(os.environ, CI="true", **env),
            text=True,
            capture_output=True,
        )
        self.assertEqual(result.returncode == 0, ok, result.stdout + result.stderr)
        return result.stdout.strip()

    def put(self, name, text="sample\n"):
        path = self.project / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def save(self):
        self.execute("git", "add", "-A")
        self.execute("git", "commit", "-qm", "fixture")
        return self.execute("git", "rev-parse", "HEAD")

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.project = Path(tmp.name)
        self.execute("git", "clone", "-q", str(SAMPLE), ".")
        self.execute("git", "remote", "set-url", "origin", ".")
        self.github = (self.project / ".github/workflows/agent-kit.yml").is_file()
        self.workflow = self.project / (
            ".github/workflows/agent-kit.yml"
            if self.github
            else ".gitlab/agent-kit.gitlab-ci.yml"
        )
        self.allow = self.project / ".agent-kit/ci-exempt"
        self.put("README.md")
        self.put("outside.md")
        self.put("docs/guide/安装 Guide.md")
        self.put("docs/guide/example.py")
        self.put("docs/guide/secret.md")
        self.put("docs/guide/tests/case.md")
        self.put("docs/guide/script.md").chmod(0o755)
        self.put(".agent-kit/risk-paths.local", "high docs/guide/secret.md\n")
        self.put(".agent-kit/review-exempt", "outside.md\n")
        for name in ("setup", "verify"):
            self.put("scripts/" + name, f"#!/bin/sh\necho {name}\n")
        self.save()
        self.rules = "README.md\ndocs/guide/\n.trellis/workspace/\n"

    def feature(self, rules=None):
        self.allow.write_text(self.rules if rules is None else rules)
        self.execute("scripts/kit", "ci")
        self.base = self.save()
        self.execute("git", "switch", "-qc", "feature")

    def config(self):
        return yaml.load(self.workflow.read_text(), Loader=yaml.BaseLoader)

    def verify(self, *, event="detached", head=None, ok=True):
        """Run the shell from YAML. Platform-only routing is asserted separately."""
        config = self.config()
        head = head or self.execute("git", "rev-parse", "HEAD")
        if self.github:
            steps = config["jobs"]["verify"]["steps"]
            scope = steps[1]
            self.assertEqual(scope["if"], "github.event_name == 'pull_request'")
            self.assertEqual(scope["id"], "scope")
            self.assertIn("pull_request.base.sha", scope["env"]["base"])
            self.assertIn("pull_request.head.sha", scope["env"]["source_sha"])
            for step in steps[2:]:
                self.assertEqual(step["if"], "steps.scope.outputs.docs != 'true'")
            output = self.put(".git/output", "")
            self.execute(
                "bash",
                "-eo",
                "pipefail",
                "-c",
                scope["run"],
                ok=ok,
                base=self.base,
                source_sha=head,
                GITHUB_OUTPUT=str(output),
            )
            return output.read_text() == "docs=true\n"
        script = "\n".join(config["agent-kit-verify"]["script"])
        out = self.execute(
            "bash",
            "-eo",
            "pipefail",
            "-c",
            script,
            ok=ok,
            CI_PIPELINE_SOURCE="merge_request_event",
            CI_COMMIT_SHA=head,
            CI_MERGE_REQUEST_EVENT_TYPE=event,
            CI_MERGE_REQUEST_TARGET_BRANCH_NAME="main",
            CI_MERGE_REQUEST_PROJECT_ID="1",
            CI_PROJECT_ID="1",
        )
        if ok:
            self.assertEqual("setup\nverify" in out, "doctor: 通过" not in out)
        return "doctor: 通过" in out

    def test_light_and_mixed(self):
        self.feature()
        self.put("README.md", "Markdown  \n换行\n")
        self.save()
        self.put("docs/guide/安装 Guide.md", "更新")
        self.save()
        self.assertEqual(self.execute("scripts/kit", "ci", "--plan", "main"), "docs")
        self.assertTrue(self.verify())
        if not self.github:
            for event in ("merged_result", "merge_train"):
                self.assertFalse(self.verify(event=event))
        self.put("docs/guide/example.py", "print(1)")
        self.save()
        self.assertFalse(self.verify())

    def test_default_and_self_exemption(self):
        self.feature("# 默认空\n")
        self.put("outside.md", "仅免独立审核")
        self.save()
        self.assertFalse(self.verify())
        self.allow.write_text("outside.md\n")
        self.put(".agent-kit/ci.py", "print('docs')\n")
        self.save()
        self.assertFalse(self.verify())

    def test_no_diff_or_missing_baseline(self):
        self.feature()
        self.assertFalse(self.verify())
        self.put("README.md", "change")
        self.save()
        self.assertEqual(self.execute("scripts/kit", "ci", "--plan", "missing"), "full")
        self.assertEqual(self.execute("scripts/kit", "ci", "--plan", "main^"), "full")

    def test_legacy_target_does_not_run_unrelated_script(self):
        self.allow.unlink()
        self.put(
            ".agent-kit/ci.py", "from pathlib import Path\nPath('legacy-ran').touch()"
        )
        self.base = self.save()
        self.execute("git", "switch", "-qc", "feature")
        self.allow.write_text("README.md\n")
        self.save()
        self.assertFalse(self.verify())
        self.assertFalse((self.project / "legacy-ran").exists())

    def test_deletion_symlink_and_directory_boundary(self):
        self.feature()
        self.execute("git", "rm", "README.md")
        self.save()
        self.assertTrue(self.verify())
        link = self.project / "docs/guide/link.md"
        link.symlink_to("../outside.md")
        self.save()
        self.assertFalse(self.verify())
        link.unlink()
        self.put("docs/guide-other/extra.md")
        self.save()
        self.assertFalse(self.verify())

    def test_risk_and_renames(self):
        self.feature()
        for name in ("secret.md", "tests/case.md", "script.md"):
            with self.subTest(name=name):
                self.put("docs/guide/" + name, "change")
                self.save()
                self.assertFalse(self.verify())
                self.execute("git", "restore", "--source=main", "docs/guide/" + name)
        self.execute("git", "mv", "outside.md", "docs/guide/moved.md")
        self.save()
        self.assertFalse(self.verify())

    def test_conflict_is_not_success(self):
        self.feature()
        self.put("README.md", "<<<<<<< left\nconflict\n=======\n>>>>>>> right\n")
        self.save()
        self.verify(ok=False)

    def test_native_and_revoke(self):
        plain = self.workflow.read_text()
        self.allow.write_text("@native\n" + self.rules)
        self.execute("scripts/doctor", "--strict", ok=False)
        self.assertEqual(plain, self.workflow.read_text())
        self.execute("scripts/kit", "ci")
        self.execute("scripts/kit", "ci", "--check")
        self.execute("scripts/doctor", "--strict")
        config = self.config()
        allowed = ["README.md", "docs/guide/安装 Guide.md"]
        if self.github:
            triggers = config["on"]
            self.assertEqual(triggers["pull_request"]["paths-ignore"], allowed)
            self.assertNotIn("paths-ignore", triggers["push"])
            self.assertIn("merge_group", triggers)
        else:
            for job in ("agent-kit-verify", "agent-kit-risk", "agent-kit-review"):
                combined, detached = config[job]["rules"][:2]
                self.assertIn('!= "detached"', combined["if"])
                self.assertNotIn("changes", combined)
                pattern = detached["changes"]["regexp"].replace(r"\z", r"\Z")
                self.assertFalse(any(re.search(pattern, p) for p in allowed))
                for p in ("app.py", "README.md\n", "READMExmd", "docs/guide/secret.md"):
                    self.assertTrue(any(re.search(pattern, f) for f in [*allowed, p]))
        original = self.workflow.read_text()
        self.workflow.write_text(original.replace("README", "RENAMED"))
        self.execute("scripts/kit", "ci", "--check", ok=False)
        self.execute("scripts/kit", "ci")
        self.assertEqual(original, self.workflow.read_text())
        self.put(".agent-kit/risk-paths.local", "high README.md\n")
        self.execute("scripts/doctor", "--strict", ok=False)
        self.allow.write_text(self.rules)
        self.execute("scripts/kit", "ci", "--check", ok=False)
        self.execute("scripts/kit", "ci")
        self.assertEqual(plain, self.workflow.read_text())
        self.assertEqual(
            (self.project / ".agent-kit/review-exempt").read_text(), "outside.md\n"
        )

    def test_new_doc_does_not_require_rewriting_ci(self):
        self.feature("@native\n" + self.rules)
        original = self.workflow.read_text()
        self.put("README.md", "updated")
        self.save()
        self.assertEqual(self.execute("scripts/kit", "ci", "--plan", "main"), "native")
        # 即使平台仍调度作业，也必须先验证文档才能成功。
        self.assertTrue(self.verify())
        self.put("docs/guide/new.md")
        self.save()
        self.assertEqual(self.execute("scripts/kit", "ci", "--plan", "main"), "docs")
        self.assertTrue(self.verify())
        self.assertEqual(original, self.workflow.read_text())
        self.execute("scripts/kit", "ci")
        self.assertIn("docs/guide/new", self.workflow.read_text())

    def test_platform_fallbacks(self):
        if self.github:
            self.feature()
            self.put("README.md", "change")
            head = self.save()
            self.execute("git", "switch", "-qc", "merge", "main")
            self.execute("git", "merge", "-q", "--no-ff", "-m", "merge", head)
            self.assertTrue(self.verify(head=head))
            self.put("src/unexpected.py")
            self.save()
            self.assertFalse(self.verify(head=head))
        else:
            for i in range(10):
                self.put(f"docs/guide/long-name-for-existing-doc-{i}.md")
            self.save()
            self.feature("@native\n" + self.rules)
            self.assertNotIn("regexp:", self.workflow.read_text())
            self.put("README.md", "change")
            self.save()
            self.assertTrue(self.verify())

    def test_invalid_config(self):
        plain = self.workflow.read_text()
        for entry in (
            "../foo.md",
            "/docs/",
            "docs/**",
            "app.py",
            "AGENTS.md",
            ".trellis/spec/",
        ):
            self.allow.write_text(entry)
            self.execute("scripts/kit", "ci", ok=False)
        self.assertEqual(plain, self.workflow.read_text())

    def test_do_not_duplicate_existing_filter(self):
        self.allow.write_text("@native\n" + self.rules)
        condition = "    paths: [src/**]" if self.github else "      changes: [src/**]"
        text = self.workflow.read_text()
        marker = text.index("# BEGIN agent-kit ci-exempt")
        cut = text.rindex("\n", 0, marker) + 1
        custom = text[:cut] + condition + "\n" + text[cut:]
        self.workflow.write_text(custom)
        self.execute("scripts/kit", "ci", ok=False)
        self.assertEqual(custom, self.workflow.read_text())


if __name__ == "__main__":
    SAMPLE = Path(sys.argv.pop(1)).resolve()
    unittest.main()
