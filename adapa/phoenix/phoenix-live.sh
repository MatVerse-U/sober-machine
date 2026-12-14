#!/usr/bin/env bash
# ADAPA portable preflight. No mounting, installing, formatting or repairs.
set -u
umask 077
if [[ $# -ne 1 || ! -d "$1" || ! -w "$1" ]]; then
 echo "Usage: bash phoenix-live.sh /path/to/writable-report-volume" >&2; exit 2
fi
out="$(mktemp -d "$1/phoenix-live-$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")" || exit 2
run() {
 local label="$1"; shift
 if ! command -v "$1" >/dev/null 2>&1; then printf 'UNKNOWN missing %s\n' "$1" > "$out/$label.txt"; printf '%s\tUNKNOWN\n' "$label" >> "$out/status.tsv"; return; fi
 timeout 20 "$@" > "$out/$label.txt" 2>&1
 local rc=$?
 printf '%s\t%s\n' "$label" "$rc" >> "$out/status.tsv"
}
printf 'probe\texit_code\n' > "$out/status.tsv"
run os uname -srmo
run cpu lscpu
run memory free -b
run disk lsblk -b -o NAME,TYPE,SIZE,ROTA,RO,FSTYPE,MOUNTPOINTS
run filesystem df -hT
run pci lspci -nn
run usb lsusb
run temperatures sensors
run gpu nvidia-smi --query-gpu=temperature.gpu,utilization.gpu,driver_version,memory.total --format=csv
run smart_discovery smartctl --scan
run errors dmesg --level=err,crit,alert,emerg
printf '%s\n' 'Runtime NOT_TESTED. SMART discovery is not disk health; review before any repair. No host volume mounted or modified by this script.' > "$out/readiness.txt"
(cd "$out" && sha256sum -- *.txt status.tsv > SHA256SUMS)
printf '%s\n' "$out"
