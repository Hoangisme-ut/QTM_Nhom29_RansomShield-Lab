"""Select exactly one restic snapshot from JSON, pinned to tag and source."""
import argparse
import json
import re
import sys


def select(rows, tag, prefix):
    if (not re.fullmatch(r"R(?!000)[0-9]{3}-B0", tag)
            or not isinstance(prefix, str) or not re.fullmatch(r"[0-9a-f]{8,64}", prefix)):
        raise ValueError("Expected a run tag and an explicit hexadecimal snapshot ID")
    if not isinstance(rows, list):
        raise ValueError("Invalid snapshot list")
    matches = []
    for row in rows:
        if (not isinstance(row, dict) or not isinstance(row.get("id"), str)
                or not re.fullmatch(r"[0-9a-f]{64}", row["id"])):
            raise ValueError("Malformed snapshot record")
        if row["id"].startswith(prefix):
            matches.append(row)
    if len(matches) != 1:
        raise ValueError("Missing or ambiguous snapshot ID")
    row = matches[0]
    tags = row.get("tags")
    if (not isinstance(tags, list) or not all(isinstance(t, str) for t in tags)
            or tag not in tags or row.get("paths") != [f"/srv/lab-backup/staging/{tag}"]):
        raise ValueError("Wrong run, tag or path")
    return row["id"]


def backup_id(lines):
    ids = []
    for line in lines:
        event = json.loads(line)
        if not isinstance(event, dict) or event.get("message_type") == "error":
            raise ValueError("Invalid or failed backup event")
        if event.get("message_type") == "summary":
            snapshot_id = event.get("snapshot_id")
            if not isinstance(snapshot_id, str) or not re.fullmatch(r"[0-9a-f]{8,64}", snapshot_id):
                raise ValueError("Invalid backup snapshot ID")
            ids.append(snapshot_id)
    if len(ids) != 1:
        raise ValueError("Missing or ambiguous backup summary")
    return ids[0]


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("tag")
    parser.add_argument("snapshots", type=argparse.FileType("r", encoding="utf-8"))
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--id")
    mode.add_argument("--summary", type=argparse.FileType("r", encoding="utf-8"))
    args = parser.parse_args()
    try:
        print(select(json.load(args.snapshots), args.tag,
                     args.id if args.id is not None else backup_id(args.summary)))
    except (KeyError, TypeError, ValueError, OSError) as exc:
        sys.exit(f"BLOCKED: {exc}")
