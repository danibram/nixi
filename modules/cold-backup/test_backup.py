from pathlib import Path
import sqlite3
import subprocess
import tarfile
import tempfile
import unittest
from unittest.mock import patch

import backup


class BackupTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.source = self.root / "source"
        self.dest = self.root / "dest"
        (self.source / "backups").mkdir(parents=True)
        self.key = self.root / "key"
        self.recovery = self.root / "recovery"
        for key in (self.key, self.recovery):
            subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", key], check=True)
        self.public = Path(str(self.recovery)+".pub").read_text().strip()
        self.live = sqlite3.connect(self.source / "history.sqlite")
        self.addCleanup(self.live.close)
        self.live.execute("pragma journal_mode=WAL")
        self.live.execute("create table samples(ts integer)")
        self.live.execute("insert into samples values (44)")
        self.live.execute("create table credentials (id integer)")
        self.live.execute("insert into credentials values (1)")
        self.live.commit()
        (self.source / "secrets.key").write_bytes(bytes(range(32)))
        (self.source / "settings.json").write_text("{}")
        (self.source / "backups/a.json").write_text('{"format":"caleon-backup/1"}')

    def save(self):
        return backup.backup(self.source, self.dest, self.key, self.public, keep=2)

    def test_roundtrip_and_retention(self):
        first = self.save()
        self.save()
        (self.dest / "manual.age").touch()
        latest = self.save()
        self.assertFalse(first.exists())
        self.assertEqual(len(list(self.dest.glob("caleon-*.age"))), 2)
        self.assertTrue((self.dest / "manual.age").exists())
        plain = self.root / "restored.tar.gz"
        subprocess.run(["age", "-d", "-i", self.recovery, "-o", plain, latest], check=True)
        with tarfile.open(plain) as tar:
            self.assertEqual(set(tar.getnames()), {"history.sqlite","settings.json","secrets.key","backups/a.json"})
            self.assertEqual(tar.extractfile("secrets.key").read(), bytes(range(32)))
            (self.root/"db").write_bytes(tar.extractfile("history.sqlite").read())
        db = sqlite3.connect(self.root/"db")
        self.assertEqual(db.execute("select ts from samples").fetchone(), (44,))
        db.close()

    def test_failed_checks_preserve_previous(self):
        old = [self.save(), self.save()]
        verify = backup.verify

        def corrupt(archive, *args):
            data = archive.read_bytes()
            archive.write_bytes(data[:-1] + bytes([data[-1] ^ 1]))
            verify(archive, *args)

        with patch.object(backup, "verify", side_effect=corrupt):
            with self.assertRaises(subprocess.CalledProcessError):
                self.save()
        (self.source / "settings.json").write_text("{")
        with self.assertRaises(ValueError):
            self.save()
        self.assertEqual(sorted(self.dest.iterdir()), old)

    def test_key_required_only_for_saved_credentials(self):
        (self.source / "secrets.key").unlink()
        with self.assertRaisesRegex(ValueError, "Missing credentials key"):
            self.save()
        self.live.execute("DELETE FROM credentials")
        self.live.commit()
        self.assertTrue(self.save().is_file())

    def test_konae_nested_files_and_stale_copy(self):
        import json
        import time

        point = "2026-12-31T12-00-00.000Z"
        root = self.source / point
        (root / "apps/demo/files").mkdir(parents=True)
        (root / "apps/demo/files/a.txt").write_text("a")
        (root / "manifest.json").write_text('{"version":1}')
        (self.source / "revocations").mkdir()
        (self.source / "revocations/started.json").write_text("{}")
        with sqlite3.connect(root / "konae.sqlite") as db:
            db.execute("create table apps(id integer)")
        db.close()
        row = dict(kind="directory", lastCutAt=time.time() * 1000, stale=False,
                   failedAppCount=0, lastCopyId=point)
        with patch.object(backup, "urlopen") as request:
            body = request.return_value.__enter__.return_value
            body.read.side_effect = lambda: json.dumps({"copies": {"targets": [row]}})
            old = backup.backup(self.source, self.dest, self.key, self.public, app="konae")
            row["stale"] = True
            with self.assertRaises(ValueError):
                backup.backup(self.source, self.dest, self.key, self.public, app="konae")
            self.assertEqual(list(self.dest.iterdir()), [old])

    def test_copyparty_wal(self):
        with sqlite3.connect(self.source / "shares.db") as db:
            db.execute("pragma journal_mode=WAL")
            db.execute("create table shares (id integer)")
            db.execute("insert into shares values (9)")
        self.addCleanup(db.close)
        snapshot = self.root / "snapshot"
        snapshot.mkdir()
        backup.snapshot_copyparty(self.source, snapshot)
        restored = sqlite3.connect(snapshot / "shares.db")
        self.addCleanup(restored.close)
        self.assertEqual(restored.execute("select id from shares").fetchone(), (9,))
