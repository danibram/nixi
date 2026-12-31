"""Refuse to mirror an incomplete Immich library or an unmounted source."""

from datetime import datetime, timezone
import gzip
import os
from pathlib import Path
import re
import subprocess
import sys
import time


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def check_source(source, device):
    if source.resolve(strict=True) != source or not os.path.samefile(device, mounted_device(source.parent)):
        raise ValueError("Unexpected Immich source volume")
    for name in ("upload", "library", "backups", "profile", "thumbs", "encoded-video"):
        marker = source / name / ".immich"
        if not marker.is_file() or marker.resolve() != marker or marker.stat().st_dev != source.parent.stat().st_dev:
            raise ValueError(f"Missing or misplaced marker in {name}")
    if not any(p.is_file() and not p.is_symlink() and p.name != ".immich"
               for folder in ("upload", "library") for p in (source / folder).rglob("*")):
        raise ValueError("Empty Immich media library")
    dump = max((source / "backups").glob("immich-db-backup-*.sql.gz"), key=lambda p: p.stat().st_mtime)
    if dump.is_symlink() or not 0 <= time.time() - dump.stat().st_mtime < 36 * 3600:
        raise ValueError("Invalid or stale Immich database dump")
    header = tables = complete = False
    with gzip.open(dump, "rb") as stream:
        for line in stream:
            header |= line.rstrip() == b"-- PostgreSQL database dump"
            tables |= line.startswith(b"CREATE TABLE ")
            complete |= line.rstrip() == b"-- PostgreSQL database dump complete"
    if not (header and tables and complete):
        raise ValueError("Incomplete Immich database dump")
    return dump


def mounted_device(mount):
    return output("findmnt", "-rn", "-o", "SOURCE", "--mountpoint", mount)


def mirror(source, device, destination):
    dump = check_source(source, device)
    if destination.resolve(strict=True) != destination or not (destination / "backups/.immich").is_file():
        raise ValueError("Expected the existing Immich mirror")
    dataset, fs = output("findmnt", "-rn", "-o", "SOURCE,FSTYPE", "--target", destination).split()
    if fs != "zfs" or dataset not in ("tank", "tank/immich"):
        raise ValueError("Unexpected backup dataset")
    sync = ["rsync", "-a", "--one-file-system", "--delete-delay", "--max-delete=1000"]
    paths = ["./", str(destination) + "/"]
    # A dry run aborts on the deletion limit before the first removal.
    subprocess.run(sync + ["--dry-run"] + paths, cwd=source, check=True)
    tag = dataset + "@nixi-before-immich-"
    snapshot = tag + datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    subprocess.run(["zfs", "snapshot", snapshot], check=True)
    subprocess.run(sync + paths, cwd=source, check=True)
    saved = destination / dump.relative_to(source)
    if not saved.is_file() or saved.stat().st_size != dump.stat().st_size:
        raise ValueError("Database dump missing from the mirror")
    subprocess.run(["gzip", "-t", saved], check=True)
    names = output("zfs", "list", "-H", "-o", "name", "-t", "snapshot", "-d", "1", dataset)
    owned = sorted(s for s in names.splitlines() if re.fullmatch(re.escape(tag) + r"\d{8}T\d{6}Z", s))
    for old in owned[:-8]:
        subprocess.run(["zfs", "destroy", old], check=True)


if __name__ == "__main__":
    source, device = map(Path, sys.argv[1:3])
    if len(sys.argv) == 3:
        check_source(source, device)
    else:
        mirror(source, device, Path(sys.argv[3]))
