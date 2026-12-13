# Sources of the distributed binaries

Every binary that goes into the boot image (`out/halium14/boot-ut.img`) or the root filesystem image (`out/halium14/userdata-ut.img`), with its upstream source, its exact version and its licence. The licence texts are in [LICENSE](LICENSE) (GPL-3.0) and [licenses/](licenses/). [NOTICE](NOTICE) covers this repository's own files.

Checked for boot image `ca678721…` (kernel `#20`, patches `0001`–`0015`), 2026-11-12. Update this file when an input changes.

## Boot image

### Linux kernel: `Image` and `hci_vhci.ko`

- **Licence:** GPL-2.0 ([licenses/GPL-2.0.txt](licenses/GPL-2.0.txt)).
- **Base:** crDroid's [android_kernel_xiaomi_sm6375](https://github.com/crdroidandroid/android_kernel_xiaomi_sm6375), branch `14.0`, commit `42e99ef7fcd885b2e8c2ebbc7e0c700f1294c52d`.
- **Changes:** [kernel/patches/](kernel/patches/) (`0001`–`0015`; `0011`–`0014` are Ubuntu's and UBports' AppArmor patches with their original authors), and [kernel/config/halium-sunstone.fragment](kernel/config/halium-sunstone.fragment) merged on top of `moonstone_defconfig`.
- **As a git branch:** `sh tools/make-kernel-fork.sh DIR boot-<image>` makes the branch `stone-ut`: the base, one commit per patch, and a commit adding the fragment. The hashes are reproducible. Tags: `boot-ca678721` (kernel `#20`, patches `0001`–`0015`) is `e0144c10e252262c32c66aac064f8345aa2f3ad4`; `boot-16bfa7b0` (kernel `#18`, `0001`–`0010`) is `4880119163f88ac5a62aa1a1a020fded1b870413`.
- **Build:** `sh build.sh kernel` (clang/lld 21, binutils from gcc 13.3.0).
- **Module:** `hci_vhci.ko` (`drivers/bluetooth/hci_vhci.c`, which no patch changes) comes from the same build directory.
- **Module:** `ntsync.ko`, an external module built in the same build directory (`M=`):
  - source: [kernel/ntsync/](kernel/ntsync/), Linux v6.18's `drivers/misc/ntsync.c` (SHA256 `2fb92d6befb6a67cfba3ccab51bd65bc313994fe5c20c1223d3b79cb74129e45`) and `include/uapi/linux/ntsync.h` (SHA256 `006437ee52a3e04f921df77081eb5c21c44c71f598b10ac534c6ef9e78296262`), unchanged;
  - changes: `0001-ntsync-build-on-linux-5.4.patch`, applied at build time;
  - the kernel `Image` does not change with it.

### busybox (the initramfs's `/bin/busybox`)

