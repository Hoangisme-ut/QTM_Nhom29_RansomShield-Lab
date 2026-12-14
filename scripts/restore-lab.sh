#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
source "$here/lab-common.sh"
[[ $# == 3 ]] || fail "Usage: bash restore-lab.sh R001 SNAPSHOT_ID B0_SHA256"
[[ $2 =~ ^[0-9a-f]{8,64}$ ]] || fail "Explicit snapshot ID required"
preflight restore "$1" "$3"
target=$base/restore/$tag-verify
restic -r "$repo" snapshots --json > "$logs/snapshots.json"
snapshot=$(python3 "$here/snapshot_info.py" "$tag" "$logs/snapshots.json" --id "$2")
log "SNAPSHOT $snapshot"
restic -r "$repo" check --read-data | tee -a "$audit"
mkdir -m 0700 "$target"
log "RESTORE target=$target"
restic -r "$repo" restore "$snapshot" --target "$target" | tee -a "$audit"
# Accommodate both absolute staging paths and roots restored directly.
roots=()
for candidate in "$target$stage" "$target" "$target/$tag"; do
    if [[ -d $candidate/Work && -d $candidate/Protected && -d $candidate/Meta ]]; then
        roots+=("$candidate")
    fi
done
[[ ${#roots[@]} == 1 ]] || fail "Inspect restore layout: expected one root"
verify_tree "${roots[0]}"
log "VERIFIED root=${roots[0]}. FS01 ACL and client access checks still required."
