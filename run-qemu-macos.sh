#!/bin/bash
# Boot the arm64 image built by build-macos.sh in QEMU on an Apple silicon Mac.
# HVF-accelerated CPU, virtio GPU (software rendered), FHD window by default.
#
#   ./run-qemu-macos.sh                  boot (changes are discarded on exit)
#   ./run-qemu-macos.sh --persist        keep changes written to the image
#   ./run-qemu-macos.sh shot out.png     screenshot of the running VM
#   ./run-qemu-macos.sh key ret          send a key (QEMU key names: ret, spc, power...)
#   ./run-qemu-macos.sh type "text"      type text
#   ./run-qemu-macos.sh ssh [cmd...]     ssh to the guest (needs a user, see README)
#
# Env: OUT_DIR (image dir), RES (1920x1080), CPUS (4), RAM (4096), SSH_PORT (2222)
#
# The image is booted by loading its kernel and initrd directly (-kernel);
# booting through the EFI firmware + systemd-boot hangs under QEMU's
# edk2 firmware (not diagnosed).
set -euo pipefail
cd "$(dirname "$0")"

OUT_DIR="${OUT_DIR:-$PWD/../mecha-out-arm64}"
RES="${RES:-1920x1080}"
CPUS="${CPUS:-4}"
RAM="${RAM:-4096}"
SSH_PORT="${SSH_PORT:-2222}"
RUN_DIR="${RUN_DIR:-${TMPDIR:-/tmp}/mechanix-qemu}"
MON="$RUN_DIR/monitor.sock"
mkdir -p "$RUN_DIR"

monitor() { printf '%s\n' "$@" | nc -U "$MON" -w 2 >/dev/null; }

case "${1:-run}" in
    shot)
        out="${2:?usage: shot FILE.png}"
        monitor "screendump $RUN_DIR/shot.ppm"; sleep 1
        sips -s format png "$RUN_DIR/shot.ppm" --out "$out" >/dev/null
        echo "$out"; exit 0 ;;
    key)
        shift; for k in "$@"; do monitor "sendkey $k"; sleep 0.15; done; exit 0 ;;
    type)
        text="${2:?usage: type TEXT}"
        for ((i = 0; i < ${#text}; i++)); do
            c="${text:i:1}"
            case "$c" in
                [a-z0-9]) k="$c" ;;
                [A-Z]) k="shift-$(tr 'A-Z' 'a-z' <<<"$c")" ;;
                ' ') k=spc ;; '-') k=minus ;; '_') k=shift-minus ;; '.') k=dot ;;
                '@') k=shift-2 ;; '!') k=shift-1 ;; *) echo "can't type '$c'" >&2; continue ;;
            esac
            monitor "sendkey $k"; sleep 0.1
        done; exit 0 ;;
    ssh)
        shift
        exec ssh -p "$SSH_PORT" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
            -o LogLevel=ERROR "${SSH_USER:-$USER}@localhost" "$@" ;;
esac

SNAPSHOT=",snapshot=on"
[ "${1:-}" = --persist ] && SNAPSHOT=""

IMAGE="$OUT_DIR/mechanix-os.raw"
for f in "$IMAGE" "${IMAGE%.raw}.vmlinuz" "${IMAGE%.raw}.initrd"; do
    [ -f "$f" ] || { echo "missing $f (run ./build-macos.sh first)" >&2; exit 1; }
done
command -v qemu-system-aarch64 >/dev/null || { echo "install QEMU: brew install qemu" >&2; exit 1; }

rm -f "$MON"
echo "monitor: $MON  serial log: $RUN_DIR/serial.log  ssh: localhost:$SSH_PORT  display: $RES"
exec qemu-system-aarch64 -name mechanix-os \
    -accel hvf -M virt -cpu host -smp "$CPUS" -m "$RAM" \
    -kernel "${IMAGE%.raw}.vmlinuz" -initrd "${IMAGE%.raw}.initrd" \
    -append "root=/dev/vda2 rootwait console=tty0 console=ttyAMA0 selinux=0 ${EXTRA_CMDLINE:-}" \
    -drive "file=$IMAGE,if=none,id=d0,format=raw$SNAPSHOT" \
    -device virtio-blk-pci,drive=d0 \
    -device "virtio-gpu-pci,xres=${RES%x*},yres=${RES#*x}" \
    -device qemu-xhci -device usb-kbd -device usb-tablet \
    -netdev "user,id=n0,hostfwd=tcp::$SSH_PORT-:22" -device virtio-net-pci,netdev=n0 \
    -display cocoa \
    -serial "file:$RUN_DIR/serial.log" \
    -monitor "unix:$MON,server,nowait"
