import gzip
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import immich


class MirrorTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.device = Path(temp.name).resolve()
        self.source = self.device / "immich"
        self.dest = self.device / "mirror"
        for name in ("upload", "library", "backups", "profile", "thumbs", "encoded-video"):
            folder = self.source / name
            folder.mkdir(parents=True)
            (folder / ".immich").touch()
        self.photo = self.source / "library/photo.jpg"
        self.photo.write_bytes(b"photo")
        self.dump = self.source / "backups/immich-db-backup-test.sql.gz"
        self.dump.write_bytes(gzip.compress(
            b"-- PostgreSQL database dump\nCREATE TABLE t(id int);\n-- PostgreSQL database dump complete\n"))
        (self.dest / "backups").mkdir(parents=True)
        (self.dest / "backups/.immich").touch()
        mount = patch.object(immich, "mounted_device", return_value=self.device)
        mount.start()
        self.addCleanup(mount.stop)

    def test_missing_source_and_old_or_incomplete_dump(self):
        self.assertEqual(immich.check_source(self.source, self.device), self.dump)
        with self.assertRaises(ValueError):
            immich.check_source(self.source, self.dest)
        with patch.object(subprocess, "run") as run:
            os.utime(self.dump, (0, 0))
            with self.assertRaisesRegex(ValueError, "stale"):
                immich.mirror(self.source, self.device, self.dest)
            self.dump.write_bytes(gzip.compress(b"-- PostgreSQL database dump\n"))
            with self.assertRaisesRegex(ValueError, "Incomplete"):
                immich.mirror(self.source, self.device, self.dest)
            self.photo.unlink()
            with self.assertRaisesRegex(ValueError, "Empty"):
                immich.mirror(self.source, self.device, self.dest)
            (self.source / "upload/.immich").unlink()
            with self.assertRaisesRegex(ValueError, "marker"):
                immich.mirror(self.source, self.device, self.dest)
            run.assert_not_called()

    def test_wrong_destination_or_excessive_deletions(self):
        with patch.object(immich, "output", return_value="other zfs") as output, \
                patch.object(subprocess, "run") as run:
            with self.assertRaisesRegex(ValueError, "dataset"):
                immich.mirror(self.source, self.device, self.dest)
            run.assert_not_called()
            output.return_value = "tank zfs"
            run.side_effect = subprocess.CalledProcessError(25, "rsync")
            with self.assertRaises(subprocess.CalledProcessError):
                immich.mirror(self.source, self.device, self.dest)
            run.assert_called_once()
            self.assertIn("--dry-run", run.call_args.args[0])
            self.assertIn("--max-delete=1000", run.call_args.args[0])
