"""Compute one row per run from the documented UTC timeline. No inferred milestones."""
import argparse
import csv
import json
import re
import sys
from datetime import datetime, timedelta
from decimal import Decimal
from pathlib import Path

from verify_restore import FIXTURES

HEADER = "run_id,utc,actor,action,result,evidence_id".split(",")
MILESTONES = ("SOURCE_CLEAN", "IMPACT", "DETECT", "CONTAINED", "USABLE")
COUNTS = ("BLOCKED_OPS", "NEW_FILES", "MISSING_UPDATES", "RESTORE_MATCHED", "RESTORE_EXTRA")
CHECKS = ("ACL_VERIFIED", "ACCESS_VERIFIED", "INVENTORY_COMPLETE")
NA = "NA"


def timestamp(value):
    # PowerShell writes seven fractional digits. Keep the complete 100 ns precision.
    match = re.fullmatch(r"(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)(?:\.(\d{1,9}))?(?:Z|\+00:00)", value)
    if not match:
        raise ValueError(f"Expected ISO UTC timestamp: {value}")
    elapsed = datetime.fromisoformat(match[1]) - datetime(1970, 1, 1)
    return Decimal(elapsed // timedelta(seconds=1)) + Decimal("0." + (match[2] or "0"))


def read_runs(stream):
    reader = csv.DictReader(stream, strict=True)
    if reader.fieldnames != HEADER:
        raise ValueError("Invalid timeline columns")
    runs = {}
    for row in reader:
        if None in row or not all(v and v.strip() for v in row.values()):
            raise ValueError(f"Incomplete timeline line {reader.line_num}")
        run = row["run_id"]
        if not re.fullmatch(r"R[0-9]{3}", run) or run == "R000":
            raise ValueError(f"Invalid run {run}")
        action, result = row["action"].strip().upper(), row["result"].strip()
        time = None if row["utc"] == NA else timestamp(row["utc"])
        events = runs.setdefault(run, [])
        action = action.removeprefix("T_")
        if time is not None and row["evidence_id"].strip().upper() != NA and result.upper() != NA:
            events.append((time, action, result))
        elif action == "AFFECTED":
            # A missing observation must never become an explicit zero.
            events.append((Decimal(0), "AFFECTED_UNKNOWN", NA))
    return runs


def summarize(run, events):
    times, counts, assets = {}, {}, set()
    checks = {}
    usable = []
    incomplete_assets = False
    for time, action, value in sorted(events, key=lambda event: event[0]):
        ok = value.upper() in ("OK", "SUCCESS", "PASS")
        if action in MILESTONES and ok:
            if action == "SOURCE_CLEAN" and action in times and times[action] != time:
                raise ValueError(f"{run}: specify only the recovered clean point")
            times.setdefault(action, time)
            if action == "USABLE":
                usable.append(time)
        elif action == "AFFECTED":
            if value not in FIXTURES:
                raise ValueError(f"{run}: use original asset path: {value}")
            assets.add(value)
        elif action == "AFFECTED_UNKNOWN":
            incomplete_assets = True
        elif action in CHECKS:
            if action in checks and checks[action] == (time, not ok):
                raise ValueError(f"{run}: conflicting {action} at one timestamp")
            checks[action] = (time, ok)
        elif action in COUNTS and value.upper() not in ("NA", "BLOCKED"):
            if not re.fullmatch(r"[0-9]+", value) or action in counts:
                raise ValueError(f"{run}: expected one nonnegative total for {action}")
            counts[action] = int(value)

    def seconds(start, end):
        if start not in times or end not in times:
            return NA
        interval = times[end] - times[start]
        if interval < 0:
            raise ValueError(f"{run}: {end} precedes {start}; check clock and evidence")
        return float(interval)

    matched = counts.get("RESTORE_MATCHED")
    extra = counts.get("RESTORE_EXTRA")
    total = len(FIXTURES)
    if matched is not None and matched > total:
        raise ValueError(f"{run}: too many restored matches")
    complete = checks.get("INVENTORY_COMPLETE", (None, False))[1] and not incomplete_assets
    permissions = [checks[k] for k in ("ACL_VERIFIED", "ACCESS_VERIFIED") if k in checks]
    ready = matched == total and extra == 0 and len(permissions) == 2 and all(ok for _, ok in permissions)
    # USABLE alone is an explicit operator confirmation. Contradictory observations
    # invalidate it until a new service check is recorded after remediation.
    if usable:
        times.pop("USABLE")
        if matched in (None, total) and extra in (None, 0):
            for candidate in usable:
                if all(ok and t <= candidate for t, ok in permissions):
                    times["USABLE"] = candidate
                    break
    return dict(run_id=run,
                detection_latency_s=seconds("IMPACT", "DETECT"),
                containment_latency_s=seconds("DETECT", "CONTAINED"),
                impact_to_containment_s=seconds("IMPACT", "CONTAINED"),
                rpo_s=seconds("SOURCE_CLEAN", "IMPACT"),
                rto_s=seconds("IMPACT", "USABLE"),
                affected_assets=len(assets) if complete else NA,
                impact_pct=round(100 * len(assets) / total, 2) if complete else NA,
                blocked_ops=counts.get("BLOCKED_OPS", NA), new_files=counts.get("NEW_FILES", NA),
                missing_updates=counts.get("MISSING_UPDATES", NA),
                restore_checksum_pct=round(100 * matched / total, 2) if matched is not None else NA,
                restore_extra=extra if extra is not None else NA,
                restore_verified="YES" if ready else "INCOMPLETE")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("timeline", type=Path)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)
    try:
        with args.timeline.open(encoding="utf-8-sig", newline="") as stream:
            runs = read_runs(stream)
        results = [summarize(run, events) for run, events in sorted(runs.items())]
    except (ValueError, OSError, csv.Error) as exc:
        print(f"BLOCKED: {exc}", file=sys.stderr)
        return 2
    if args.json:
        print(json.dumps(results, indent=2))
    else:
        writer = csv.DictWriter(sys.stdout, fieldnames=list(summarize("", [])), lineterminator="\n")
        writer.writeheader()
        writer.writerows(results)
    return 0


if __name__ == "__main__":
    sys.exit(main())
