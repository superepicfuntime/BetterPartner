import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location("better_partner_upstream", ROOT / "scripts/check_upstream.py")
watcher = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = watcher
SPEC.loader.exec_module(watcher)


class UpstreamTest(unittest.TestCase):
    def git(self, root, *args):
        return subprocess.check_output(["git", *args], cwd=root, stderr=subprocess.STDOUT, text=True).strip()

    def commit(self, root, message):
        (root / "file").write_text(message, encoding="utf-8")
        self.git(root, "add", "file")
        self.git(root, "commit", "-qm", message)
        return self.git(root, "rev-parse", "HEAD")

    def status(self, root):
        with patch.object(watcher, "UPSTREAM", str(root)):
            def fetch(root, *args, allowed=(0,)):
                if args[0] == "fetch":
                    return subprocess.CompletedProcess(args, 0)
                if args == ("rev-parse", "FETCH_HEAD"):
                    return original(root, "rev-parse", "upstream")
                return original(root, *args, allowed=allowed)
            original = watcher.git
            with patch.object(watcher, "git", side_effect=fetch):
                return watcher.upstream_status(root)

    def test_git_detects_synced_ahead_and_diverged(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.git(root, "init", "-q", "-b", "main")
            self.git(root, "config", "user.name", "Test")
            self.git(root, "config", "user.email", "test@example.invalid")
            base = self.commit(root, "base")
            self.git(root, "branch", "upstream")
            self.assertEqual(self.status(root).state, "synced")
            self.git(root, "switch", "-q", "upstream")
            latest = self.commit(root, "upstream")
            self.git(root, "switch", "-q", "main")
            status = self.status(root)
            self.assertEqual((status.state, status.sha, status.base, status.count), ("ahead", latest, base, 1))
            self.commit(root, "fork")
            self.assertEqual(self.status(root).state, "diverged")
            self.git(root, "merge", "--no-edit", "-q", "-s", "ours", "upstream")
            self.assertEqual(self.status(root).state, "synced")

    def sync(self, status, issues):
        with patch.object(watcher, "command", return_value=json.dumps([issues])) as gh:
            result = watcher.sync_issue(status, "owner/repo", ROOT)
        return result, [call.args[0][1:] for call in gh.call_args_list]

    def test_creates_updates_and_reopens_only_for_new_upstream_commits(self):
        sha = "a" * 40
        status = watcher.Status("ahead", sha, "b" * 40, 2)
        result, calls = self.sync(status, [])
        self.assertEqual(result, "created upstream reminder")
        self.assertEqual(calls[1][0:2], ["issue", "create"])
        self.assertIn(sha, calls[1][-3])
        issue = {"number": 7, "title": watcher.TITLE, "state": "OPEN", "body": watcher.issue_body(status)}
        self.assertEqual(self.sync(status, [issue])[0], "reminder already matches this upstream commit")
        newer = watcher.Status("ahead", "c" * 40, "b" * 40, 3)
        result, calls = self.sync(newer, [issue])
        self.assertEqual(result, "updated upstream reminder")
        self.assertEqual([call[0:2] for call in calls[1:]], [["issue", "edit"], ["issue", "comment"]])
        issue["state"] = "CLOSED"
        self.assertEqual(self.sync(status, [issue])[0], "reminder already matches this upstream commit")
        result, calls = self.sync(newer, [issue])
        self.assertEqual([call[0:2] for call in calls[1:]], [["issue", "edit"], ["issue", "reopen"]])

    def test_closes_only_an_open_issue_when_upstream_is_included(self):
        status = watcher.Status("synced", "a" * 40)
        self.assertEqual(self.sync(status, [])[0], "upstream is synchronized; no issue needed")
        issue = {"number": 7, "title": watcher.TITLE, "state": "OPEN", "body": ""}
        result, calls = self.sync(status, [issue])
        self.assertEqual(result, "closed upstream reminder")
        self.assertEqual(calls[1][0:2], ["issue", "close"])
        issue["state"] = "CLOSED"
        self.assertEqual(len(self.sync(status, [issue])[1]), 1)


if __name__ == "__main__":
    unittest.main()
