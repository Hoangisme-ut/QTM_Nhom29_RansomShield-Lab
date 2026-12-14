# Shared BK01 preflight. Run via backup-lab.sh or restore-lab.sh.
set -euo pipefail
umask 077
export LC_ALL=C
base=/srv/lab-backup
repo=$base/repo
src=/mnt/lab-source

fail() { printf 'BLOCKED: %s\n' "$*" >&2; exit 2; }
utc() { date -u +%Y-%m-%dT%H:%M:%SZ; }
log() { printf '%s %s\n' "$(utc)" "$*" | tee -a "$audit"; }
finish() {
    local code=$?
    trap - EXIT
    if [[ $operation == backup ]] && mountpoint -q "$src"; then
        log "Source remains mounted. Inspect and unmount manually."
    fi
    log "END operation=$operation exit=$code"
    exit "$code"
}
require_private() {
    [[ -d $1 && $(realpath -e "$1") == "$1" && $(stat -c %u:%a "$1") == 0:700 ]] ||
        fail "Require real, root-owned 0700 directory $1"
}
preflight() {
    operation=$1
    local run=$2
    trusted=$3
    [[ $run =~ ^R[0-9]{3}$ && $run != R000 ]] || fail "Expected R001..R999"
    [[ $trusted =~ ^[[:xdigit:]]{64}$ ]] || fail "Supply SHA-256 from independent FS01 Evidence"
    [[ $EUID == 0 && $(hostname -s | tr '[:lower:]' '[:upper:]') == BK01 ]] || fail "Requires BK01 root"
    [[ $(systemd-detect-virt --vm) == vmware ]] || fail "Requires VMware"
    local addresses routes
    addresses=$(ip -o -4 addr show scope global | awk '{print $4}')
    routes=$(ip -4 route show default)
    [[ $addresses == 10.29.20.20/24 && -z $routes ]] || fail "Check BK01 addressing"
    for dir in "$base" "$repo" "$base/staging" "$base/restore" "$base/logs"; do
        require_private "$dir"
    done
    [[ -f $repo/config && ! -L $repo/config ]] || fail "Initialize local restic repository first"
    tag=$run-B0
    stage=$base/staging/$tag
    logs=$base/logs/$tag-$operation-$(date -u +%Y%m%dT%H%M%S%NZ)
    mkdir -m 0700 "$logs"
    audit=$logs/activity.log
    trap finish EXIT
    log "START operation=$operation tag=$tag B0=$trusted logs=$logs"
    for tool in restic python3 findmnt mountpoint; do
        command -v "$tool" >/dev/null || fail "Missing $tool"
    done
    restic version | tee -a "$audit"
}
check_source() {
    mountpoint -q "$src" || fail "Mount read-only source first"
    [[ $(realpath -e "$src") == "$src" ]] || fail "Invalid mount path"
    local fs remote opts targets
    targets=$(findmnt -rnR -M "$src" -o TARGET)
    [[ $targets == "$src" ]] || fail "Nested or ambiguous source mount"
    fs=$(findmnt -rnM "$src" -o FSTYPE)
    remote=$(findmnt -rnM "$src" -o SOURCE)
    opts=$(findmnt -rnM "$src" -o OPTIONS)
    [[ $fs == cifs && $remote == //10.29.20.10/LAB_BACKUP_READ ]] || fail "Wrong SMB source"
    [[ ,$opts, != *,rw,* ]] || fail "Writable source"
    for flag in ro nosuid nodev noexec vers=3.1.1 username=backup_reader; do
        [[ ,$opts, == *",$flag,"* ]] || fail "Source lacks $flag"
    done
    log "mount=$remote type=$fs ro nosuid nodev noexec vers=3.1.1 username=backup_reader"
}
verify_tree() {
    log "VERIFY $1"
    python3 "$here/verify_restore.py" "$1" "$1/Meta/manifest.csv" --b0-sha256 "$trusted" | tee -a "$audit"
}