- **Licence:** GPL-2.0.
- **Binary:** Alpine `busybox-static` 1.37.0-r31, aarch64. SHA256 `999cb969d09093a71716cfc747bb53cdada3f332c05eb5046c56e0f66a4d6d22`; its banner says "BusyBox v1.37.0 (2026-01-10 15:38:28 UTC)".
- **Source:**
  - [busybox-1.37.0.tar.bz2](https://busybox.net/downloads/busybox-1.37.0.tar.bz2), SHA512 `ad8fd06f082699774f990a53d7a73b189ed404fe0a2166aff13eae4d9d8ee5c9239493befe949c98801fe7897520dbff3ed0224faa7205854ce4fa975e18467e`;
  - Alpine's build recipe and patches: [aports `main/busybox`](https://gitlab.alpinelinux.org/alpine/aports/-/tree/c3ef5d10e6ef6528852c51f0564963e2f8c1be19/main/busybox) at commit `c3ef5d10e6ef6528852c51f0564963e2f8c1be19` (pkgrel 31).
- Alpine no longer serves this revision. A copy of the binary is in this repository's `inputs-2026-11` release; the tarball and the recipe should go with it (item 4 of [docs/roadmap-release.md](docs/roadmap-release.md)).

### UBports recovery (`/ramdisk-recovery.img` in the initramfs)

- **Licence:** various (Android: mostly Apache-2.0; Linux userspace tools: GPL).
- **Binary:** UBports CI, [halium-14.0 generic_arm64](https://ci.ubports.com/job/UBportsCommunityPortsJenkinsCI/job/ubports%252Fporting%252Fcommunity-ports%252Fjenkins-ci%252Fgeneric_arm64/job/halium-14.0/), artifact `ramdisk-recovery.img`, builds 595 and 596 (identical), SHA256 `c9c32a413b9e23a9b4ec1e0daba4e009ec485404590b74ef93059db22efaca40`.
- **Built from:**
  - `generic_arm64` branch `halium-14.0` at `9a95607a2ffbde7e4cea665936abd0ad6f831477`;
  - `halium-build-tools` at `96088c8f5e6c51e9a460ceafe86d014ac2ef01e5`;
  - both under [gitlab.com/ubports/porting/community-ports/jenkins-ci](https://gitlab.com/ubports/porting/community-ports/jenkins-ci).
- **This repository adds:** [boot/ut-recovery/](boot/ut-recovery/) (fstab, init script, images, properties).

### Patched UBports binaries (in the initramfs's overlay)

Made at build time from the exact binaries of the root filesystem below. Each patch script checks the input's and the output's SHA256.

| Shipped as | Upstream package and version | Licence | Patch |
|---|---|---|---|
| `/usr/bin/lomiri-telephony-service-handler-stone` | `lomiri-telephony-service` 0.6.2+0~20260728091107.2+ubports24.04.2~1.gbp0e2982 | GPL-3.0 | [tools/patch-telephony-ports.py](tools/patch-telephony-ports.py) |
| `/usr/share/halium-overlay/android/system/lib64/libaudioclient.so` | Halium 14 system image below (`/system/lib64/libaudioclient.so`) | Apache-2.0 | [tools/patch-libaudioclient.py](tools/patch-libaudioclient.py) |

Sources:
- the UBports packages: `apt-get source <package>=<version>` from `repo.ubports.com` (24.04-2.x);
- Halium: the Android tree named below.

### Committed binaries: Mir's Android platform

`boot/ut-init/rootfs-overlay/usr/lib/stone/mir/graphics-android2.so.16`, SHA256 `ce1c1040632eaa6ea191e0361eeeb5984c4eb1475bceb0061bb0e26f6df50855`, LGPL-3.0 ([licenses/LGPL-3.0.txt](licenses/LGPL-3.0.txt)). `display-setup.sh` bind-mounts it over the packaged module of `mir1-platform-graphics-android2-16` 1.8.0~20260320103600.20~72f96d2+ubports24.04.2 (SHA256 `146cf674…`) when that is installed. Until `docs/roadmap-release.md` item 21 this was a one-instruction byte patch of the stock module, made at boot (patched SHA256 `bc58bdfd…`).

Built by [tools/mir-android2-platform/build.sh](tools/mir-android2-platform/build.sh):
- from [mir-android2-platform](https://gitlab.com/ubports/development/core/hybris-support/mir-android2-platform) at commit `72f96d2` (the package's own);
- plus [tools/mir-android2-platform/mir-android2-platform-0001 to 0004](tools/mir-android2-platform/): 0001 is this port's ([tools/upstream/](tools/upstream/), mir-android2-platform !21); 0002 to 0004 are [giuliac-ut](https://github.com/alpha-liu-01/giuliac-ut)'s 0001 to 0003;
- in `ubuntu:24.04` with the UBports 24.04-2.x libraries (GCC 13.3, Debian's build flags). Unpatched, it has the packaged module's code size, libraries, exports and imports.

### Committed binaries: the apps' Qt platform plugins

`boot/ut-init/rootfs-overlay/usr/lib/stone/qtubuntu/`, LGPL-3.0 ([licenses/LGPL-3.0.txt](licenses/LGPL-3.0.txt)):
- `qt5/libqpa-ubuntumirclient.so`, SHA256 `a4c482786b44be41dc0477bb6769b1c3d738ba374c09ac847967bfc16416ab38`, over `qtubuntu-android`'s (SHA256 `af0545ba…`);
- `qt6/libqpa-ubuntumirclient.so`, SHA256 `677ac93335c80df13bf919e31c34202136a4be3902bd9084e26ea79127572294`, over `qtubuntu-qt6`'s (SHA256 `433aff7e…`).

Both packages are 0.66~20260611093408.21~b4f0209+ubports24.04.2; `display-setup.sh` bind-mounts each copy only over that build. Built by [tools/qtubuntu/build.sh](tools/qtubuntu/build.sh):
- from [qtubuntu](https://gitlab.com/ubports/development/core/qtubuntu) at commit `b4f0209c3d7dd59c66755927418a544722850824` (the packages' own);
- plus [tools/qtubuntu/qtubuntu-0001-*.patch](tools/qtubuntu/), from giuliac-ut;
- in `ubuntu:24.04` with the UBports 24.04-2.x libraries. The same files as giuliac-ut's (the same SHA256).

### Committed binaries: adbd

`boot/ut-init/rootfs-overlay/usr/lib/stone/adbd/adbd`, SHA256 `c8233e360569ae898383023370f26f9ae92a033e7de75b4231858b567da45859`, Apache-2.0. `display-setup.sh` bind-mounts it over the packaged `/usr/bin/adbd` of `adbd` 1:14.0.0+r45-0ubports1+0~20260505122413.7+ubports24.04.2~1.gbp6391ff (SHA256 `794973fa…`) when that is installed.

Built by [tools/adbd/build.sh](tools/adbd/build.sh):
- from Android's [packages/modules/adb](https://android.googlesource.com/platform/packages/modules/adb) at `android-14.0.0_r45` (`b8016a72…`), with UBports' [packaging/adbd](https://gitlab.com/ubports/development/core/packaging/adbd) at `6391ffe9` (its `debian/patches`), the package's own source;
- plus [tools/adbd/adbd-0001 and 0002](tools/adbd/), from [giuliac-ut](https://github.com/alpha-liu-01/giuliac-ut) (offered to UBports as adbd !12 and !13);
- in `ubuntu:24.04` with the UBports 24.04-2.x libraries, with Clang and Debian's flags as `debian/rules` does. Unpatched, it has the packaged binary's dynamic symbols, needed libraries and runpath.

### Committed binaries: Mir's and qtmir's server libraries

- `boot/ut-init/rootfs-overlay/usr/lib/stone/mir1/libmir1server.so.53`, SHA256 `1a34d94566502b27e2a5d8c46675ed8c1e8584e108a1e94e409f58f397c85a86`, over `libmir1server53` 1.8.3-0ubports1+0~20260922183534.3+ubports24.04.2~1.gbp5e637d (SHA256 `86fec110…`). Mir's server library is GPL-2.0 or GPL-3.0 ([licenses/GPL-2.0.txt](licenses/GPL-2.0.txt)). Built by [tools/mir1/build.sh](tools/mir1/build.sh) from [Mir](https://github.com/canonical/mir) v1.8.3 (the release tarball, SHA256 `47409843…`) with UBports' [packaging/mir1](https://gitlab.com/ubports/development/core/packaging/mir1) at `5e637dbb` (its `debian/patches`) and [tools/mir1/mir1-0001 to 0003](tools/mir1/), from giuliac-ut (0002 rebased).
- `boot/ut-init/rootfs-overlay/usr/lib/stone/qtmir/libqt5mir1server.so.1`, SHA256 `c47cb42e7e3a6aadd17f48e9693a7416172751957d44d994c3aaa99e987174dd`, LGPL-3.0, over `libqt5mir1server1` 0.7.2+0~20260902145802.6+ubports24.04.2~1.gbp418ba7 (SHA256 `0091f7de…`). Built by [tools/qtmir/build.sh](tools/qtmir/build.sh), with the QtMir.Application plugin, from qtmir `418ba723` and [tools/qtmir/qtmir-0001 to 0004](tools/qtmir/) (0003 and 0004 from giuliac-ut, 0004 rebased).

`display-setup.sh` bind-mounts each over the packaged library when that is installed. Both are built in `ubuntu:24.04` with the UBports 24.04-2.x libraries and Debian's flags; each has its packaged library's exported symbols, needed libraries and soname.

### Committed binaries: biometryd

`boot/ut-init/rootfs-overlay/usr/lib/stone/biometryd/`:
- `biometryd`, SHA256 `55975e1ccaa9a68d5eb4206aac9132e8065f13893ec4ca543dd54b9675bd91f8`, GPL-3.0;
- `libbiometry.so.2`, SHA256 `7792ee8ed987bbd5bfb9996543968002e69a50fab9950d9f18045def57e3d879`, LGPL-3.0 ([licenses/LGPL-3.0.txt](licenses/LGPL-3.0.txt)).

Built by [tools/biometryd/build.sh](tools/biometryd/build.sh):
- from [biometryd](https://gitlab.com/ubports/development/core/biometryd) at commit `1005154be01ed2d01f50f8f99fdaaf02cc62077b`;
- plus [tools/biometryd/biometryd-0001-dbus-fall-back-to-apparmor-label-by-pid.patch](tools/biometryd/);
- in `ubuntu:24.04` with the UBports 24.04-2.x libraries.

### Committed binaries: QtMir.Application plugin

`boot/ut-init/rootfs-overlay/usr/lib/stone/qtmir/libqtmirapplicationplugin.so`, SHA256 `9f37c44d4ea6f0fd0d2e4152d6a2b00d1db3d9f369a020f3114769f8ecd66fba`, LGPL-3.0 ([licenses/LGPL-3.0.txt](licenses/LGPL-3.0.txt)). `display-setup.sh` bind-mounts it over the packaged plugin of `qml-module-qtmir0.1` 0.7.2+0~20260902145802.6+ubports24.04.2~1.gbp418ba7 (SHA256 `0bca91be…`) when that is installed.

Built by [tools/qtmir/build.sh](tools/qtmir/build.sh):
- from [qtmir](https://gitlab.com/ubports/development/core/qtmir) at commit `418ba72318961b9a6341c0ee9d81802ef0b61ca3` (the package's own);
- plus [tools/qtmir/qtmir-0001-*.patch and qtmir-0002-*.patch](tools/qtmir/);
- in `ubuntu:24.04` with the UBports 24.04-2.x libraries (GCC 13.3, Debian's build flags).

### Copied upstream data files in the overlay

`boot/ut-init/rootfs-overlay/usr/share/stone/`:
- `audio_policy_configuration.xml`, `r_submix.xml`, `tables.xml`, `volumes.xml` (and `bluetooth.xml`, which they include):
  - edited copies of the crDroid 14 vendor's audio policy files (`/vendor/etc/audio/`), for the `module-droid-card` route of `docs/roadmap-hardware.md` item 3;
  - AOSP and The Linux Foundation, Apache-2.0 ([licenses/Apache-2.0.txt](licenses/Apache-2.0.txt)); each file keeps its header;
  - **no longer used:** the only reference is the commented-out `module-droid-card-28` line in `etc/pulse/stone-touch.pa`. They can be removed.
- `settings/brightness-PageComponent.qml`: Lomiri System Settings' brightness page (`lomiri-system-settings`, GPL-3.0) with a section added.

## Root filesystem image (unmodified upstream images)

- **Ubuntu Touch 24.04-2.x rootfs:**
  - `ubuntu-touch-android9plus-rootfs-arm64.tar.gz`, SHA256 `ec130c13…`;
  - from UBports CI [ubuntu-touch-rootfs/ubports/24.04-2.x](https://ci.ubports.com/job/ubuntu-touch-rootfs/job/ubports%252F24.04-2.x/) build 154 (2026-11-07);
  - made by [rootfs-builder-debos](https://gitlab.com/ubports/development/core/rootfs-builder-debos) at `608c8ff0ad11cb8c1d7ac291f58289b83a7ad29a` with [build-tools](https://gitlab.com/ubports/infrastructure/build-tools) at `6347090769fbb3a9ea28d1fb92c43a1dc499a8a0`;
  - the packages come from Ubuntu 24.04 (noble) and `repo.ubports.com` 24.04-2.x. `apt-get source` gives each package's source; the package list is `/var/lib/dpkg/status` in the image.
- **Halium 14 system image** (`/var/lib/lxc/android/android-rootfs.img`):
  - `halium_halium_arm64.tar.xz`, SHA256 `1b1b4213…`;
  - UBports CI halium-14.0 `generic_arm64`, first built as 586, identical through 596, from the same `generic_arm64`/`halium-build-tools` revisions as the recovery;
  - the image is `lineage_halium_arm64-userdebug 14 AP2A.240905.003`, built from Halium's Android 14 tree (LineageOS 21 based). Apache-2.0 and GPL-2.0 parts.

All the hashes above are also pinned in [tools/fetch-inputs.sh](tools/fetch-inputs.sh).

## Not distributed

crDroid 14 (`crDroidAndroid-14.0-20241212-stone-v10.11.zip`: vendor, odm, vendor_boot, dtbo) is installed by the user from crDroid's download page; it is not repackaged here.
