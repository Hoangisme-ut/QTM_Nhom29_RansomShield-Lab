"""Read-only inventory check. Exit 0 clean, 1 differences, 2 invalid input."""
import argparse
import csv
import hashlib
import json
import re
import stat
import sys
from datetime import datetime, timedelta
from pathlib import Path

PARTS = ("Work", "Protected")
FIXTURES = {f"Work/asset-{i:03}.txt" for i in range(1, 21)} | {"Protected/sentinel.txt"}
COLUMNS = ["relative_path", "size_bytes", "sha256"]


def check_type(path, directory=False):
    info = path.lstat()
    if (stat.S_ISLNK(info.st_mode) or
            getattr(info, "st_file_attributes", 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT):
        raise ValueError(f"Unexpected link: {path}")
    if not (stat.S_ISDIR if directory else stat.S_ISREG)(info.st_mode):
        raise ValueError(f"Unexpected file type: {path}")
    return info


def check_path(path, directory=False):
    if ".." in path.parts:
        raise ValueError("Parent traversal refused")
    path = path.absolute()
    for parent in reversed(path.parents):
        check_type(parent, True)
    check_type(path, directory)
    return path


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def read_manifest(path):
    expected = {}
    with check_path(path).open(encoding="utf-8-sig", newline="") as stream:
        rows = csv.DictReader(stream, strict=True)
        if rows.fieldnames != COLUMNS:
            raise ValueError("Invalid manifest columns")
        for row in rows:
            name = row["relative_path"] or ""
            size = row["size_bytes"] or ""
            sha = row["sha256"] or ""
            if (None in row or name in expected or name not in FIXTURES
                    or not re.fullmatch(r"[0-9]{1,3}", size) or int(size) > 256
                    or not re.fullmatch(r"[0-9a-fA-F]{64}", sha)):
                raise ValueError(f"Invalid or duplicate manifest row {rows.line_num}")
            expected[name] = (int(size), sha.lower())
    if expected.keys() != FIXTURES:
        raise ValueError("Expected exactly the 21 LAB29 fixtures")
    return expected


def validate_metadata(root, trusted):
    meta = root / "Meta"
    check_type(meta, True)
    if {p.name for p in root.iterdir()} != {*PARTS, "Meta"}:
        raise ValueError("Unexpected root inventory")
    if {p.name for p in meta.iterdir()} != {"manifest.csv", "source_utc.txt", "folder-acl.csv"}:
        raise ValueError("Invalid metadata inventory")
    for path in meta.iterdir():
        if not 0 < check_type(path).st_size <= 65536:
            raise ValueError(f"Invalid metadata size: {path.name}")
    if digest(meta / "manifest.csv") != trusted:
        raise ValueError("Embedded manifest differs from independent B0")
    with (meta / "folder-acl.csv").open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream, strict=True)
        rows = list(reader)
        if (reader.fieldnames != ["part", "Owner", "Sddl"] or len(rows) != len(PARTS)
                or {row["part"] for row in rows} != set(PARTS)
                or any(None in row or not all(v and v.strip() for v in row.values()) for row in rows)):
            raise ValueError("Missing or invalid folder ACL records")
    raw = (meta / "source_utc.txt").read_text(encoding="utf-8-sig").strip()
    if not re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,9})?(?:Z|\+00:00)", raw):
        raise ValueError("Expected ISO UTC source time")
    # PowerShell uses seven fractional digits, which older Python releases reject.
    stamp = datetime.fromisoformat(re.sub(r"\.\d+", "", raw).replace("Z", "+00:00"))
    if stamp.utcoffset() != timedelta(0):
        raise ValueError("Expected UTC source time")
    return raw


def verify(root, manifest, trusted=None):
    root = check_path(Path(root), True)
    manifest = check_path(Path(manifest))
    if not 0 < manifest.stat().st_size <= 65536:
        raise ValueError("Unexpected manifest size")
    checksum = digest(manifest)
    source = None
    if trusted is not None:
        if checksum != trusted.lower():
            raise ValueError("Independent B0 SHA-256 mismatch")
        source = validate_metadata(root, checksum)
    expected = read_manifest(manifest)
    actual = {}
    for part in PARTS:
        folder = root / part
        check_type(folder, True)
        for path in folder.iterdir():
            info = check_type(path)
            key = path.relative_to(root).as_posix()
            # Large or additional files can never match a fixture. Avoid reading them.
            sha = digest(path) if key in expected and info.st_size <= 256 else None
            actual[key] = (info.st_size, sha)
    missing = sorted(expected.keys() - actual.keys())
    extra = sorted(actual.keys() - expected.keys())
    bad = sorted(k for k in expected.keys() & actual.keys() if expected[k] != actual[k])
    matched = len(expected) - len(missing) - len(bad)
    return dict(expected=len(expected), actual=len(actual), missing=missing, extra=extra,
                mismatch=bad, matched=matched, checksum_pct=round(100 * matched / len(expected), 2),
                inventory_ok=not (missing or extra or bad), manifest_sha256=checksum, source_utc=source)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--b0-sha256", help="FS01 Evidence hash, also enforce staging metadata")
    args = parser.parse_args(argv)
    try:
        report = verify(args.root, args.manifest, args.b0_sha256)
    except (ValueError, OSError, csv.Error) as exc:
        print(f"BLOCKED: {exc}", file=sys.stderr)
        return 2
    print(json.dumps(report, ensure_ascii=True))
    return 0 if report["inventory_ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
