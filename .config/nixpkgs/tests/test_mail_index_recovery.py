"""Exercise interrupted indexing with the real Notmuch database and mail hooks."""

import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


NOTMUCH = shutil.which("notmuch")
HOOKS = (
    Path(__file__).resolve().parents[1]
    / "modules/home-manager/profiles/mail/hooks"
)


@unittest.skipUnless(NOTMUCH, "Notmuch is required for mail integration tests")
class MailIndexRecoveryTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="mail-index-recovery-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.mail = self.root / "mail"
        self.bin = self.root / "bin"
        self.bin.mkdir()
        for folder in ("INBOX", "All Mail", "Work", "Reviews", "Sent", "Trash"):
            for section in ("cur", "new", "tmp"):
                (self.mail / folder / section).mkdir(parents=True)
        for command in ("mbsync", "notify-send"):
            stub = self.bin / command
            stub.write_text("#!/bin/sh\nexit 0\n")
            stub.chmod(0o700)
        config = self.root / "work"
        config.write_text(
            f"[database]\npath={self.mail}\n"
            "[user]\nname=Test\nprimary_email=test@example.invalid\n"
            "type=gmail\ninbox=INBOX\narchive=Work\nsent=Sent\ntrash=Trash\n"
            "folder_tags=review\nreview=Reviews\n"
            "[new]\ntags=unread;new\n"
            "[maildir]\nsynchronize_flags=true\n"
            "[search]\nexclude_tags=deleted;spam\n"
        )
        self.environment = dict(
            os.environ,
            NOTMUCH_CONFIG=str(config),
            PATH=f"{self.bin}{os.pathsep}{os.environ['PATH']}",
        )

    def notmuch(self, *arguments):
        return subprocess.check_output(
            [NOTMUCH, *arguments],
            env=self.environment,
            text=True,
            stderr=subprocess.STDOUT,
            timeout=30,
        )

    def hook(self, name, *, check=True):
        return subprocess.run(
            ["/bin/sh", str(HOOKS / name)],
            env=self.environment,
            capture_output=True,
            text=True,
            check=check,
            timeout=30,
        )

    def message(self, folder, name):
        path = self.mail / folder / "cur" / f"{name}:2,S"
        path.write_text(
            "From: sender@example.invalid\nTo: test@example.invalid\n"
            "Date: Mon, 16 Jun 2025 02:38:13 +0000\n"
            f"Message-ID: <{name}@example.invalid>\nSubject: {name}\n\n"
            "Synthetic mail fixture.\n"
        )
        return path

    def count(self, query):
        return int(self.notmuch("count", "--exclude=false", query))

    def test_interrupted_index_does_not_create_inbox_or_prune_categories(self):
        self.message("Work", "archive")
        review = self.message("Reviews", "review")
        self.message("All Mail", "unclassified")
        self.message("INBOX", "incoming")
        self.notmuch("new", "--no-hooks")
        self.assertEqual(self.count("tag:new"), 4)
        # Even an explicit inbox tag must not route a pending message.
        self.notmuch("tag", "+inbox", "--", 'tag:new and not folder:"INBOX"')

        self.hook("pre-new")
        self.assertTrue(review.exists())
        self.assertEqual(self.count('folder:"INBOX"'), 1)
        self.assertEqual(self.count('folder:"Work"'), 1)
        self.assertEqual(self.count("tag:archive"), 0)
        self.assertEqual(self.count("tag:new"), 4)

        self.notmuch("new", "--no-hooks")
        self.hook("post-new")
        self.assertEqual(self.count("tag:new"), 0)
        self.assertEqual(self.count("tag:inbox"), 1)
        self.assertEqual(self.count("tag:review"), 1)
        self.assertEqual(self.count("tag:archive"), 1)
        self.hook("pre-new")
        self.assertEqual(self.count('folder:"INBOX"'), 1)
        self.assertEqual(self.count('folder:"Work"'), 2)

    def test_final_scan_keeps_late_arrivals_pending(self):
        self.message("Work", "archive")
        self.notmuch("new", "--no-hooks")
        late = self.message("Reviews", "late")
        self.hook("post-new")
        self.assertEqual(self.count("tag:new"), 1)
        self.hook("pre-new")
        self.assertTrue(late.exists())
        self.assertEqual(self.count('folder:"INBOX"'), 0)
        self.hook("post-new")
        self.assertEqual(self.count("tag:new"), 0)
        self.assertEqual(self.count("tag:review"), 1)

    def test_failed_classification_keeps_messages_pending(self):
        review = self.message("Reviews", "review")
        self.notmuch("new", "--no-hooks")
        wrapper = self.bin / "notmuch"
        wrapper.write_text(
            '#!/bin/sh\nif [ "$1:$2" = "tag:+review" ]; then exit 42; fi\n'
            f'exec "{NOTMUCH}" "$@"\n'
        )
        wrapper.chmod(0o700)
        result = self.hook("post-new", check=False)
        self.assertEqual(result.returncode, 42)
        self.assertEqual(self.count("tag:new"), 1)
        self.hook("pre-new")
        self.assertTrue(review.exists())
        self.assertEqual(self.count('folder:"INBOX"'), 0)

    def test_completed_mail_still_honors_local_archive(self):
        self.message("INBOX", "incoming")
        self.notmuch("new", "--no-hooks")
        self.hook("post-new")
        self.notmuch("tag", "-inbox", "+archive", "--", "*")
        self.hook("pre-new")
        self.hook("post-new")
        self.assertEqual(self.count('folder:"INBOX"'), 0)
        self.assertEqual(self.count('folder:"Work"'), 1)
        self.assertEqual(self.count("tag:archive"), 1)


if __name__ == "__main__":
    unittest.main()
