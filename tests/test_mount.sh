#!/usr/bin/env bash
# Extract check_source only. All filesystem and mount queries are fake.
set -euo pipefail
cd "$(dirname "$0")/.."
for file in scripts/*.sh; do bash -n "$file"; done
source <(sed -n '/^check_source() {$/,/^}$/p' scripts/lab-common.sh)
src=/mnt/lab-source
fail() { exit 2; }
log() { :; }
mountpoint() { [[ $mounted == yes ]]; }
realpath() { echo "$src"; }
findmnt() {
    if [[ $1 == -rnR ]]; then echo "$mock_targets"; return; fi
    case "$4" in
        FSTYPE) echo "$type";;
        SOURCE) echo "$remote_path";;
        OPTIONS) echo "$options";;
        *) exit 3;;
    esac
}
reject() {
    if (check_source); then echo "Expected rejection" >&2; exit 1; fi
}
mounted=yes
mock_targets=$src
type=cifs
remote_path=//10.29.20.10/LAB_BACKUP_READ
options=ro,nosuid,nodev,noexec,vers=3.1.1,username=backup_reader
check_source
mounted=no reject
mock_targets=$src/Work reject
options=$options,rw reject
type=ext4 reject
remote_path=//10.29.10.10/LAB_WORK reject
options=${options/ro,/rw,} reject
options=${options/backup_reader/lab_user01} reject
options=${options/noexec,/} reject
echo "Bash syntax and mock mount checks OK"
