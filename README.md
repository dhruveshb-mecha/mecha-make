# Mechanix OS Build System

Build system for creating Fedora-based images for Mecha Comet devices using `mkosi`.

## Repository Layout

- `mkosi.conf` – Base mkosi configuration.
- `mkosi.conf.d/` – Package groups and additional configuration.
- `mkosi.profiles/` – Build profiles such as `comet`, `release`, and `qemu`.
- `mkosi.skeleton/` – Files copied into the image before the package manager runs.
  Note: with incremental builds, skeleton changes need a full rebuild (`-ff`).
- `mkosi.extra.comet/` – Comet-only files copied in after the OS is installed
  (USB gadget service, dnsmasq config). Applied on every build.
- `mkosi.version` – Image version.
- `build.sh` – Rootless, containerized build wrapper (see below).

## Prerequisites

Install the required tools:

```sh
sudo apt update
sudo apt install -y mkosi qemu-system-x86 ovmf debootstrap
```

## View Configuration

Show the current mkosi configuration:

```sh
mkosi summary
```

## First-boot setup (no baked-in account)

With the `onboarding` profile the image contains **no user**. On the first boot
the person picks their language, keyboard layout and time zone and creates
their own account, like on a regular Linux distribution; the device then
restarts into that account. Root stays locked and the first account is an
administrator (`wheel`).

```sh
mkosi --profile=comet,onboarding build        # or: PROFILE=comet,onboarding ./build-macos.sh
```

How it fits together (details in the
[mechanix-onboarding](https://github.com/mecha-org/mechanix-onboarding) repo):

- `mkosi.profiles/onboarding.conf` adds the `mechanix-onboarding` package. It is
  not on the Mecha package server yet: the profile installs it from the GitHub
  release that the mechanix-onboarding repo's workflow publishes, pinned to one
  build by URL. To update, change the release tag and file name there and
  rebuild with `-ff` (the package layer is cached). For local experiments, drop
  an RPM in `mkosi.packages/` (mkosi picks it up).
- `mkosi.postinst.chroot` creates no user for this profile and points greetd's
  `[initial_session]` at the `mechanix-setup` account and
  `/usr/bin/mechanix-setup-session`. It fails the build if the package is
  missing, rather than producing an image that cannot log in.
- On first boot the setup UI collects the answers and a small root helper
  creates the account and rewrites `[initial_session]` to the new user. A marker,
  `/var/lib/mechanix/setup-done`, makes later boots skip setup.
- `MECHA_USER_PASSWORD` and `MECHANIX_LOCKSCREEN_PIN` are ignored by this
  profile. Without the `onboarding` profile, everything below is unchanged.

## Development Credentials

(Without the `onboarding` profile. With it, the account is created on first boot.)

The root account is disabled.

A regular user named `mecha` is created during the build.

The build needs its password, and fails without one:

```sh
echo "MECHA_USER_PASSWORD=YOUR_PASSWORD" > mkosi.env
chmod 600 mkosi.env
```

The lock screen (part of `mechanix-launcher`) unlocks with a PIN, or with the account password if no PIN is set. To provision a PIN on built images, add it to `mkosi.env`:

```sh
echo "MECHANIX_LOCKSCREEN_PIN=YOUR_4_DIGIT_PIN" >> mkosi.env
```

Do not commit `mkosi.env`.

## Build

A profile is always required.

### Host-installed mkosi

```sh
sudo mkosi --profile=comet -f build
```

Build a release image:

```sh
sudo mkosi --profile=comet,release -f build
```

### Containerized

`./build.sh` builds inside a podman container and stamps the image version + commit SHA:

```sh
./build.sh                     # incremental comet build (mkosi -f)
./build.sh --force             # full rebuild (mkosi -ff)
./build.sh --profile=qemu      # other profiles
./build.sh --version=20260813-1200   # override the IMAGE_VERSION stamp
```

Incremental builds cache the package-install step. After editing `mkosi.skeleton/`, rebuild with `--force` (`-ff`).

### On a Mac (Apple silicon)

`./build-macos.sh` runs the same mkosi build with Apple's
[`container`](https://github.com/apple/container) instead of podman, on a
container volume, and copies the finished image to `../mecha-out-arm64/`:

```sh
./build-macos.sh                       # comet,onboarding,qemu-vm
PROFILE=comet ./build-macos.sh         # any other profile set
FAST=1 ./build-macos.sh                # -f instead of -ff
```

The `qemu-vm` profile is for virtual machines only: a VM has no Vivante GPU, so
it sets `MECHANIX_ALLOW_SOFTWARE_EGL=1` for the compositor and points the
launcher at the card node (`MECHA_GLES_DEVICE=/dev/dri/card0`). Do not use it
for real devices.

## Inspect the Image

Open a shell inside the built image:

```sh
sudo mkosi shell
```

## Test the arm64 image in QEMU on a Mac

`./run-qemu-macos.sh` boots the image from `./build-macos.sh` with
HVF-accelerated QEMU (FHD window, virtio GPU with software rendering):

```sh
./run-qemu-macos.sh                 # boot; changes are discarded on exit
./run-qemu-macos.sh shot out.png    # screenshot of the running VM
./run-qemu-macos.sh key power       # send a key (the screen blanks when idle; power wakes it)
```

It loads the kernel and initrd directly (`-kernel`); booting through the EFI
firmware and systemd-boot hangs under QEMU (not diagnosed yet).

## Test in QEMU (x86-64)

Build and boot the QEMU image:

```sh
./run-qemu.sh
```

Force a rebuild before booting:

```sh
./run-qemu.sh --build
```

If you only want to boot a prebuilt image from GitHub Actions, download the `mechanix-os-qemu-raw` and `run-qemu` artifacts, extract them into the same directory, and run:

```sh
chmod +x run-qemu.sh
./run-qemu.sh
```

## SSH over USB-C

The comet image exposes a USB ethernet gadget (`usb0` = `172.16.42.1/24`) on
the USB-C/PD port. Use `ssh mecha@172.16.42.1` to connect to the device. Only enabled for the comet profile.
