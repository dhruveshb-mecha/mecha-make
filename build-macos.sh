#!/bin/bash
# Build the arm64 image on an Apple silicon Mac with Apple's `container` CLI
# (https://github.com/apple/container). Same mkosi build as build.sh, which
# needs podman and a Linux host; this one needs neither.
#
#   ./build-macos.sh                        comet,onboarding,qemu-vm image
#   PROFILE=comet ./build-macos.sh          any other profile set
#   FAST=1 ./build-macos.sh                 reuse the cached package layer (-f instead of -ff)
#
# The build runs on a container volume (the macOS mount can't hold the root
# filesystem's ownership); only the finished image is copied to $OUT_DIR.
# Local RPMs (e.g. mechanix-onboarding) go in mkosi.packages/.
set -euo pipefail
cd "$(dirname "$0")"

PROFILE="${PROFILE:-comet,onboarding,qemu-vm}"
OUT_DIR="${OUT_DIR:-$PWD/../mecha-out-arm64}"
VERSION="${VERSION:-$(date -u +%Y%m%d-%H%M)}"
VOLUME=mecha-work
FORCE=-ff
[ "${FAST:-0}" = 1 ] && FORCE=-f

command -v container >/dev/null || { echo "Apple's 'container' CLI is required" >&2; exit 1; }
container system status >/dev/null 2>&1 || container system start --enable-kernel-install

container image inspect mecha-build >/dev/null 2>&1 || \
    container build --arch arm64 -t mecha-build -f Containerfile .
container volume inspect "$VOLUME" >/dev/null 2>&1 || container volume create -s 60G "$VOLUME"
mkdir -p "$OUT_DIR"

echo "==> Building profile '$PROFILE' (version $VERSION) -> $OUT_DIR"
container run --rm --arch arm64 --cap-add ALL --cpus 8 --memory 12G \
    -v "$PWD":/src:ro -v "$VOLUME":/work-local -v "$OUT_DIR":/out -w /work-local \
    mecha-build bash -euxc '
        mkdir -p proj && cd proj
        # Refresh config from the checkout, keeping the package cache; drop what
        # may have been deleted or renamed since the last build.
        rm -rf mkosi.conf.d mkosi.profiles mkosi.skeleton* mkosi.extra* mkosi.packages mkosi.sandbox mkosi.repart
        cp -a /src/. .
        git config --global --add safe.directory "*"
        mkosi --profile='"$PROFILE"' --image-version='"$VERSION"' '"$FORCE"' build
        out=$(ls -t *.raw | head -1); base=${out%.raw}
        cp --sparse=always "$out" "$base.vmlinuz" "$base.initrd" /out/
        ls -lh /out'
