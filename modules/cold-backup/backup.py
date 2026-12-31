"""Save and verify encrypted application archives on an already mounted backup volume."""

from contextlib import closing
from datetime import datetime, timezone
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import shutil
import sqlite3
import subprocess
import sys
import tarfile
import tempfile
import time
from urllib.request import urlopen


def digest(path):
    h = sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def validate_caleon(directory):
    db = directory / "history.sqlite"
    with closing(sqlite3.connect(db.as_uri() + "?mode=ro&immutable=1", uri=True)) as conn:
        conn.execute("SELECT ts FROM samples LIMIT 1")
        if conn.execute("SELECT 1 FROM credentials LIMIT 1").fetchone() and not (directory / "secrets.key").is_file():
            raise ValueError("Missing credentials key")
        if conn.execute("PRAGMA integrity_check").fetchall() != [("ok",)]:
            raise ValueError("Invalid SQLite snapshot")
    key = directory / "secrets.key"
    if key.exists() and key.stat().st_size != 32:
        raise ValueError("Invalid credentials key")
    for path in directory.rglob("*.json"):
        json.loads(path.read_bytes())


def snapshot_caleon(source, directory):
    db = source / "history.sqlite"
    with closing(sqlite3.connect(db.as_uri() + "?mode=ro", uri=True)) as live, \
            closing(sqlite3.connect(directory / db.name)) as copy:
        live.backup(copy, pages=512)
    paths = [source / name for name in ("settings.json", "secrets.key")]
    paths.extend((source / "backups").glob("*.json"))
    for path in paths:
        if path.is_symlink():
            raise ValueError("Refusing symlink")
        if path.exists():
            dest = directory / path.relative_to(source)
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, dest)


def snapshot_konae(source, directory):
    with urlopen("http://127.0.0.1:8787/_konae/health", timeout=10) as response:
        health = json.load(response)
    row = next(t for t in health["copies"]["targets"] if t["kind"] == "directory")
    age = time.time() - row["lastCutAt"] / 1000
    if row["stale"] or row["failedAppCount"] or not 0 <= age <= 5400:
        raise ValueError("No recent complete Konae copy")
    point = row["lastCopyId"]
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}T\d{2}-\d{2}-\d{2}\.\d{3}Z", point):
        raise ValueError("Invalid copy name")
    for name in (point, "revocations"):
        root = source / name
        if root.is_symlink() or not root.is_dir():
            raise ValueError("Invalid Konae copy directory")
        shutil.copytree(root, directory / name, symlinks=True)
    if any(p.is_symlink() for p in directory.rglob("*")):
        raise ValueError("Unexpected link in Konae copy")


def check_db(path):
    if not path.is_file() or not path.stat().st_size:
        raise ValueError("Missing SQLite database")
    with closing(sqlite3.connect(path.as_uri() + "?mode=ro&immutable=1", uri=True)) as conn:
        if conn.execute("PRAGMA integrity_check").fetchall() != [("ok",)]:
            raise ValueError("SQLite integrity check failed")


def validate_konae(directory):
    point, = [p for p in directory.iterdir() if p.name != "revocations"]
    if not json.loads((point / "manifest.json").read_bytes()):
        raise ValueError("Missing Konae manifest")
    check_db(point / "konae.sqlite")


def snapshot_copyparty(source, directory):
    db = source / "shares.db"
    if db.is_symlink() or not db.is_file():
        raise ValueError("Invalid shares database")
    with closing(sqlite3.connect(db.as_uri() + "?mode=ro", uri=True)) as live, \
            closing(sqlite3.connect(directory / db.name)) as copy:
        live.backup(copy, pages=512)


APPS = {
    "caleon": (snapshot_caleon, validate_caleon),
    "konae": (snapshot_konae, validate_konae),
    "copyparty": (snapshot_copyparty, lambda directory: check_db(directory / "shares.db")),
}


def verify(archive, identity, work, expected, validate):
    restored = work / "restored"
    restored.mkdir()
    with (work / "check.tar.gz").open("wb") as out:
        subprocess.run(["age", "-d", "-i", identity, archive], stdout=out, check=True)
    remaining = dict(expected)
    with tarfile.open(work / "check.tar.gz", "r:gz") as tar:
        for entry in tar:
            if not entry.isfile() or entry.name not in remaining:
                raise ValueError("Unexpected archive member")
            dest = restored / entry.name
            dest.parent.mkdir(parents=True, exist_ok=True)
            with tar.extractfile(entry) as src, dest.open("xb") as out:
                shutil.copyfileobj(src, out)
            if digest(dest) != remaining.pop(entry.name):
                raise ValueError("Restore mismatch")
    if remaining:
        raise ValueError("Incomplete backup")
    validate(restored)


def backup(source, target, identity, recipient, keep=8, app="caleon"):
    if keep < 1:
        raise ValueError("Invalid retention")
    snapshot, validate = APPS[app]
    if target.is_symlink() or source.is_symlink():
        raise ValueError("Unexpected symlink")
    target.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp, tempfile.TemporaryDirectory(dir=target) as pending:
        work = Path(tmp)
        data = work / "data"
        data.mkdir()
        snapshot(source, data)
        validate(data)
        expected = {str(p.relative_to(data)): digest(p) for p in data.rglob("*") if p.is_file()}
        with tarfile.open(work / "data.tar.gz", "w:gz", compresslevel=3, dereference=True) as tar:
            for name in expected:
                tar.add(data / name, arcname=name)
        archive = Path(pending) / "pending.age"
        with archive.open("xb") as out:
            subprocess.run(["age", "-R", str(identity) + ".pub", "-r", recipient,
                            work / "data.tar.gz"], stdout=out, check=True)
            out.flush()
            os.fsync(out.fileno())
        verify(archive, identity, work, expected, validate)
        name = datetime.now(timezone.utc).strftime(app + "-%Y%m%dT%H%M%S%fZ.tar.gz.age")
        archive.replace(target / name)
    copies = sorted(p for p in target.iterdir()
                    if re.fullmatch(app + r"-\d{8}T\d{12}Z\.tar\.gz\.age", p.name))
    for old in copies[:-keep]:
        old.unlink()
    return target / name


if __name__ == "__main__":
    os.umask(0o077)
    print(backup(Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4], app=sys.argv[5]))
