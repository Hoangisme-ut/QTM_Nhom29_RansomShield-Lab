#!/usr/bin/env bash
set -euo pipefail
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
source "$here/lab-common.sh"
[[ $# == 2 ]] || fail "Usage: bash backup-lab.sh R001 B0_SHA256"
preflight backup "$1" "$2"
command -v rsync >/dev/null || fail "Missing rsync"
check_source
verify_tree "$src"
mkdir -m 0700 "$stage"
log "STAGE $stage"
rsync -rt --itemize-changes "$src/" "$stage/" | tee -a "$audit"
check_source
umount "$src"
if mountpoint -q "$src"; then fail "Unmount failed"; fi
verify_tree "$stage"
log "RESTIC BACKUP start"
restic -r "$repo" backup "$stage" --tag "$tag" --json > "$logs/backup.jsonl"
restic -r "$repo" snapshots --json > "$logs/snapshots.json"
snapshot=$(python3 "$here/snapshot_info.py" "$tag" "$logs/snapshots.json" --summary "$logs/backup.jsonl")
log "SNAPSHOT $snapshot"
restic -r "$repo" check | tee -a "$audit"
log "REPO_CHECK OK"
