# Release: recovery, updates and going public

`docs/roadmap-hardware.md` and `docs/roadmap-hardware-2.md` are done.
- Every piece of hardware on this unit works, or has a recorded reason why not.
- The last image is `fced82d0…` (kernel `#17`).

That ends the bring-up on one phone. It does not yet make a port that other people can install, update, or trust. This document covers that next stage:
- a recovery;
- system updates;
- what has to change before the repository is public;
- what UBports needs to list the device.

It follows the same rules as the hardware documents:
- Fixes go into the repository.
- Live tests run on the phone first.
- The user flashes and commits.
- Do not reflash `vendor_boot`, `dtbo`, `vbmeta` or `super` without a decision recorded here first.

Checked 2026-11-11 for this document:
- the UBports installer configs (`ubports/installer-configs`, v2 schema; Nothing Phone 1 `Spacewar.yml` as a recent Halium 11+ example);
- the shared port build tools (`halium-generic-adaptation-build-tools`);
- the device list (`devices.ubuntu-touch.io`: `data/devices/*`, `portStatus.json`, `progressStages.json`);
- this phone's boot images and kernel command line;
- the tracked files of this repository.

## Where the port stands

- **Hardware:** everything in the two hardware documents works on `sunstone_cn`:
  - display at 120 Hz (with a 60/120 Hz switch), GPU, touch;
  - calls and SMS on both SIM slots; data; VoLTE; MMS (also over Wi-Fi);
  - Wi-Fi; Bluetooth audio and calls (wideband);
  - wired headsets (3.5 mm and USB); cameras; hardware video decoding;
  - sensors; GNSS; fingerprint unlock; USB MTP; microSD; IR emitter; in-call volume.
  - NFC is absent on this SKU and correctly hidden.
- **How it is built:** the Ubuntu Touch 24.04-2.x root filesystem fills the userdata partition. It boots through a custom busybox initramfs, which copies `boot/ut-init/rootfs-overlay` into the root filesystem on every boot. The Halium 14 system image runs the crDroid 14 vendor in the LXC container.
- **What it lacks for anyone else:** a recovery, an update channel, an installer, public sources, and testing beyond one unit.

## Fix order

1. Recovery. The phone has none at the moment (see below). It is needed for the UBports installer, system-image updates and factory reset, and as a way back when a boot image is bad.
2. Boot modes: offline charging and the recovery branch in the initramfs. They share the same mechanism, so they are done together.
3. Cleanup before going public: personal data, history, README, licences, a reproducible build.
4. Sources that the licences require: the kernel tree, busybox, and the patched programs.
5. Upstream the fixes that are not stone-specific, to shrink what the port has to carry.
6. Decide the port's structure: keep this layout, or move to UBports' standard community-port layout.
7. Updates: apt-safe first, then a system-image (OTA) channel.
8. UBports Installer config.
9. Device page on devices.ubuntu-touch.io.
10. The other stone variants.
11. Features not yet checked: the rest of UBports' feature matrix.
12. Security: AppArmor D-Bus and socket mediation in the kernel.
13. Bluetooth: turning Bluetooth off and on, and reconnecting.
14. System journal: the start of every boot is lost.
15. Android log (logcat) reads back empty.
16. Top panel: an indicator sits on the front camera.
17. Unofficial distribution: publish the port without waiting for UBports' approval.
18. Install on either slot: crDroid on slot `_a` hung on the boot logo.
19. NTSync for Wine on this 5.4 kernel.
20. Lomiri with Wine's windows: the screen flashes to the wallpaper, then Lomiri crashes (qtmir).
21. Fixes from giuliac-ut that apply here: the live refresh-rate switch, apps at the panel's real rate, adbd's crashes, and smaller items.
22. Release `ut24-4`, before a pause.

## 1. Recovery

Goal: a recovery that can apply UBports system images, factory-reset, and give adb access when the system does not boot. On this phone it is reached with Volume Up + Power, or `fastboot reboot recovery`.

What is seen (2026-11-11):
- stone has no recovery partition. crDroid 14 uses "recovery as boot": the stock `boot.img` ramdisk (17 MB, boot header v3) is the recovery. It contains `system/bin/recovery`, `init.recovery.qcom.rc` and `res/`, and Android's `init` picks normal boot or recovery from the kernel command line.
- The bootloader adds `androidboot.force_normal_boot=1` for a normal boot (seen in `/proc/cmdline`) and leaves it out for recovery.
- `boot_b` now holds our busybox initramfs, which never looks at that flag. So **the active slot has no recovery**: "reboot to recovery" boots Ubuntu Touch. The other slot (`boot_a`) has not been checked.
- Today the way back from a bad boot image is fastboot alone. `out/halium14/boot.img` (stock crDroid 14) and earlier images are kept.
- UBports' standard recovery is the **unified UBports recovery** (from `halium_bootable_recovery`). CI publishes it per Halium version; for this phone that is `halium-14.0`:
  `https://ci.ubports.com/job/UBportsCommunityPortsJenkinsCI/job/ubports%2Fporting%2Fcommunity-ports%2Fjenkins-ci%2Fgeneric_arm64/job/halium-14.0/lastSuccessfulBuild/artifact/ramdisk-recovery.img`.
- The shared build tools (`make-bootimage.sh`) put it into the boot image. On devices without a recovery partition they add it as a vendor ramdisk fragment, but fragments need vendor_boot header v4, and stone's `vendor_boot` is v3.
- The installer flow of recent ports (for example `Spacewar.yml`): flash boot images, format userdata ext4, reboot to recovery, then `systemimage:install` pushes the system image through that recovery.

Planned steps:
1. Read `boot_a` (root, read-only `dd`) to see whether a working crDroid recovery is still on the other slot. Optional, during the manual test.
2. Unpack the unified recovery ramdisk, and check that it runs with stone's v3 layout and our kernel: `recovery.fstab` (`slotselect`, dynamic partitions), the display, touch or keys, adb.
3. Put both ramdisks into our boot image. The initramfs `init` stays the first program: when `androidboot.force_normal_boot=1` is missing, it hands over to the recovery ramdisk's `init`; otherwise it boots Ubuntu Touch as now.
4. Manual test: `fastboot reboot recovery`; adb in recovery; a factory reset on a test userdata (decide first what reset may wipe, since the root filesystem *is* userdata here; see item 6).

### Implementation (2026-11-11)

- **The recovery:** UBports' unified recovery ramdisk, `generic_arm64` `halium-14.0` CI build 596 (15309942 bytes gzip, SHA256 `c9c32a41…`, LineageOS 14-based, `ro.ubuntu.recovery`). `tools/fetch-recovery-ramdisk.sh` downloads it into `out/recovery/` and checks it.
  - Unpacked (`out/recovery/tree`): Android `init` (`/init` → `/system/bin/init`), `recovery`, `adbd`, `fastbootd`, `system-image-upgrader` with UBports' archive keyring, and the LineageOS recovery UI.
  - It brings no `recovery.fstab` and imports `/init.recovery.${ro.hardware}.rc` (`qcom`); ports supply both.
  - Every entry is root-owned; there are no device nodes; it already has `ro.adb.secure=0` and `ro.debuggable=1`.
- **`boot/ut-recovery/`, the device files merged in:**
  - `init.recovery.qcom.rc`: crDroid 14's own, from its boot ramdisk (sets `sys.usb.controller` from `ro.boot.usbcontroller` = `4e00000.dwc3`, and the backlight).
  - `system/etc/recovery.fstab`: crDroid 14's (the logical partitions with `slotselect`, `metadata`, `persist`, `misc`, firmware mounts) **without `/data`**. userdata is the Ubuntu root filesystem, so with a `/data` entry "Factory reset" would format the whole OS. The fstab comment shows how to mount it by hand from adb. Factory reset waits for item 6.
  - `prop.append`: the USB ids and adb properties that `make-bootimage.sh` adds for unified recoveries (`ro.recovery.usb.vid=18D1`, `adb.pid=D001`, `fastboot.pid=4EE0`, `service.adb.root=1`, `ro.build.ab_update=true`).
- **`build-boot-image.sh`** (boot mode only): checks the pinned SHA256, unpacks the recovery, adds `boot/ut-recovery`, repacks with `-R 0:0`, and stores it as `/ramdisk-recovery.img` (gzip, 15249050 bytes) in our initramfs. It also adds busybox `gzip` and `cpio` links.
- **`boot/ut-init/init`**, first thing after the helpers: without `androidboot.force_normal_boot=1`, and unless `androidboot.mode=charger`, it unpacks `/ramdisk-recovery.img` into a tmpfs, unmounts `/proc`, `/sys` and `/dev`, and does `switch_root` to the recovery's `/init`. Normal boots take the old path unchanged.
- **Unlike Halium, `/lib/modules` is not moved over.** The vendor ramdisk's 49 GKI modules (`lib/modules/5.4-gki`) do not match our kernel, and Android's first-stage init skips module loading when the directory is missing (it would fail on modules that do not load). Display and keys are built into our kernel; touch in recovery may not work, and the volume and power keys drive the menu.
- **Image** `out/halium14/boot-ut.img`: 65835008 bytes (`boot_b` is 134217728), SHA256 `e8ff055e399e1459d6cf5c71dac09b02cff20fe446cdc48b57bef7627b3edc41`, kernel `#17` (byte-identical). Not yet written. The previous image (`fced82d0…`) is kept as `out/halium14/boot-ut-fced82d0.img`.
- **If the recovery does not come up:** a normal boot is unaffected (the bootloader passes `force_normal_boot=1`). Rebooting with the power key returns to Ubuntu Touch, and `out/halium14/boot-ut-fced82d0.img` restores the old image.

### First test (2026-11-11, image `e8ff055e…`)

The user entered the recovery (`sudo reboot recovery` in Ubuntu Touch); `adb devices` showed the phone in recovery. The only visible problem was very small text. Checked over adb (root):
- `ro.ubuntu.recovery=true`, slot `_b`, kernel `#17`, `sys.usb.controller=4e00000.dwc3`, adbd root, all 91 by-name partitions.
- Our init logged "recovery boot (no androidboot.force_normal_boot=1)"; Android's init: "First stage mount skipped (recovery mode)". The missing selinuxfs and `/system/build.prop` are harmless.
- **Display:** 1080 x 2400 @ 120 FPS, mode 0 ("Atomic Commit failed in DisableNonMainCrtcs" refers to secondary outputs the phone does not have).
- **Input:** `fts_ts` (touch), `gpio-keys`, `qpnp_pon` and `uinput-goodix`, so touch should work (its driver is built into our kernel).
- The recovery log's only errors are `Failed to find block device for partition system_b` (also `system_ext_b`, `product_b`, `vendor_b`, `odm_b`): the logical partitions are not mapped at startup. LineageOS maps them on demand (fastbootd, mounting); harmless for now.
- **userdata was mounted read-write at `/data`.** The recovery's `setup-fake-cache` (`ro.ubuntu.recovery.fakecache=true` from its `init.rc`) mounts userdata to provide `/cache` from `/data/cache`. Here that is the Ubuntu root filesystem, and its `cache` is a symlink to `/android/cache`, which does not resolve in recovery, so `/cache` stayed an empty directory.
- **LVM:** the recovery ships `lvm-migrate`, `lvm-fs-migrator` and `lvm-super-migrator` (UBports' LVM layout for userdata). At startup it ran only as a dry run ("not requested, skipping"). A real migration needs `ro.systemimage.use_lvm=true` in `system-image-upgrader` (not set); `lvm-migrate` also refuses userdata contents it does not recognise. Not run here.
- **`boot_a`** (read-only): boot header v3, 48120320-byte kernel, 1573252-byte ramdisk, SHA256 `efc1a895…` over 49704960 bytes. It matches no image kept in `out/` or `backups/`; most likely an early Droidian/Halium experiment from `docs/roadmap-04-05.md`. It is not a recovery; this phone's only recovery is the new one.

Changes after the test:
- **UI density:** the ramdisk ships mdpi images (font 12x22, `font_menu.png` 1152 px wide). crDroid's own recovery for stone uses an 18x32 font and a 2592x96 menu font, which is UBports' **xxhdpi** set.
  - `boot/ut-recovery/res/images` = `ubports/halium_bootable_recovery` (`halium-14.0`, `9cdb4a9`) `res-xxhdpi/images`, with `font.png` resolved from `fonts/18x32.png` (OFL, `res/OFL-fonts.txt`). That is what `make-bootimage.sh` does for `deviceinfo_unified_recovery_ui_density="xxhdpi"`.
  - The screen is about 395 PPI (between xhdpi 320 and xxhdpi 480).
- **`prop.append` gained `ro.ubuntu.recovery.fakecache=false`**, so userdata stays unmounted in recovery. Read-only properties from `prop.default` win over `init.rc`'s later `setprop`.
- New image SHA256 `2708ccaf6e01d5be7f73fec6e43760cb32ee3b8b676c4dfac546595927728b11` (kernel `#17`). Not yet written.

### Second test (2026-11-11, image `2708ccaf…`): done

User:
- "Reboot system now" from the first recovery returned to Ubuntu Touch;
- after flashing `2708ccaf…`, the recovery text is a normal size and **touch works**;
- "Enter fastboot" works (fastbootd), and `fastboot reboot` returned to Ubuntu Touch.

Checked over adb in recovery afterwards:
- `ro.ubuntu.recovery.fakecache=false`; `setup_fake_cache` ran and exited; **userdata is not mounted** (18 mounts, none of `sda19`). `lvm-migrate`: dry run only, as before.
- The rescue mount from the fstab comment works. Read-only for the test: `mount -o ro -t ext4 /dev/block/by-name/userdata /mnt/ut` showed Ubuntu 24.04.5, `/home/phablet` and 4.3G used of 100G; it unmounted cleanly.
- `adb reboot` from recovery: a normal boot (`androidboot.force_normal_boot=1`, kernel `#17`, 3 minutes later), so leaving recovery leaves no boot-into-recovery state behind.
- systemd was `degraded` only because of `logrotate.service`: "stat of /var/log/syslog failed" and `/var/log/auth.log` as well. `lxc-android-config` ships `/etc/logrotate.d/touch-syslog` for those files without `missingok`, but rsyslog is not installed on 24.04 (journald only). This is unrelated to the recovery: the timer had not fired in the earlier, short boots. It is an upstream fix (item 5).

Item 1 is done for what this layout allows:
- the recovery boots with the right density, touch and keys;
- adb works (root), and so do fastbootd and reboot;
- the Ubuntu root filesystem stays untouched unless mounted by hand.

Still open (they need the item 6 layout decision):
- factory reset (with `/data` out of the fstab, the recovery cannot format the OS);
- system-image installs through `system-image-upgrader`, which would write `ubuntu.img` and friends to the wrong place for this layout. Not to be used until then.

## 2. Boot modes: offline charging and recovery

Goal: plugging the charger into a powered-off phone shows charging and does not boot the whole system.

What is seen:
- The bootloader sets `androidboot.mode=charger` for a charger boot, and our init ignores it. So a charger boot most likely starts all of Ubuntu Touch. Not tested.
- UBports' feature matrix lists `offlineCharging`.
- Ubuntu Touch ports usually run a small charger UI from the ramdisk (Halium ramdisks have a charger mode).

Planned steps:
1. Test: power off, plug in, and see what boots.
2. Branch in the initramfs on `androidboot.mode=charger`, together with the recovery branch of item 1. Take the charger program from the Halium ramdisk, or from the unified recovery if it has one.

### What a boot was asked to be (2026-11-11)

The user reports that offline charging "already works". That alone does not say whether the phone charges with the system off (the PMIC and the bootloader charge without any boot), or whether it boots all of Ubuntu Touch while plugged in. The journal cannot tell: as `phablet` it shows only some boots, truncated. The bootloader passes its keys on the kernel command line only (no `/proc/bootconfig` on 5.4).

So `boot/ut-init/init` now appends one line per normal boot to **`/stone-boot-modes.log`** on the root filesystem (the last 50 boots are kept):
- `mode=`: `androidboot.mode` (`charger` for a charger boot, otherwise `none`);
- `force_normal_boot=`: the recovery flag;
- `pon=`: the PMIC's power-on reason from the kernel log, for example "Triggered from Hard Reset and 'cold' boot" (this boot). A charger insertion and a power key press are reported differently.

Recovery boots are not logged: they leave before the root filesystem is mounted. The ramdisk gained busybox `tail`, `cut` and `mv` for this.

First charger test (image `983f1711…`, 2026-11-11). The user powered off, plugged into the PC, and saw the charging animation; then the phone booted normally. `/stone-boot-modes.log`:

```
mode=none     force_normal_boot=y pon=Triggered from Hard Reset and 'cold' boot      (after flashing)
mode=charger  force_normal_boot=y pon=Triggered from CBL (External Power Supply) and 'cold' boot
mode=none     force_normal_boot=y pon=Triggered from Hard Reset and 'cold' boot      (right after it)
mode=none     force_normal_boot=y pon=Triggered from Hard Reset and 'cold' boot      (user's long-press reboot)
```

- The bootloader does pass `androidboot.mode=charger`, together with `force_normal_boot=1`. The power-on reason tells charger insertion (CBL) apart.
- **UT already has a charger mode.** `lxc-android-config` ships `lxc-android-config-charger-generator`: with `androidboot.mode=*charger*` it makes `charger.target` the default target. That target is only `sysinit`, `lxc-android-config` (the Android container, whose init draws the charger UI) and usb-moded; Lomiri and the session do not start.
  - In that mode `lxc-android-ready` remounts every filesystem read-only (`sysrq u`) against power cuts.
  - So our init needs no charger branch. It only has to stay out of the recovery branch, which it does.
- The charger boot ran about 13 s on USB (PC: usb-moded's fallback `04b9:0afe` from 20:09:38 to 20:09:51). Then came a reboot ("Hard Reset", most likely the power-key long press on the charger screen) into a normal boot.
- **The normal boot after the charger boot had no adb or MTP.** At init-done (about 17 s) usb-moded chose `charging_only` (`1209:0afe`, mass storage) instead of its configured `mtp_adb`, before the session started, so the session watcher saw no MTP mode and did nothing. The next boot (the user's reboot) was normal again. The early journal is lost again, so why is not known yet. A guess: usb-moded decided "wall charger, not PC" from the charger driver's reported type after a charger-mode boot.
- Not yet checked: whether the charger boot actually charges and at what current. The journal kept nothing from it.

Next: a trace across a charger boot and the boot after it (`tools/phone-debug/stone-boot-trace.sh` and `stone-boot-trace-install.sh`):
- usb-moded `-D`;
- USB gadget, usb-moded mode, the charger driver's `online`/`type`/`usb_type`, and the battery, whenever they change, for 120 s;
- in charger mode, written to `/dev/pmsg0` (pstore), because the filesystems are read-only there; the next normal boot copies `/sys/fs/pstore`.

Second charger test (2026-11-11): charger boot (`mode=charger`, CBL) for at least 2.5 min, then a long press into a normal boot. **adb worked**: the first failure did not reproduce.
- Normal boot: the charger driver reported `usb_type=SDP` (PC) throughout. `mtp_adb` came up at 18 s; the PC's libmtp reset came at 23 s; the watcher reconnected at session start (37 s) and again at the unlock (48 s).
- **The charger-mode trace was lost.** pstore was empty: the power-on reason is a "'cold' boot", which does not keep ramoops RAM. Charger-mode data has to come some other way. `sysrq u` only remounts filesystems with a block device, so `/run` stays writable: the trace now records to `/run` in charger mode and, after its 120 s, copies the result to `/var/log/stone-boot-trace/` with `/` remounted read-write for about a second (test only).
- **The battery was at 100 % (Full)**, so this test could not show charging in charger mode anyway.
- **usb-moded ran without `-D`.** An `EnvironmentFile=` wins over `Environment=`, and the image's `stone-sunstone.conf` now sets `USB_MODED_ARGS=`. The trace now writes `/run/usb-moded/zz-stone-debug.conf` (read last) in `ExecStartPre`, before usb-moded starts.
- In upstream usb-moded, `set_mode` only stores the requested mode in memory (`control_set_selected_mode`), so the watcher cannot change what a later boot selects. But `set_mode` is **rejected while usb-moded is "busy"** (and when the cable is not seen as a PC). The watcher tried to switch back to the original mode only once, so a rejection would have left the phone in `charging_only` for the whole session. It now retries up to 10 times. Live test from `/usr/local/lib/stone-test/` through a user drop-in, because the image's overlay restores `/usr/lib/stone/usb-mtp-reconnect.py` at every boot.
- The init's cleanup list now includes all of these test files.

Third charger test (2026-11-11): **no adb reproduced on the first try** (charger boot about 2 min, then a long press). The charger-mode trace saved nothing: the boot ended before its 120 s were up (now 60 s).

Cause, from usb-moded's `-D` log of the normal boot after it:
- The charger driver reported `usb_type=SDP` (PC) throughout, so **the cable was not mistaken for a wall charger**; that guess was wrong.
- At init-done (16.9 s) usb-moded chose `mtp_adb` and started `adbd.service` (appsync `systemd_wait`). At 17.25 s, right after systemd reported adbd started, it bound the UDC: `UDC: write failure: No such device`, then "mode setting failed, try charging_only". It stayed in `charging_only` for the session. The session watcher (MTP modes only) and the user's unlock did not change that; a replug did.
- `adbd.service` is `Type=notify`. adbd reports ready at "adbd started", before its USB thread opens `/dev/usb-ffs/adb/ep0` and writes the FunctionFS descriptors. A UDC bind while an FFS function has no descriptors fails with `ENODEV`.
  - In the failing boot, the bind came about 5 ms after "opening control endpoint".
  - In the good boot the order happened to be the other way round.
- It is a race in UBports' adbd unit, not stone-specific (item 5). It shows up after charger boots, presumably because of their timing.

Fix: **`etc/systemd/system/adbd.service.d/zz-stone-ffs-ready.conf`**:
- `ExecStartPost` waits, at most 5 s and never failing the unit, until `/dev/usb-ffs/adb/ep1` exists. FunctionFS creates the endpoint files once the descriptors are written, which is when a bind can succeed.
- systemd completes the start job only after `ExecStartPost`, so usb-moded's wait now covers the descriptors.
- `$` is escaped as `$$` for systemd.
- Live install with `stone-boot-trace-install.sh` (same path as in the image).

Charging in that normal boot: 92 %, `Charging`, about 420–435 mA from the PC (SDP).

Fix test (2026-11-11): the user ran several charger → long-press → normal cycles, and adb was there every time.
- `/stone-boot-modes.log` holds four `mode=charger` (CBL) boots, each followed by a normal boot.
- In the traced normal boots, no `UDC: write failure`, and `mtp_adb` came up at init-done; that held for both adbd starts (init-done at about 16.5 s, the watcher's reconnect at about 37.7 s).
- adbd's `ExecStartPost` ran with `status=0` and added about 46 ms between the main process start and "started".
- **Charger mode, traced** (`2-charger`): `charger.target` only, no Lomiri or lightdm in the journal, `Charging`, about 356–364 mA into the battery at 92 % and 4.37 V from the PC.

**Offline charging works as intended**:
- the bootloader's `androidboot.mode=charger` → `charger.target`;
- the Android container's charger UI;
- charging;
- a long press boots normally, now with adb and MTP.

Not checked: a wall charger (DCP) in charger mode, and the screen and power behaviour over a long charge.

**Image** `out/halium14/boot-ut.img` SHA256 `7593d35ca9945681379266b050146f9d2ea23f8a84b3170120afde749d9f875b`, kernel `#17` (unchanged). Compared with `983f1711…` it adds:
- the adbd `zz-stone-ffs-ready.conf` drop-in;
- the watcher's retry when switching back;
- the init cleanup of the charger-test files: the trace, the debug drop-in, the test watcher and its drop-in.

Not yet written. `983f1711…` is kept as `out/halium14/boot-ut-983f1711.img`.

### USB with the cable plugged in at boot (2026-11-11)

User: **adb never works when the phone boots with the USB cable plugged in**; it needs an unplug and a replug. This is not a hardware problem. It is usb-moded's **rescue mode**, a UBports default that is wrong for a port that boots.

What is seen:
- UBports' `usb-moded.service` sets `Environment=USB_MODED_ARGS=-r`, and ports turn it off from `/etc/default/usb-moded.d/*.conf` (UBports' `device-specific-config.conf`: "Uncomment this to disable usb-moded's rescue mode. Only do this if you're sure your device will boot.").
- With a cable plugged in when usb-moded starts, rescue mode puts the gadget in `developer_mode` and keeps it there until the cable is unplugged. That mode is RNDIS only: the phone is at `10.15.19.82`, and there is no adb.
- Boot with the cable in (image `2708ccaf…`, usb-moded running `-r`):
  - the PC got UBports' RNDIS identity `1209:0004` (`lineage_stone`, the bootloader serial) and a "Wired connection" with `10.15.19.2`;
  - `adb devices` was empty;
  - the phone answered ping on `10.15.19.82`, but ssh is off, so there was no way in.
- **The Type-C side is fine.** The kernel log of that boot shows `PowerOffCharge`, `Attached.SNK` at 1.7 s, and the gadget `CONFIGURED` at 13 s.
- A first guess blamed the Type-C controller. It came from reading `[CC_Alert] 15/15` and `Unattached.SNK` as the boot state, but those lines are what an unplug looks like. A boot service that redid Type-C detection was written and tested: it found the partner present and did nothing. It was removed again (the init deletes its files from the root filesystem).

Fix:
- `USB_MODED_ARGS=` (empty) in the overlay's `etc/default/usb-moded.d/stone-sunstone.conf`. The phone boots reliably, and when it does not, the recovery (item 1) gives adb.
- Live test: first `stone-usb-rescue-off-install.sh`, now part of `tools/phone-debug/stone-usb-install.sh`.
  - A first live test changed `stone-sunstone.conf` on the phone, and usb-moded still started with `-r`. The initramfs copies the boot image's overlay over the root filesystem on every boot, so image `2708ccaf…` put its old copy of the file back (138 bytes, dated 1970).
  - So the live test uses a drop-in the current image does not ship: `/etc/systemd/system/usb-moded.service.d/zz-stone-test-no-rescue.conf` with `Environment=USB_MODED_ARGS=`, read after the unit's `-r`. The next image's init deletes that drop-in. The image's own fix is the `stone-sunstone.conf` line.

Test with rescue mode off (drop-in, 2026-11-11):
- The RNDIS "Wired connection" is gone, but **adb and MTP still need a replug**. The PC's file manager: "Could not access device…".
- usb-moded ran without `-r`. adbd and mtp-server were running before the replug (systemd stopped them at the replug).
- Phone gadget events lined up with the PC's kernel log (the boot started at about 19:32:49):

  | Phone uptime | Phone | PC |
  |---|---|---|
  | 13.1 s | first gadget config | `04b9:0afe` USB mass storage: usb-moded's charging fallback ("in bootup; dynamic modes blocked") |
  | 15.6 s | `/run/systemd/boot-status/init-done` written | |
  | 16.7 s | mtp_adb configured | `1209:0003` (mtp_adb) |
  | 21.7 s | disconnect, connect, configured, all within about 240 ms | only "reset high-speed USB device", **no re-enumeration** |

- Nothing changed after that until the replug, which brought adb and MTP up at once.
- In upstream (Sailfish) usb-moded, `usbmoded_can_export()` is always true without `MEEGOLOCK`, and this build has no devicelock. So the screen lock does not gate the mode.
- The step at 21.7 s was first read as usb-moded reacting to the user session. The instrumented boot below showed it is the PC resetting the device.

Instrumented boot (`stone-usb-boot-trace.sh`: usb-moded `-D`, journal, gadget state every 0.2 s):
- **The phone changes mode only once:**
  - 13.3 s: `charging_only` (mass storage, `0afe`);
  - 16.5 s: init-done arrives as the D-Bus signal `com.nokia.startup.signal.init_done`, and `usb-rescue-mode-off.service` runs;
  - 16.8 s: usb-moded starts `adbd.service` (appsync), then sets `ffs.adb,mtp.mtp` and `0003` and binds the UDC;
  - 17.4 s: adbd has `FUNCTIONFS_ENABLE`, and its transport is up.
- **mtp-server starts only at 32.6 s.** It is a user-session service, started by `mtp-server-usb-moded-watcher` once the session is up.
- In between, the PC's KDE MTP backend opened the new device (`mtp-probe`: "was an MTP device") and got no answer. Five seconds later it logged `LIBMTP libusb: Attempt to reset device`; the kernel logged "reset high-speed USB device".
- On the phone that reset is the 22.6 s step: the UDC state goes `default` → `configured`, with no mode change. adbd logs `FUNCTIONFS_DISABLE`, "connection terminated", and never re-arms (no `FUNCTIONFS_ENABLE` afterwards). The PC's MTP backend has given up by then.
- **A replug works** because by then mtp-server is already running: the watcher restarts it within about 1.5 s, inside libmtp's 5 s timeout.
- Rescue mode is a separate problem. UBports' `usb-rescue-mode-off.service` clears it at init-done, but usb-moded stays in a rescue mode it has already entered "until something else is explicitly requested / cable is detached". So `-r` still has to go.

So: **the phone exposes MTP about 15 s before anything answers it, and a PC that probes MTP at once resets the device and breaks adb.** This is not stone-specific. It is a UBports usb-moded/mtp-server ordering problem and belongs in item 5. A PC without an MTP backend that probes immediately may not see it.

First fix, a system service that reconnected once mtp-server was up (`usb-mtp-reconnect.sh`, test of 2026-11-11):
- **adb now works without a replug.** The user saw adb briefly early in the boot, then gone, then back: that is adb before the PC's libmtp reset, and after the reconnect at 34 s.
- The PC saw a real disconnect and a new `0003` device, and there was no second libmtp reset.
- **MTP still failed** with "Could not access device… make sure it is unlocked", although the phone was unlocked. `kioclient ls mtp:/lineage_stone/` gives the same message.
  - KDE's `kmtpd` held the device (`/modules/kmtpd/device0`) with **no storages**. That message is KIO's text for a device without storages.
  - mtp-server never logged the requests.
  - UBports' mtp-server watches `com.lomiri.LomiriGreeter` `IsActive` on the session bus, and adds its storages only when the greeter goes inactive ("device is not locked, adding storage").
  - PC-side MTP clients read the storage list once, when the device appears. A PC that connects while the phone is locked therefore never sees the storages after the unlock. Android re-enumerates on unlock and "Allow"; UBports does not.
  - So this is not only a boot problem: **plugging into a PC while locked** should behave the same. That is another usb-moded/mtp-server issue for item 5.

Fix: **`usr/lib/stone/usb-mtp-reconnect.py`**, a user-session service (**`etc/systemd/user/stone-usb-mtp-reconnect.service`**, in `ubuntu-touch-session.target` like UBports' `mtp-server-usb-moded-watcher`):
- It does a software replug: usb-moded `set_mode` `charging_only`, then back to the same mode. The D-Bus policy allows `set_mode` for any user.
- It does this once at session start, if a PC is attached in `mtp` or `mtp_adb` mode (the boot case: the PC met no mtp-server, and its libmtp reset broke adb).
- And on an unlock, if a PC got the MTP device while the phone was locked, 1.5 s after the unlock so mtp-server has added its storages.
- With no PC attached, or in other modes, it does nothing.
- The system service from the first fix is gone; the init deletes its live-installed files.
- Live test 2026-11-11, started with `systemd-run --user` on the running phone (locked, PC attached): the start reconnect ran (`mtp_adb` → `charging_only` → `mtp_adb` in 2 s) and adb came back. KDE then had the device with no storages, as expected while locked.
- After the unlock, MTP worked (user).
- After a reboot MTP failed again, but adb worked. Expected: the watcher had only been started by hand, so that boot ran the earlier system service instead.
- Live install for the boot test: `tools/phone-debug/stone-usb-install.sh`. It installs the drop-in without rescue mode and the user watcher, and removes the boot trace, the system service and the Type-C test.
- Boot test with that installed (cable in, 2026-11-11): passed. adb came up without a replug; after the unlock, one USB reconnect, then MTP opened without a replug.
- **Image** `out/halium14/boot-ut.img` SHA256 `983f1711496c92325e1f41b6d42b6d4c7a19aac03033a4bb6d9aeb7a5ee8c30f`, kernel `#17` (unchanged). It carries:
  - `USB_MODED_ARGS=` in `stone-sunstone.conf`;
  - the session watcher;
  - the boot-mode log (`/stone-boot-modes.log`), with busybox `tail`, `cut` and `mv` added to the ramdisk;
  - init cleanup of the test files (the drop-in, the trace, the system reconnect service, the Type-C test).

  Not yet written. The previous image is kept as `out/halium14/boot-ut-2708ccaf.img`.

Also seen: the **system journal keeps only a boot's last part**. A boot with the cable in kept 75 system entries, none before the NTP sync at 42 s, while `/var/log/journal` holds many 8 MB `user-32011@…` files. It is likely journald rotation and vacuuming confused by the 1970 RTC time before the sync. Not investigated yet; it matters for bug reports (item 11).

A different bug, seen while installing this: **adbd sometimes segfaults on `adb push`**. A directory push, or a few file pushes back to back, gives `adbd.service: Main process exited, code=killed, status=11/SEGV`. systemd restarts it, and USB came back without a replug about 40 s later. The Type-C state does not change. Not investigated yet. It is UBports' adbd, so it belongs with item 5 once it can be reproduced.

## 3. Cleanup before going public

Goal: a repository that can be published without personal data, and that someone else can build from.

What is seen (tracked files, 2026-11-11):
- **Personal data:** removed from the tree on 2026-11-12. See the notes below. The email in two patch headers was left (normal for authored patches; the user's choice). Phone numbers and coordinates are only in `out/` (ignored).
- **History:** rewritten in the same pass, so the removed identifiers are not in any commit. The remote still has the old history until it is force-pushed; that push has not been done.
- **No README, LICENSE or NOTICE files.**
- **The build depends on files only this machine has:** the crDroid zip, the UBports root filesystem and the Halium image, the unpacked `out/halium14/rootfs-tree`, the kernel tree and the toolchain. All of them sit in ignored folders (47 GB checkout).
- `boot/droidian-init/` belongs to the abandoned Droidian route (`docs/roadmap-04-05.md`).
- `docs/` is a work log. There is no install guide for someone else.

Planned steps:
1. Replace personal data in the docs (IMSI, serial, Bluetooth addresses), and make the USB serial come from the bootloader (`androidboot.serialno`) or a generic value.
2. Rewrite the history (for example `git filter-repo`), or publish a fresh repository and keep this one private.
3. Add a README (what it is, the status, the supported variants, how to install, how to build), licences (item 4) and a short install guide. Keep the roadmaps as the development log.
4. A fetch script that downloads and checks (SHA256) every input:
   - the crDroid 14 zip;
   - the UBports `ubuntu-touch-android9plus-rootfs-arm64.tar.gz` and `halium_halium_arm64.tar.xz` (pinned builds);
   - the kernel source (`crdroidandroid/android_kernel_xiaomi_sm6375` `14.0` at `42e99ef7…`) with `kernel/patches/`;
   - the toolchain.

   Then a single build entry point: kernel → root filesystem tree → boot image.
5. Remove or archive `boot/droidian-init/` and the obsolete debug paths.

### Implementation notes

2026-11-12, steps 1 and 2:

- Docs no longer record the SIM identity, the device serial, or the Bluetooth adapter address (either byte order). No separate earbud address was in the tree; the hardware notes only had the phone adapter.
- The six init scripts (`boot/ut-init/init`, `init-disk`, `init-logs`, and the three under `boot/droidian-init/`) take the USB gadget serial from `androidboot.serialno` on the kernel command line. If the bootloader does not pass one, the serial is `stone`.
- History was rewritten with `git filter-repo` so those values are not in any commit. Reflogs were dropped and unreachable objects were pruned. Nothing was pushed. The patch-header email was not changed.

2026-11-12, steps 3 to 5:

- **Step 3:** `README.md` (what it is, status, variants, build, layout), `docs/install.md` (crDroid 14 v10.11 first, then `userdata` and `boot`, then `resize2fs`; recovery; going back), `LICENSE` (GPL-3.0, the user's choice; item 4, step 3) and `NOTICE` (the parts with other licences, and what the boot image combines).
- **Step 4:** `tools/fetch-inputs.sh` fetches and checks every input. `build.sh` is the entry point: `kernel`, then `rootfs`, then `boot`, or `all`.
  - Pins (SHA256, unchanged from the files used so far):
    - crDroid zip (SourceForge);
    - rootfs: UBports CI `ubuntu-touch-rootfs/ubports/24.04-2.x` build 154 (Jenkins' fingerprint of our file);
    - Halium: `halium-14.0` build 594 (identical to 586, its first build, and to 595–596);
    - recovery ramdisk: build 596 (identical to 595);
    - gcc 13.3.0 (kernel.org crosstool);
    - busybox (Alpine `busybox-static` 1.37.0-r31);
    - the kernel at `42e99ef7` (a `--depth 1` fetch of the commit, 1.5 GB).
  - The unpacked `android-rootfs.img` is checked too (`12d1606e…`).
  - **Upstream does not keep these files.** On 2026-11-12, rootfs build 152 already returned 404 (154 will follow within days), Halium 557 too, and Alpine no longer has busybox r31 (v3.23 has r30, edge 1.38.0).
    - The script falls back to a GitHub release of this repository, `inputs-2026-11` (`STONE_MIRROR` overrides). It mirrors the rootfs, Halium, the recovery ramdisk and busybox, and accepts any file only if its checksum matches.
    - `sh tools/fetch-inputs.sh --mirror-files DIR` stages the four assets with a `SHA256SUMS`. The user created the release on 2026-11-12. All four assets, downloaded with `gh release download`, match their SHA256. **The repository is still private**, so the script's anonymous download gets a 404 until it is public; until then a new machine has to fetch busybox with `gh`.
  - `build.sh kernel`:
    - Compares the kernel tree with the commit plus `kernel/patches/` (git trees built in temporary indexes, work tree untouched). It applies the patches to a clean checkout, accepts an already patched one (this machine's tree is), and refuses anything else.
    - Generates `moonstone_defconfig` plus the fragment in a scratch directory and copies it only if it changed.
    - Builds `Image modules` with clang 21 and `KCFLAGS=-Wno-implicit-enum-enum-cast`.
  - `tools/fetch-recovery-ramdisk.sh` now calls `fetch-inputs.sh recovery`.
  - Tested on 2026-11-12:
    - In an empty directory: the recovery and toolchain downloads, the kernel fetch, and a full kernel build. The patches applied cleanly; `.config` is identical to `kernel/build-14/.config`; the `hci_vhci.ko` vermagic is the same; the Image is 48130560 bytes like `#18`. A second run changed nothing (same Image SHA256).
    - The busybox download failed as expected (no release yet), with the message to place the file by hand.
    - In this checkout: `sh build.sh boot` gives `16bfa7b0…`. Its kernel and recovery files are identical to `2edde0c6…` (item 16). Its ramdisk differs only in `init`'s USB serial (steps 1 and 2; the bootloader passes `androidboot.serialno`, checked on the phone).
  - The kernel banner records the builder (`user@host`). `build.sh` now sets `KBUILD_BUILD_USER=stone` and `KBUILD_BUILD_HOST=stone-ut` (both overridable); checked with a stub `make`. Kernels up to `#18` still carry the old names; the next kernel build is the first without them.
  - **Image** `16bfa7b0531b411058fde6edaef43400b362b8428d3960cc15786a44c5229ce6` (`out/halium14/boot-ut.img`, copy `boot-ut-16bfa7b0.img`) replaces `2edde0c6…` as the image to flash (the user's choice). Written and confirmed on 2026-11-12: kernel `#18`, `stone.yaml` with the cutout settings, and `/usr/bin/logcat` on the phone.
- **Step 5:** archived, not deleted (the user's choice). `archive/README.md` explains what is there.
  - `boot/droidian-init/` → `archive/droidian-init/`, except `reboot-bootloader.c`, which moved to `boot/ut-init/` (the `trace` and `disk` images build it).
  - The 13 `tools/phone-debug/*-install.sh` live-install scripts and `stone-boot-trace.sh` → `archive/phone-debug/`; their fixes are in the image. The diagnostics stay in `tools/phone-debug/`.
  - The roadmaps keep the old paths, as a log.

## 4. Sources the licences require

Goal: anyone who gets a boot image can get its corresponding source.

What is seen: the boot image contains:
- the Linux kernel (GPL-2.0), crDroid's tree plus `kernel/patches/0001`–`0010` (`0010` since kernel `#18`) and `kernel/config/halium-sunstone.fragment`;
- busybox (GPL-2.0, `third_party/busybox-aarch64`);
- the overlay. Its programs, with their sources:
  - biometryd and its library (GPL-3.0/LGPL-3.0): built by `tools/biometryd/build.sh` from upstream plus a patch;
  - the patched UBports binaries built by `build-boot-image.sh` (telephony-service handler, Halium's `libaudioclient.so`; media-hub until item 12): patch scripts in `tools/`, applied to exact upstream versions;
  - the runtime-patched Mir platform: `display-setup.sh`, with the source patch in `tools/upstream/`.

Planned steps:
1. Publish a kernel fork: crDroid's commit plus the patches as commits, plus the config fragment. Tag every release with the boot image it went into.
2. Record each distributed binary's upstream source and version next to it (busybox version, biometryd commit, the UBports package versions the patch scripts check). Add license texts.
3. Choose a licence for this repository's own scripts. GPL-3.0 matches most UBports components; ask the user.

2026-11-12: step 3 done. The user chose GPL-3.0 (`LICENSE`); `NOTICE` lists the parts under other licences. The input mirror (item 3, step 4) redistributes the UBports rootfs, the Halium image, the recovery ramdisk and busybox. Those carry GPL parts, so their sources have to be offered as well. UBports publishes the package sources; busybox 1.37.0's source and Alpine's build recipe should go with the release.

2026-11-12, steps 1 and 2:

- **Step 1, kernel fork.**
  - `kernel/patches/0001`–`0010` are now `git format-patch` files: author `alpha-liu-01` with the GitHub noreply address, dated when each patch entered this repository, and each with a commit message. The messages were written from the roadmap entries and checked against the diffs. The diffs are unchanged (same `git patch-id` for all ten), so `build.sh` and `git apply` work as before, and `build.sh` still recognises this machine's tree as "commit plus patches".
  - `tools/make-kernel-fork.sh DIR [TAG]` makes a worktree of the kernel checkout on the branch `stone-ut`:
    - base `42e99ef7`;
    - `git am` of the ten patches (committer = author, committer date = author date);
    - one commit adding the fragment as `arch/arm64/configs/halium-sunstone.fragment`, dated by the fragment's last change here.
  - The same inputs give the same hashes: two runs gave tip `4880119163f88ac5a62aa1a1a020fded1b870413`.
  - The tree before the fragment commit is exactly this machine's patched tree (`49cd98c4…`). That is kernel `#18`'s source: `hci_core.c` (0010) was last changed at 22:04:52, before `#18` was built at 22:05:16. `hci_event.c` is newer only because 0011 was reverted, and the tree still equals commit plus 0001–0010.
  - The branch `stone-ut` and the tag `boot-16bfa7b0` exist in `third_party/android_kernel_xiaomi_sm6375` only. **Not pushed:** publishing needs a public GitHub fork of `crdroidandroid/android_kernel_xiaomi_sm6375` (forks of public repositories are public), which the user decides.
  - Tag scheme: `boot-<first 8 hex of the boot image's SHA256>` on the commit whose kernel went into that image.
- **Step 2, sources and licence texts.**
  - `SOURCES.md` lists every binary the boot and userdata images ship, with its upstream, exact version, SHA256 and licence: the kernel and `hci_vhci.ko`; busybox; the recovery ramdisk; the three patched UBports binaries; the boot-time Mir patch; biometryd; the copied data files; the rootfs and Halium images.
  - It also records the CI builds' source revisions, read from Jenkins:
    - `generic_arm64` `halium-14.0` at `9a95607a…` and `halium-build-tools` at `96088c8f…` (Halium 586/594/596);
    - `rootfs-builder-debos` at `608c8ff0…` and `build-tools` at `63470907…` (rootfs 154).
  - busybox r31 is Alpine aports commit `c3ef5d10e6ef…` (pkgrel 31, 2026-01-10, the build date in the binary's banner). `busybox-1.37.0.tar.bz2` matches the SHA512 in its APKBUILD. Both are staged for the `inputs-2026-11` release; not uploaded yet.
  - `licenses/` holds GPL-2.0, LGPL-3.0 and Apache-2.0 (GPL-3.0 is `LICENSE`); `NOTICE` and the README point to it and to `SOURCES.md`.
  - Licences checked: `media-hub` LGPL-3.0, `lomiri-telephony-service` GPL-3 (`debian/copyright`); `mir-android2-platform` GPL-3.0/LGPL-3.0, with the patched `real_hwc2_wrapper.cpp` LGPL-3.0.
  - Found on the way: `usr/share/stone/{audio_policy_configuration,r_submix,tables,volumes,bluetooth}.xml` are no longer used. Their only reference is the commented-out `module-droid-card-28` line in `stone-touch.pa`. They can be removed from the overlay.
  - The licence texts are not in the boot image itself. A release of the image should carry `LICENSE`, `licenses/`, `NOTICE` and `SOURCES.md` next to it.

## 5. Upstream the fixes

Goal: fewer binary patches and stone-only copies, which break on package updates (see "Deferred: system updates" in `docs/roadmap-hardware.md`).

Candidates, from the hardware documents:

| Fix | Upstream | Present here as |
| --- | --- | --- |
| HWC2 present-fence wait (120 Hz) | mir-android2-platform: **[!21](https://gitlab.com/ubports/development/core/hybris-support/mir-android2-platform/-/merge_requests/21)**, opened 2026-11-12 | runtime binary patch; `tools/upstream/mir-android2-platform-0001-*.patch` |
| AppArmor label by pid when D-Bus has none | biometryd. Since item 12 D-Bus has the label here, so the fallback is no longer needed. The 24.04-2.x backport of the libgbinder backend already exists: NotKit's draft **[!54](https://gitlab.com/ubports/development/core/biometryd/-/merge_requests/54)**, which we tested and reported as working ([comment](https://gitlab.com/ubports/development/core/biometryd/-/merge_requests/54#note_4222106402), 2026-11-12). Found on the way: **[#14](https://gitlab.com/ubports/development/core/biometryd/-/work_items/14)**, Lomiri aborting after a biometryd restart. | rebuilt daemon; `tools/biometryd/` |
| Port names (`output-earpiece` …) | lomiri-telephony-service: **[#76](https://gitlab.com/ubports/development/core/lomiri-telephony-service/-/work_items/76)**, opened 2026-11-12, proposing a match by PulseAudio port type (or the `[Out]`/`[In]` names) | binary patch (`tools/patch-telephony-ports.py`) |
| ~~Empty AppArmor label → "unconfined"~~ | media-hub. **Dropped** (item 12): with labels the stock binary works; the patch is in `archive/`. | none |
| `releaseAudioSessionId` hang | Halium (`libaudioclient` without AudioFlinger). **Deferred** (2026-11-12, the user's choice) until a Halium 14 build can test it from source | binary patch (`tools/patch-libaudioclient.py`) |
| mSBC through Enhanced Setup (kernels < 5.14) | No shared Halium kernel patch collection exists, so it is documented for porters: **[docs.ubports.com !724](https://gitlab.com/ubports/docs/docs.ubports.com/-/merge_requests/724)** (Sound page), linking the commit in the public kernel fork | `kernel/patches/0009` |
| First refresh-rate command after continuous splash | community stone kernel: **[xiaomi-sm6375-devs/android_kernel_xiaomi_moonstone#4](https://github.com/xiaomi-sm6375-devs/android_kernel_xiaomi_moonstone/issues/4)**, opened 2026-11-12 (issue with the one-line fix; the same code is in crDroid 16.0) | `kernel/patches/0008` |
| APN MVNO `gid` matching | ofono-apndb-plugin: **[#2](https://gitlab.com/ubports/development/core/ofono-apndb-plugin/-/work_items/2)**, opened 2026-11-12. The fix needs ofono-sailfish too; issue only, no offer to implement (the user's choice) | `tools/apndb-prefer-mvno.py`; stays downstream |
| Codec-gain in-call volume without ACDB | design note in **[docs.ubports.com !724](https://gitlab.com/ubports/docs/docs.ubports.com/-/merge_requests/724)** (Sound page) | `call_volume.py` |
| `touch-syslog` logrotate config fails without rsyslog (none on 24.04, `logrotate.service` fails every day) | lxc-android-config: **[!217](https://gitlab.com/ubports/development/core/hybris-support/lxc-android-config/-/merge_requests/217)**, opened 2026-11-12 with `missingok`. The maintainers suggested dropping the file (2026-12-04). Updated 2026-12-12 to "Drop it": the file is removed, `rm_conffile … 1.2~`, and postinst removes its 2014 diversion of rsyslog's own logrotate file instead of adding it (commit `67e8b96`, built and the diversion removal tested in a container). The force-push replaced the maintainers' rebase `b99b90f` of the old commit, which had the same content | not worked around |

Planned steps: open merge requests in that order, starting with the smallest and most general. Track their state in this table.

### Implementation notes

2026-11-12, setup (the user):
- `glab` is logged in as `alpha-liu-01` (GitHub: `gh`, same name).
- Commits to GitLab projects use the GitLab private commit address `44378856-alpha-liu-01@users.noreply.gitlab.com`, set per repository (`git config user.email`). The global git identity stays the GitHub noreply address.
- Workflow, agreed: each change is prepared locally in `out/upstream/<project>` (ignored), then built and tested on the phone. The commit and the merge-request text are shown to the user, and pushed or opened only after their yes, one at a time. Items that need maintainer input (a biometryd release, configurable port names in telephony-service, the in-call volume note) start as issues.
- Open questions, to settle when their items come up:
  - Halium's `libaudioclient`: a source test needs a Halium 14 build (about 250 GB; 193 GB free).
  - `0008` belongs on crDroid's 16.0 kernel, which this phone does not run.

**lxc-android-config `touch-syslog`** ([!217](https://gitlab.com/ubports/development/core/hybris-support/lxc-android-config/-/merge_requests/217)):
- Every `logrotate.service` run fails with only these two errors: `stat of /var/log/syslog failed` and `stat of /var/log/auth.log failed` (24.04 has no syslog daemon).
- The fix adds `missingok` to both entries. The file was unchanged upstream since "Import 0.229", and no issue or merge request about it existed.
- Tested on the phone with `logrotate -d -s <state>` as phablet: the current file exits 1 with the two errors; the fixed one says "does not exist -- skipping" for both and exits 0.
- Fork `alpha-liu-01/lxc-android-config`, branch `personal/alpha-liu-01/logrotate-missingok` (`9f531c50`); opened against `main` on 2026-11-12.

**mir-android2-platform present-fence wait** ([!21](https://gitlab.com/ubports/development/core/hybris-support/mir-android2-platform/-/merge_requests/21)):
- Upstream `main` is `72f96d2`, the same commit as the archive's 1.8.0~20260320103600.20~72f96d2. The wait came with !16 (TheKit, 2024, the HWC2 present-fence fix), marked `FIXME: is needed at all?`. Nothing open touches it; issue #3 (a 10 ms sleep assuming 60 Hz) is related.
- **Built from source:** `tools/upstream/build-mir-android2-platform.sh` cross-builds only the platform module (target `mirplatformgraphicsandroid`, tests off) for arm64 in Docker. Its Dockerfile is `ubuntu:24.04` with arm64 multiarch and the UBports 24.04-2.x repository. `PKG_CONFIG_EXECUTABLE` has to be passed as a cache variable, or CapnProto's CMake config loses it.
  - Result `2c8f5be9…`: the same `NEEDED` libraries, soname and exported symbols as the archive's module, and one `sync_wait` call fewer (5 against 6).
- **Swap test:** `tools/phone-debug/stone-mir-source-test.sh source` (root) stops lightdm, detaches the runtime patch's bind mount and bind-mounts the source build, then starts lightdm again. Runtime only; a reboot restores the image's patch.
  - A plain `umount` is "busy" even with the compositor stopped, because a root process still holds the file. So it uses `umount -l`.
  - An `EXIT` trap restarts lightdm, after one failed run left the phone without a display.
- **Measured** (`fps-panel.py`, scrolling the app drawer, panel at 120 Hz): 102–105 frames committed per second (mean 97 over 20 s, including the stop), GPU at 700 MHz. The runtime patch gave 95–103 in the same test, and stock 55–62. The user found it smooth.
- The commit is `71096b8` with the comment re-wrapped (the code is the tested build). `tools/upstream/` now holds exactly this commit as `mir-android2-platform-0001-server-dont-block-on-the-previous-frames-present-fence.patch` (author: the GitLab noreply address).
- Fork `alpha-liu-01/mir-android2-platform`, branch `personal/alpha-liu-01/hwc2-no-present-fence-wait`; opened against `main` on 2026-11-12.
- When it is merged and in the archive, remove the runtime patch from `display-setup.sh`. Its hash check already leaves an updated library alone.

**biometryd** (comment on [!54](https://gitlab.com/ubports/development/core/biometryd/-/merge_requests/54#note_4222106402), issue [#14](https://gitlab.com/ubports/development/core/biometryd/-/work_items/14)):
- **No request was needed.** NotKit's !54 (draft, 2026-09-25) backports !48, the libgbinder HIDL/AIDL backend that we build from `main`, to `ubports/24.04-2.x`. In July peat-psuwit said it was too late for 24.04-2.0 but fine for 24.04-2.1. Its CI builds passed, but no device had reported on it.
- The 24.04-2.x branch, and !54, still call `GetConnectionAppArmorSecurityContext`. Since kernel `#20` that Ubuntu dbus method works here: `gdbus … GetConnectionAppArmorSecurityContext org.freedesktop.Telepathy.MissionControl5` returned `/usr/lib/telepathy/mission-control-5`. Before item 12 it failed, which is why the port runs `main`.
- **Test of !54's own CI build** (`gbpb6cff1`, from repo.ubports.com `24.04-2.x_-_PR_biometryd_54`, SHA256 checked against the index):
  - `tools/phone-debug/stone-biometryd-mr54-test.sh on|off|log` (root) runs its daemon and library from `/home/phablet/biometryd-mr54/` through a drop-in in `/run`. No package changes.
  - The user unlocked with an enrolled finger, enrolled a new finger, unlocked with it and deleted it: all worked.
  - The daemon log showed only "Attempted to unregister path", which is #6.
- **Lomiri aborts after a biometryd restart**, with either build: `terminate called after throwing an instance of 'std::runtime_error'` / `UnknownObject: Method "IdentifyUser" … doesn't exist`, `lomiri-full-greeter` ABRT. It happened on the first fingerprint attempt after switching to !54's daemon and again after switching back.
  - Cause: the QML plugin keeps the old daemon's device and identifier objects. `dbus::stub::Identifier::identify_user()` throws from `result.value()`, and the `Q_INVOKABLE` `qml::Identifier::identifyUser()` does not catch it.
  - Filed as biometryd #14 (no earlier report in biometryd or Lomiri).
- The image keeps running our `main` build until a 24.04-2.x release has the backend. Then drop `etc/systemd/system/biometryd.service.d/zz-stone-biometryd.conf` and `usr/lib/stone/biometryd/`; the packaged daemon works since item 12.

**lomiri-telephony-service port names** (issue [#76](https://gitlab.com/ubports/development/core/lomiri-telephony-service/-/work_items/76)):
- `handler/qpulseaudioengine.cpp` (upstream `f977434a`) matches ports by name. It knows the droid names, plus the pre-PulseAudio-15 UCM names that !7 added in 2020 (`Earpiece`, `Speaker`, `Headphone`, `DigitalMic`, `HeadsetMic`). PulseAudio 16.1 on 24.04 names UCM ports `[Out] X`/`[In] X`, so a UCM device fails `if (!earpiece || !speaker) return;`.
- A broader rework of the port selection ("[handler] Improve sink and source find and select", `0355e78b`, Marius Gripsgard, 2021) was reverted in `daf06b1d` (#39) because it broke routing on android9 devices. The issue therefore keeps the droid path untouched.
- Each port has a `type` (`pa_device_port_type`, PulseAudio ≥ 14), filled from the standard UCM device names. Here: Earpiece, Speaker, Headphones, Headset, Mic, Bluetooth; `[Out] USB`, `[In] USBMic` and `[In] BluetoothMic` are Unknown.
- The issue proposes (1) a match by type when no name matched, or (2) adding the `[Out]`/`[In]` forms of the standard names. It offers a merge request for (1), tested on this device.
- Open draft !108 (fredldotme, 2025: USB-C audio as a separate card) is a different case and is only referenced.
- If (1) is chosen: rename our UCM devices `BluetoothMic` and `USBMic` to standard names, so they get a type, and write the merge request (build telephony-service from source; test earpiece, speaker, 3.5 mm, Bluetooth HFP and USB).

**APN matching by MVNO** (ofono-apndb-plugin issue [#2](https://gitlab.com/ubports/development/core/ofono-apndb-plugin/-/work_items/2)):
- The provisioning plugin is `ubports/development/core/ofono-apndb-plugin`, installed here as `ofono-sailfish-apndb-plugin` (0.20230719, `8585296`). Its `ubuntu-apndb.c` does support `mvno_type` `imsi`, `spn` and `gid` (GID1 as a case-insensitive prefix).
- **The cause:** `apndb-provision.c` passes `imsi` and `gid1` only with `UBUNTU_API`; otherwise both are `NULL`. `debian/rules` sets `-DUBUNTU_API=ON` only for the `ofono-ubports` variant. So every ofono-sailfish device skips IMSI- and GID1-matched MVNO entries.
- **It can't be fixed in the plugin alone.** Sailfish ofono's provisioning driver API (`include/gprs-provision.h`) is `get_settings(mcc, mnc, spn, …)`, with no modem or SIM handle. Upstream Sailfish ofono (`sailfishos/ofono`) never reads EF_GID1. UBports packages it in `packaging/ofono-sailfish` (16 patches, no provisioning change).
- **Proof:** `ProvisionContext` on the unused MMS context `/ril_0/context4` (no APN; Fizz carries MMS on the internet context) returned `NotAvailable`, which `gprs.c` gives only after asking the driver, and the context stayed unchanged. The journal showed `Provisioning for MCC 302, MNC 500, SPN '(null)', IMSI '(null)', GID1 '(null)'`. The journal no longer had the first provisioning (oldest boot kept: 2026-11-11 15:35).
- The issue proposes two parts: in ofono-sailfish, read EF_GID1 and add an optional `get_settings_ext(mcc, mnc, spn, imsi, gid1, …)` driver callback; in the plugin, use it in the Sailfish build. The user decided not to offer an implementation (a core telephony change).
- **So the fix stays downstream:** `tools/apndb-prefer-mvno.py` with `302 500 gid 55` in `build-boot-image.sh`. It is tied to that SIM. Another MVNO SIM needs its own arguments, and a general build-time fix is impossible, because the match depends on the SIM.

**Refresh-rate command after continuous splash** (`0008`; issue [xiaomi-sm6375-devs/android_kernel_xiaomi_moonstone#4](https://github.com/xiaomi-sm6375-devs/android_kernel_xiaomi_moonstone/issues/4)):
- **crDroid 16.0 still has it.** `crdroidandroid/android_kernel_xiaomi_stone` (16.0, `06497b24`, 2026-03-29) starts `dsi_refresh_flag` at 60 (line 3669), with the same `dsi_set_backlight_control()` check.
- **Origin:** "techpack: display: Implement backlight adjustment for 120/60 Hz" (Alexander Winkowski, 2023-08-22, "Based on veux-r-oss", Gerrit `Change-Id`). The same line is in the community tree `xiaomi-sm6375-devs/android_kernel_xiaomi_moonstone` (`lineage-23.2`). `bugsoverloaded/android_kernel_xiaomi_sm6375` 17.0 has no `dsi_panel.c` in the kernel any more.
- Neither crDroid's stone kernels (2 pull requests in total) nor the community tree (3) use pull requests much. With the user, an issue with the fix on the community tree (option 2) was chosen over a pull request or skipping it.
- On Android it would show only when the first frame is at 60 Hz (refresh rate limited to 60); not tested on Android and not reported there.

**Porting docs, AppArmor on 5.4** ([docs.ubports.com !723](https://gitlab.com/ubports/docs/docs.ubports.com/-/merge_requests/723)):
- `porting/configure_test_fix/Apparmor.rst` listed AppArmor patch sources up to 4.14 only. Its rule, "pick the most recent block of commits", fails for the FP5 5.4 kernel: its four commits are dated 2024-06-01 (three) and 2024-10-24 (one).
- The merge request adds:
  - the 5.4 source;
  - the four commit titles, in order;
  - the `U_LOCK_SECOND` build fix for newer 5.4 stable kernels, linking `310d67d7` in the public fork `alpha-liu-01/android_kernel_xiaomi_sm6375`;
  - the `features/dbus` / `network/af_unix` check.
- RST checked with docutils (no new warnings). Commit `b70e812`; fork `alpha-liu-01/docs.ubports.com`; opened 2026-11-12.
- The pipeline failed before any job ran: "The pipeline failed due to the user not being verified" (GitLab shared runners in the fork need a verified account). The user verified the account; the re-run pipeline `3061233090` passed (`build-job`, 2026-11-12).
- The fork's `stone-ut` branch was force-updated by the user; GitHub now has `stone-ut` = `boot-ca678721` = `e0144c10`.

**Porting docs, call audio without the droid card** ([docs.ubports.com !724](https://gitlab.com/ubports/docs/docs.ubports.com/-/merge_requests/724)): covers `0009` and the in-call volume note.
- **No shared kernel-patch collection:** the FP5 kernel has only stock 5.4's host-side mSBC (`esco_param_msbc`), and UBports' GitLab has no wideband or mSBC discussion. The Sound page, which only covered pulseaudio-modules-droid, was the place to tell porters about it.
- **The new section** "Call audio without pulseaudio-modules-droid" has three parts:
  - telephony-service port names, linking #76, with advice to use the standard UCM device names;
  - in-call volume: a corked `phone`-role stream mapped to the codec RX gain (`RX_RX0`/`RX_RX2 Digital Volume`, in Bolero's RX macro, checked in `rx-macro.c`), because `Voice Rx Gain` needs ACDB;
  - wideband Bluetooth calls: why kernels before 5.14 fail over SCO-over-PCM, the 5.4 patch (`a90c3a0b` in the public fork), the `bluetooth.sco_offload_msbc` / `_active` parameters (checked in `hci_conn.c`), `enable_msbc=true`, and the `BT SampleRate` race with the ringtone.
- The router and `call_volume.py` are described, not linked, because the port repository is still private.
- Commit `e231c5b` on `master`, separate from !723. Fork branch `personal/alpha-liu-01/sound-ucm-calls`; opened 2026-11-12. Pipeline `3061263577` passed (`build-job`).

**Halium `libaudioclient` hang: deferred.**
- The fix belongs in Halium's patches on LineageOS 21. Testing it from source needs a Halium 14 checkout and build: roughly 250 GB, while the internal disk has 193 GB free.
- The user decided to skip it for now. For the later build, they named their external SSD `/run/media/alpha/YMTC` (about 350 GB free). It already holds LineageOS 18.1 and 23.2 trees, so it is the build disk for Android trees on this machine.
- Until then the image keeps the binary patch (`tools/patch-libaudioclient.py`).

## 6. Port structure: keep this layout or move to UBports' standard one

Goal: a decision, recorded here, on whether the port keeps its own structure or moves to the community-port layout UBports builds, hosts and updates.

What is seen:
- **UBports' layout** (`halium-generic-adaptation-build-tools`, CI template `gsi-port-ci.yml`):
  - a `deviceinfo` file;
  - the kernel built by `build-kernel.sh`;
  - a boot image with the Halium ramdisk (`initramfs-tools-halium`, "dynparts" for dynamic partitions) and the unified recovery;
  - device files as an overlay packed into a **device tarball** (`device_<codename>.tar.xz`), which system-image installs with the root filesystem.

  The root filesystem goes into the system partition or `ubuntu.img`, not over the whole userdata partition. Recent ports resize `system_a` to 4 GiB for it (`Spacewar.yml`).
- **This port:**
  - the root filesystem is the userdata partition;
  - our own initramfs: USB gadget, mounting, the overlay copy on every boot;
  - fixes that patch installed binaries at boot (`display-setup.sh`, `stone-vendor-fixups.py`), gated on exact SHA256 hashes.
- The device page's `sources` fields (`portType: community`, `portPath`, `deviceGroup`, `deviceSource`, `kernelSource`) point into UBports' GitLab group for community ports. To be confirmed with UBports: how a new port gets a place there (usually asked in the UBports porting channel).

Planned steps:
1. List what our initramfs does that the Halium ramdisk does not, and the reverse.
2. Map `rootfs-overlay` onto a device tarball. The hash-gated runtime patches stay as boot-time scripts.
3. Decide, with the user. Moving gives UBports CI, OTA and installer support "for free", but changes the partition layout, so it means one reinstall. Staying means items 7 and 8 are this repository's own work.

**Decision (2026-11-12, the user): stay with this layout.**
- Moving mainly pays off for OTA through UBports' system-image server and a standard installer flow. Both need UBports' approval and infrastructure, and the move costs every user one reinstall.
- Staying keeps the rootfs-on-userdata layout, our initramfs and the overlay. Item 7 (updates) and item 17 (distribution) are this repository's own work.
- Revisit if UBports shows interest in hosting the port. Steps 1 and 2 above (initramfs comparison, device-tarball mapping) are only needed then.

## 7. Updates

Goal: the phone can be updated safely, first with apt, later through Settings → Updates.

What is seen:
- There is no system-image channel (`/etc/system-image/config.d` is empty); updates are apt.
- What makes `apt full-upgrade` unsafe today is listed in "Deferred: system updates" (`docs/roadmap-hardware.md`). Since then the port has added more hash-gated pieces, which an upgrade turns off (logged, not broken):
  - the Mir platform patch;
  - the Settings Brightness page;
  - the biometryd drop-in (the packaged daemon would come back if its package changes; check).
- System-image OTA needs a device tarball, CI building it, and a channel on UBports' system-image server (`devel`, then `rc`/`stable`). Those channels are run by UBports.

Planned steps:
1. Do the "Deferred: system updates" list: patch at boot from whatever binary is installed, and add a check after an upgrade.
2. Run `apt full-upgrade` once on the test phone and verify the hardware checklist.
3. After item 6: CI building the device tarball and the boot images; then ask UBports for a `devel` channel.

### Implementation notes

2026-11-12, step 1. The list in `docs/roadmap-hardware.md` ("Deferred: system updates") predated several fixes. Current inventory:

| Piece | Before | After a package update (before this step) |
|---|---|---|
| Telephony handler with UCM port names | patched copy built into the image | stock handler (wrapper's hash check): calls work, no earpiece/speaker choice |
| APN database with the MVNO rule | generated into the image | stale copy; new carriers missed |
| Mir 120 Hz patch, Settings refresh-rate page | bind mounts made at boot, hash-gated | **dpkg fails** (see below) |
| biometryd | our build via a drop-in | keeps running ours |
| Vendor fixups, `libaudioclient` | vendor partition / Halium image | not touched by apt |

- **New bug found: an `apt` upgrade of the bind-mounted files fails.**
  - dpkg installs a file by renaming the new one over the path, and a rename onto a mount point fails with `EBUSY`. Tested on the phone in an unprivileged user namespace: "[Errno 16] Device or resource busy".
  - Only two files are mounted over: `graphics-android2.so.16` (`mir1-platform-graphics-android2-16`) and `PageComponent.qml` (`lomiri-system-settings`). An update of either package would have aborted the upgrade.
- **Fix:**
  - `usr/lib/stone/update-fixups.py`:
    - `apply` regenerates the patched handler (`/usr/bin/lomiri-telephony-service-handler-stone`, only for the known build; otherwise the stale copy is removed) and `/usr/share/stone/apns-conf.xml` from the installed lineageos-apndb. It does nothing when a stamp in `/var/lib/stone/` shows them current.
    - `check` reports, and covers the display patches and the watched package versions (`usr/share/stone/tested-versions.txt`, 23 packages, the versions on the phone on 2026-11-12).
  - The MVNO rules are now a config file: `usr/share/stone/apndb-mvno.conf` (default `302 500 gid 55`), overridable by `/etc/stone/apndb-mvno.conf`, which the overlay does not replace.
  - `stone-update-fixups.service` runs `apply` at boot, before ofono and lightdm.
  - `etc/apt/apt.conf.d/99stone-update-fixups`:
    - `DPkg::Pre-Invoke`: `display-setup.sh unmount` (lazy unmount of both copies);
    - `DPkg::Post-Invoke`: `display-setup.sh mounts` (re-binds only if the files are still the known builds), then `update-fixups.py apply --apt` (quiet unless something is off).
  - `build-boot-image.sh` no longer builds those two files; it ships `patch-telephony-ports.py` and `apndb-prefer-mvno.py` in `usr/lib/stone/`. The boot image no longer needs `rootfs-tree` for them.
- **First live test: Lomiri restarted.** `display-setup.sh mounts` wrote the new patched copy with `cp` over `/run/stone-display/graphics-android2.so.16`, the file the running compositor had mapped. The compositor crashed at 16:16:28 (that second the file was written), and Lomiri restarted. The session's USB reconnect then dropped adb, and the hang-up stopped the test before apt ran (dpkg's log was unchanged).
  - Fix: build the copy as `….new`, then `mv` it into place; the running compositor keeps the old inode.
  - The test ignores SIGHUP and checks the compositor's pid.
- **Second live test** (`tools/phone-debug/stone-update-fixups-test.sh`, root), all passed, Lomiri untouched:
  1. `check` / `apply`: the regenerated `apns-conf.xml` was byte-identical to the image's (`292b93a8…`; "302/500: kept 4 gid=55 entries, dropped 4 others"), the handler copy matched `bdecab37…`, and a second `apply` reported everything current.
  2. `unmount` / `mounts`: compositor pid 56141 before and after.
  3. `apt-get install --reinstall mir1-platform-graphics-android2-16` (the same version) through apt:
     - the hook unmounted both copies, dpkg unpacked and set up the package (`ii`), and the hook re-bound both;
     - the active library is the patched `bc58bdfd…`; pid 56141 unchanged;
     - `update-fixups.py apply --apt` printed nothing (all current).
  - apt reported 18 packages not upgraded: the input for step 2.
- **Image** `out/halium14/boot-ut.img` SHA256 `82f5c1d50980b08bf0c5bc92e6b121004c12a3240d119761cb2159691a3b1fb4` (copy `boot-ut-82f5c1d5.img`), kernel `#20`.
  - Compared with `ca678721…`: kernel and recovery identical. Added: the apt hook, the service and its link, `update-fixups.py`, the two patch tools, `apndb-mvno.conf`, `tested-versions.txt`. Changed: `display-setup.sh`, the ofono drop-in comment. No longer shipped: the handler copy and `apns-conf.xml` (now generated on the phone).
  - All new files are byte-identical to the tested ones.
  - Written and confirmed on 2026-11-12:
    - `stone-update-fixups.service` finished at 13.3 s, before ofono (13.4 s) and lightdm (16.9 s). `check` reports everything current, the display patches are active, and the hook and the new `display-setup.sh` are in place.
    - Fresh-install path: with the handler copy, `apns-conf.xml` and the stamp deleted, a restart of the service logged "patched copy regenerated" and "apndb: regenerated (302/500: kept 4 gid=55 entries, dropped 4 others)". The files are again `bdecab37…` (mode 755) and `292b93a8…`.
    - A test call offered the earpiece/speaker switch (user).

2026-11-12, step 2 (`tools/phone-debug/stone-apt-upgrade.sh`, root; output in `/home/phablet/apt-upgrade/`):
- `apt-get full-upgrade` (with `--force-confold`) exited 0, and `dpkg --audit` is clean. 16 of 18 packages were upgraded:
  - glibc, perl, gstreamer base, libsoup;
  - bluebinder: an opt-in supported-commands override (`BLUEBINDER_LOCAL_SUPPORTED_COMMANDS_LE_ADD`, not set here);
  - ofono-binder-plugin and libofonobinderpluginext: azkali's "Reinstate screen-off indication filter", which stops signal and network indications while the screen is off.
- `distro-info` and `python3-distro-info` were held back ("2 not upgraded"; no error, apparently Ubuntu's phased updates).
- The apt hook did its job unattended: it lifted both display bind mounts before dpkg, restored them after, and reported the one watched package that changed (`ofono-binder-plugin`).
- After a reboot the user found everything working.
- `tested-versions.txt` was regenerated from the upgraded phone. `bluebinder` and `libofonobinderpluginext` were added to the watch list (25 packages).
- Before the upgrade: the UBports packages can be rolled back (the repository keeps old versions); most of the Ubuntu ones cannot (only the current versions are in the archive, except glibc's).

**Image** `out/halium14/boot-ut.img` SHA256 `3cdee49b2e411e6014bc86469f473108d50c7a818685c4dca2a27c161a18714f` (copy `boot-ut-3cdee49b.img`), kernel `#20`.
- It is `82f5c1d5…` plus the flashlight toggle (`docs/roadmap-hardware-2.md` item 5: `torch.py`, `stone-torch.service`, the deviceinfo keys) and the new `tested-versions.txt`.
- Kernel and recovery identical; `torch.py`, the unit and `stone.yaml` byte-identical to the tested ones.
- Written and confirmed on 2026-11-12: `stone-torch.service` started before lightdm, and the Flashlight switch works (user).

## 8. UBports Installer

Goal: install with the UBports Installer, as on the OnePlus 6T.

What is seen:
- Configs live in `ubports/installer-configs` (`v2/devices/<codename>.yml`, schema `v2/schema/device.schema.yml`). There is no stone entry yet (79 devices).
- A recent port's steps:
  1. confirm the model and the base OS, then check the unlocked bootloader;
  2. flash `boot`/`vendor_boot` downloaded from the port's releases, with SHA256;
  3. optionally resize logical partitions in fastbootd;
  4. format userdata ext4;
  5. reboot to recovery, `systemimage:install`.
- This port needs the **crDroid 14 vendor** (`vendor`, `odm` in `super`), so a user would have to install crDroid 14 first. Stock Xiaomi Android 14 firmware (HyperOS) as the base has not been tried. It would be the simpler requirement for users.

Planned steps:
1. Decide the base: crDroid 14 (tested) or stock Android 14 firmware (to test).
2. Write `stone.yml`:
   - codename and aliases for `sunstone`/`moonstone`;
   - the prerequisite step;
   - the boot image from a release.

   Needs items 1 and 7 (recovery, system image) first.
3. Test with the installer's `--file` option, then open a merge request.

## 9. Device page on devices.ubuntu-touch.io

Goal: the device appears on devices.ubuntu-touch.io.

What is seen:
- A device is a merge request to `ubports/infrastructure/devices.ubuntu-touch.io` adding `data/devices/<codename>/data.md` (name, specs, sources, contributors, links) and `releases/noble.md` (port type `Halium 14.0`, kernel version, feature matrix). Format: devices.ubuntu-touch.io/about/device-file.
- The matrix decides the shown stage ("Booting Device" … "Fully Optimized"). Its IDs:
  - **Actors:** `manualBrightness` `notificationLed` `torchlight` `vibration`
  - **Camera:** `flashlight` `photo` `video` `switchCamera`
  - **Cellular:** `carrierInfo` `dataConnection` `dualSim` `calls` `volte` `mms` `pinUnlock` `sms` `audioRoutings` `voiceCall` `volumeControl`
  - **Endurance:** `batteryLifetimeTest` `noRebootTest`
  - **GPU:** `uiBoot` `videoAcceleration`
  - **Misc:** `anboxPatches` `waydroid` `apparmorPatches` `batteryPercentage` `offlineCharging` `onlineCharging` `recoveryImage` `factoryReset` `rtcTime` `sdCard` `shutdown` `wirelessCharging` `wirelessExternalMonitor`
  - **Network:** `bluetooth` `flightMode` `fmRadio` `hotspot` `nfc` `wifi`
  - **Sensors:** `autoBrightness` `fingerprint` `gps` `proximity` `rotation` `touchscreen` `dt2w`
  - **Sound:** `earphones` `loudspeaker` `microphone` `volumeControl`
  - **USB:** `mtp` `adb` `wiredExternalMonitor`
- The page expects public sources (item 6) and, for most users, the installer (item 8). Without them it can still be listed with external links, but it would show as a port without a way to install.

Planned steps:
1. Fill the matrix from the hardware documents. Items 2 and 11 fill the unknowns. Each value cites its test.
2. Write `data.md` (Redmi Note 12 5G / POCO X5 5G specs, aliases) after items 3, 4 and 6.
3. Merge request, after the installer (or with "manual install" links if the installer is not ready).

## 10. The other stone variants

Goal: know what works on the SKUs this repository has not run on.

What is seen:
- Xiaomi ships three models on the stone device tree: one SM6375 (`moonstone`, POCO X5 5G) and two SM4375 (`sunstone`, Redmi Note 12 5G).
- The st21nfc driver names `moonstone_p_global` and `sunstone_global` as the NFC SKUs; this unit is `sunstone_cn`.
- Known differences: the SoC (moonstone), NFC, the third rear camera, and possibly display panels and fingerprint or touch vendors.
- Port pieces that depend on this unit's hardware:
  - the panel patches (`0001` reads Xiaomi's `ss-ea` flag; `0008` applies to any panel using the `BC_*HZ` commands);
  - `display-setup.sh`'s hash-gated patches;
  - the UCM profile (card `holiqrdsku1sndc`, mixer paths `qrdsku1`);
  - the camera and sensor configs;
  - the NFC drop-in (written for the variants, untested there).

Planned steps:
1. List per variant what the vendor selects by SKU (panels in the device tree, mixer paths, camera configs).
2. Find testers for `sunstone_global` and `moonstone`; give them the checklist from item 11.

### First tester report: Redmi Note 12 5G, India (2026-11-24, XDA)

An 8/256 GB unit on crDroid 10.11. It has the same panel as this unit (`m17_38_0c_0a_fhdp_dsc_vid`).
- It first hung on the boot logo because crDroid was on slot `_a`: see item 18. After the tester patched that by hand, it booted into Lomiri.
- The three SHA256-pinned vendor files matched their `vendor_a` unchanged, so the Indian vendor build is the same as this unit's.
- **Works:** display, brightness, flashlight; the SIM (Vi), VoLTE registration, incoming and outgoing calls with the microphone, mobile data; Wi-Fi; adb.
- Userdata was grown to the full partition (204 GB free).
- Not reported yet: Bluetooth, cameras, deep sleep.

## 11. Features not yet checked

From UBports' matrix and the hardware documents:
- `offlineCharging` (item 2), `recoveryImage` and `factoryReset` (item 1);
- `shutdown` and `rtcTime`: shut down, then boot and check the time (also offline);
- `batteryLifetimeTest`, `noRebootTest`, suspend and deep sleep: "Power" was skipped in `docs/roadmap-hardware-2.md` item 6 because it seemed fine; measure standby drain and uptime;
- `hotspot`, `flightMode`, `torchlight`/`flashlight`, `dt2w` (double tap to wake), `waydroid` (Android apps, a separate project), `wiredExternalMonitor` (USB-C display output, probably not on this SoC);
- calls on both SIMs at once;
- other Bluetooth headsets (only one was tested, for wideband).

## 12. Security: AppArmor mediation

Goal: confined apps are confined on D-Bus and Unix sockets too, as on UBports' supported devices.

What is seen (`docs/roadmap-hardware-2.md` item 8):
- AppArmor confines processes on this kernel (profiles load, the kernel log shows denials).
- But it has no D-Bus or socket mediation: there is no `/sys/kernel/security/apparmor/features/dbus`, and `SO_PEERSEC` gives no label.
- So dbus-daemon does not mediate D-Bus for confined apps, and services get no caller label (biometryd had to fall back to `/proc`).
- UBports' matrix tracks this as `apparmorPatches`. Halium kernels usually carry a backport of Ubuntu's AppArmor.

Planned steps:
1. Find the AppArmor backport other 5.4 Halium kernels use, and apply it as a kernel patch.
2. Check that `features/dbus` appears and that dbus-daemon then mediates, and test confined apps (Morph, camera, OpenStore apps) for new denials.

### Implementation notes

2026-11-12. Doing this before item 5 was the user's call: two of item 5's fixes (media-hub, biometryd) only exist because of this gap.

- **The kernel's AppArmor was mainline 5.4.** No `af_unix.c`, no `features/dbus` or `features/network`. `SO_PEERSEC` on the bus sockets failed with `ENOPROTOOPT` ("Protocol not available"). `GetConnectionCredentials` had no `LinuxSecurityLabel`.
- **Source of the backport:** UBports' own Fairphone 5 kernel (`kernel-fairphone-qcm6490`, `halium-11.0`, also msm 5.4) carries four patches on top of mainline AppArmor. They are now `kernel/patches/0011`–`0014`, with their original authors and dates:
  - `0011` UBUNTU: SAUCE: add/use fns to print hash string hex value (John Johansen);
  - `0012` UBUNTU: SAUCE: patch to provide compatibility with v2.x net rules (John Johansen);
  - `0013` UBUNTU: SAUCE: af_unix mediation (John Johansen). Adds `network/af_unix`, unix socket peer labels for `SO_PEERSEC`, and `features/dbus` (`mask: acquire send receive`), which tells dbus-daemon to mediate;
  - `0014` forward-port of `query_label` from AppArmor 3.0rc (Alfred Neumayer; fixed Gallery thumbnails on FP5).
  - All four apply cleanly to our tree after `0010`.
- **`0015` (ours):** in this 5.4.283 tree `unix_state_lock_nested()` takes a lock class (`enum unix_socket_lock_class`, a stable backport). `0013`'s private copy of `unix_state_double_lock()` was written for the old signature and did not compile. It now passes `U_LOCK_SECOND`, as `net/unix/af_unix.c` does.
- `build.sh` now accepts a kernel tree with the first N patches applied and applies the rest. It took this machine's tree from 10 to 15.
- **Kernel `#20`**: `#20 SMP PREEMPT Thu Nov 12 11:19:54 EST 2026`, the first built as `stone@stone-ut`. Image SHA256 `97d7776bc20569dda1108ae406a3d7003b402e7f3137887cd159d448f541e6c2`, kept as `out/halium14/Image-20`. The AppArmor files built without warnings.
- **Check:** `tools/phone-debug/stone-apparmor-check.sh`, run with sudo:
  - it reports the features, `SO_PEERSEC` on both buses, the confined services' D-Bus credentials, the confined processes and the policy cache;
  - it counts the kernel denials from `dmesg`, because `journalctl -k` has no kernel entries on this phone, even for root;
  - it counts the D-Bus denials from the journals;
  - the phablet parts go through `setpriv`. `runuser` opened a PAM session that kept `adb shell -t` from returning. Under `sudo` the session still stays open after the script ends, so the script prints a "done" line to the tty, after which Ctrl+C is safe.
- **Live test** (test image `boot-ut-test-aa.img`, `9f0b20f2…`): the user tested calls, SMS, camera, Gallery, Music, ringtone preview, Morph, GasTube, content sharing, fingerprint unlock, File Manager and notifications. Nothing broke.
  - Features: `dbus` (mask `acquire send receive`), `network` (`af_mask`, `af_unix`), `network/af_unix: yes`.
  - `SO_PEERSEC` on the system and session bus sockets: `unconfined` (dbus-daemon's label). `GetConnectionCredentials` of mission-control now includes `LinuxSecurityLabel` `/usr/lib/telepathy/mission-control-5 (enforce)`.
  - The policy cache was recompiled for the new feature set (`/var/cache/apparmor/e10c1cf9.0`).
  - **D-Bus denials:** 11, all the same: apps (Messaging, Music, Morph, Camera, Gallery) calling `com.lomiri.libertine.Service.Operations.list` on the session bus. No policy in `/usr/share/apparmor/easyprof` or the abstractions allows libertine, so it is denied by design, and the apps work.
  - **Kernel denials:** 180. Nearly all are file `open`s (`trace_marker`, CPU sysfs, `gpu_model`, the Qt shader cache, `/etc/ubuntu-touch-session.d/android.conf`, `loginuid`), a class that was already enforced before. The baseline's 0 most likely means the ring buffer had already lost them (23,500 lines after 30 minutes). The only new class: `mediascanner-extractor` `sendmsg` to `/dev/socket/logdw`, Android's log socket reached through libhybris. It only loses log lines.
- **media-hub back to stock:**
  - Our drop-in ran `/usr/lib/stone/media-hub-server`. The stock profile `/etc/apparmor.d/usr.bin.media-hub-server` attaches by path, so that copy ran unconfined.
  - With a test drop-in in `~/.config/systemd/user/` (`ExecStart=/usr/bin/media-hub-server`), the stock binary ran as `/usr/bin/media-hub-server (enforce)`.
  - It saw real caller labels (`music.ubports_music_3.3.0`, `unconfined` for Settings). The user confirmed ringtone preview, Music, and video in Gallery and GasTube.
  - Its only denials: two `Introspect` calls (on `com.canonical.Unity.Screen` and `com.lomiri.Repowerd`), plus dconf and `trace_marker` reads.
  - So the workaround is removed from the image:
    - `tools/patch-media-hub.py` and the drop-in moved to `archive/`;
    - `build-boot-image.sh` no longer builds the copy;
    - `init`'s cleanup list removes the old drop-in and `/usr/lib/stone/media-hub-server` from the rootfs;
    - `tools/phone-debug/media-hub-profile.sh` and `media-cpu-sample.sh` find media-hub under either path.
- biometryd's `/proc` fallback is no longer needed either; the rebuilt daemon stays for its HIDL backend (item 5's table).
- **Image** `out/halium14/boot-ut.img` SHA256 `ca678721ec4c82cf79ee0d6c64555a08567a7a9b5aafdf2c045e9f4ccde04aea` (copy `boot-ut-ca678721.img`), kernel `#20`. Compared with the tested `9f0b20f2…`: the same kernel and recovery; the media-hub drop-in and binary are gone; `init` has the two cleanup lines. Written and confirmed on 2026-11-12:
  - kernel `#20` running, with `features/dbus` present;
  - `/usr/lib/stone/media-hub-server` removed by `init` (the emptied `/etc/systemd/user/media-hub.service.d/` directory stays; harmless);
  - after the test drop-in was deleted, media-hub runs `/usr/bin/media-hub-server` with no drop-ins, as `/usr/bin/media-hub-server (enforce)`.
- The test drop-in `~/.config/systemd/user/media-hub.service.d/zz-zz-stone-test.conf` was deleted on 2026-11-12.
- **Kernel fork:** branch `stone-ut` is now patches `0001`–`0015`, tag `boot-ca678721` = `e0144c10e252262c32c66aac064f8345aa2f3ad4`. The tree before the fragment commit equals this machine's kernel tree that built `#20` (`a8d99f58…`). `boot-16bfa7b0` (`48801191…`, `0001`–`0010`) is kept as a tag. Published at `https://github.com/alpha-liu-01/android_kernel_xiaomi_sm6375` (the user's fork):
    - `boot-16bfa7b0` and the first `stone-ut` (`48801191`) were pushed first; `boot-ca678721` followed on 2026-11-12.
    - The new `stone-ut` was rejected as non-fast-forward, because `0011`–`0015` go before the fragment commit, so every release regenerates the branch. The tags are the permanent references; the old tip stays reachable as `boot-16bfa7b0`.
    - The branch is therefore force-updated with a lease on the previous tag: `git -C third_party/android_kernel_xiaomi_sm6375 push --force-with-lease=stone-ut:refs/tags/boot-16bfa7b0 https://github.com/alpha-liu-01/android_kernel_xiaomi_sm6375.git stone-ut`. `tools/make-kernel-fork.sh` now prints this form.

## 13. Bluetooth: power off and reconnect

User (2026-11-11), earbuds Moondrop Nekocake (paired, `Trusted: yes`):
1. "Connect automatically when detected" does not work: take the earbuds out, turn Bluetooth on, nothing happens; a manual connect works.
2. Turning Bluetooth off with the earbuds connected does not disconnect them, and turning it back on does not recover the connection. The device page's "Disconnect" works.

What is seen:
- BlueZ 5.85, default `main.conf`. The adapter is `connectable`. "Connect automatically when detected" is BlueZ's `Trusted`.
- **The toggle is an rfkill block, not BlueZ's `Powered`.** `ayatana-indicator-bluetooth` uses a `/dev/rfkill` killswitch when one exists. Here there are two Bluetooth switches: `bt_power` (the chip's power driver) and `hci0` (the vhci device that bluebinder proxies to the Android HAL). `urfkilld` also runs.
- Kernel 5.4 `hci_rfkill_set_block()` calls `hci_dev_do_close()` at once. That drops connections on the host side only: no HCI Disconnect, and page scan stays enabled. BlueZ's own power off (mgmt) disconnects every link first, which is why "Disconnect" and `Powered=false` are clean.
- Trace of the user's test (journal; the btmon trace script stopped early because of its own `set -e`, now fixed):

  | Uptime | Event |
  |---|---|
  | 966.2 s | Bluetooth off. BlueZ drops its side; `hfp_ag` "not connected". |
  | 967.4, 968.4 s | bluebinder: "Writing packet from HAL to vhci device failed: No such device or address". The controller still sends traffic for the earbud link. |
  | 975.3 s | on |
  | 1001.5 s | the earbuds reconnect, 26 s later (the user saw them disconnect, then connect) |
  | 1034.1 s | off, with the earbuds in the case |
  | 1034–1047 s | more HAL packets to the closed host while the earbuds came out |
  | 1060.7 s | on |
  | 1082.4 s | the earbuds connect, 22 s later (user: "roughly 30 seconds") |
  | 1123.5 s | control: Bluetooth on, earbuds from case to connected in under 5 s |

- So "off" only closes the host side. The Qualcomm controller behind bluebinder stays powered: it keeps the earbud link (issue 2) and keeps taking connection requests nobody answers, so the earbuds back off (issue 1, 20–30 s once Bluetooth is back on). Turning it on resets the controller (the kernel's HCI Reset at init), which ends the stale link.
- BlueZ itself does not connect anything when the adapter is powered on; it only reconnects after a link loss. Android connects the last devices on Bluetooth on.

Fixes:
- **`kernel/patches/0010-bluetooth-disconnect-links-before-rfkill-close.patch`** (kernel `#18`, Image SHA256 `2d65575614ff4f587f739906adc2f63824b5ef1b127f2dc86477d8bc70f55063`; `#17` kept as `out/halium14/Image-17`). Before an rfkill block closes the device, `hci_rfkill_quiesce()`:
  - writes Scan Enable off (BR/EDR);
  - sends HCI Disconnect (reason 0x15, remote power off) for every connected ACL and LE link;
  - waits up to 2 s for the Disconnection Complete events, then closes as before, and logs whether links were left.
  This is what a mgmt power off does.
- **`usr/lib/stone/bt-autoconnect.py`**, `stone-bt-autoconnect.service` (wanted by `bluetooth.service`). When the adapter powers on, and at start:
  - it connects (`Device1.Connect`) the paired, trusted, unblocked audio devices that were connected when Bluetooth went off. That counts devices that disconnected up to 5 s before the power off, since the kernel now disconnects first.
  - Otherwise it connects the last audio device used (`/var/lib/stone/bt-autoconnect.json`).
  - It tries once, plus one retry after 10 s; a device that is not around then connects by itself.
  - A device the user disconnected (`Device1.Disconnected` with a `.Local` reason, Bluetooth still on 5 s later) is taken off the list.
- Live test of the service (2026-11-11): started with `systemd-run --user` (BlueZ's D-Bus policy allows any user). It found the earbuds connected and stored them as the last device.
- Test image `out/halium14/boot-ut-test-k18.img` SHA256 `e596cbec340b8aad872aa16bc7f522ca3becc53812c7b2e65cb32135714529a7`: kernel `#18`, plus the service, on top of the overlay of `7593d35c…`. That image is what runs on `boot_b`; the local copy of its file was overwritten by this build. `out/halium14/boot-ut-983f1711.img` (kernel `#17`) is the kept fallback.

Test of `e596cbec…` (2026-11-11; trace `bt-trace-1`):
- **Bluetooth off now disconnects the earbuds** (user: step 3 passes). Kernel: `hci0: rfkill: no links left after disconnect`, both times.
- **On reconnects them**: off at 99.7 s, on at 103.7 s, the service's `Connect` done at 105.7 s.
- Earbuds out of the case while Bluetooth was off, then on: connected at 170.1 s, but **about 10 s after the user's toggle** (user: "a bit slow").
  - The unblock was at 153.9 s, and the adapter only came back at 166.7 s.
  - At the unblock bluebinder logged "binder transaction has failed: status = 2", "Remote has died, trying to reconnect", "Turning bluetooth off", and exited.
  - systemd restarted it, `hci0` was unregistered and registered again (URfkill "removing killswitch idx 3 hci0"), bluetoothd "Failed to set mode", and the A2DP endpoints were dropped and re-added.
  - So the Android Bluetooth HAL died while Bluetooth was off (21 s that time). It did not die during the 4 s off in step 3. Why is not known yet: logcat needs root.
- **"Disconnect" on the device page did nothing.** There is no Disconnect in bluetoothd's log at all. Likely System Settings held the device object from before `hci0` was re-created. Not confirmed yet.
- Service bug: the power-off disconnect at 99.7 s was taken for a user "Disconnect" ("was disconnected by the user") when its 5 s check ran at 105 s, with Bluetooth already back on. The device was then connected anyway (the power-on list had been taken before) and re-remembered. Fixed: the service now records when the adapter powered off and ignores local disconnects within 1 s of that.
- At first boot the service had no stored "last device" yet ("reconnecting: nothing"); the earbuds connected by themselves at 89.6 s.

Follow-up (2026-11-11):
- With the service's fix installed live, the user's Disconnect (System Settings reopened) **worked**. So the earlier "Disconnect does nothing" was System Settings holding a device object from before bluebinder re-created `hci0`; it follows from the HAL death.
- But the service did not see that Disconnect as a user action. A Disconnect sent through BlueZ (`busctl … Device1 Disconnect`, then `Connect` again) gave `Device1.Disconnected` **`org.bluez.Reason.Remote`**, "Connection terminated by remote user".
  - BlueZ disconnects with HCI reason 0x13, and this controller echoes 0x13 in Disconnection Complete instead of 0x16 (local host). Kernel 5.4 maps the event's reason only (`hci_to_mgmt_reason()`).
- **`kernel/patches/0011-bluetooth-report-host-initiated-disconnect-as-local.patch`** (since removed, see below) (kernel `#19`, Image SHA256 `9bfc1b6176012844cdd53d205ba73937287a7d5b5740b6015f5e13f389b46dfb`; `#18` kept as `out/halium14/Image-18`). In `hci_disconn_complete_evt()`, a connection in `BT_DISCONN` (this host sent HCI Disconnect) is reported as `MGMT_DEV_DISCONN_LOCAL_HOST`.
  - The kernel's own idle disconnect (after the last L2CAP channel closes) also counts as local. Still to check: which reason earbuds going into the case produce. If that comes out as local, the service would forget them.
- `logcat` gives nothing from the host, even as root: logd is only reachable inside the container. `tools/phone-debug/stone-bt-step.sh` now runs `lxc-attach -n android -- logcat` and copies tombstones and the bluebinder journal into `/home/phablet/bt-hal-log/`.
- **The HAL death** (step 4 above):
  - Android's init restarted `android.hardware.bluetooth@1.0-service-qti` at about 148 s, 17 s after the power off (131.0 s) and before the unblock.
  - At the unblock (152.8 s) bluebinder still held the dead HAL and failed. Its own reconnect took 10 s ("Connected to HIDL" at 163.06 s); then it exited, systemd started a new one, and `hci0` was re-created at 166 s.
  - The tombstones are old (camera provider, 2026-11-10); none is from the Bluetooth HAL.
  - Not reproduced since, in three tries of the same sequence (earbuds into the case, off, out, 25 s, on) and one 30 s off with the earbuds connected: reconnect in 2–3 s each time, same HAL pid throughout.
  - `logcat` gave 0 lines with rc 0, both through `lxc-attach` and `-d`, so the cause is unknown. `tools/phone-debug/stone-logcat-check.sh` tries each way of reading it.
  - Also seen: while Bluetooth is off, bluebinder still logs "Writing packet from HAL to vhci device failed" now and then (1334 s, 1404 s). The controller still sends something up after the quiesce, which only stops BR/EDR scanning.
  - Open, intermittent.
- Test image `out/halium14/boot-ut-test-k19.img` SHA256 `a6d77dbe6aca93f336dce979d826c64bf13a4e8455c875c86d9e795b1af5ff2c`: kernel `#19` (patches 0010 and 0011, 0011 removed since; see below), plus the service with the power-off fix.
- With `a6d77dbe…`: **the earbuds did not connect after boot** (manual connect worked).
  - The service started at 18 s, together with bluetoothd. Its log is lost with the first 42 s of the journal.
  - At boot the adapter appears late (bluebinder waits for the HAL; about 76 s in an earlier boot). The service only acted on a `Powered` false → true change, or on an adapter that was already powered when it started. An adapter that bluetoothd exports already powered gives neither, so nothing connected.
  - Fixed: when `Adapter1` appears powered, or powers on within 5 s of appearing, the service waits 3 s for the paired devices to be exported, then acts as on a power on (unless something connected by itself).
  - Adapter removal (bluebinder re-creating `hci0` after a HAL death) now counts as a power off, so the devices connected then are reconnected when it comes back.
  - It also logs its start state.
  - Live test: `tools/phone-debug/stone-bt-autoconnect-test.sh` runs it from `/usr/local/lib/stone-test/` through a drop-in (the image restores `/usr/lib/stone/` at boot), and restarts bluebinder to re-create `hci0`.
- Live test of that fix (2026-11-11):
  - Reboot with the earbuds out: the service started at 73.9 s (no adapter yet); the adapter appeared at 76.6 s (unpowered) and powered on at 80.0 s; connect at 81.0 s, **connected at 81.8 s**.
  - bluebinder restart: adapter removed → "powered off; were connected: Moondrop Nekocake" → appeared → reconnect. Both attempts failed with `br-connection-page-timeout`; the earbuds then reconnected by themselves. An abrupt loss (no HCI Disconnect) leaves the remote believing it is connected until its supervision timeout, often about 20 s. The service now makes 3 attempts, 10 s apart.
- **Patch 0011 did not help, and was removed.** With kernel `#19`, a `Device1.Disconnect` still gave `org.bluez.Reason.Remote`.
  - BlueZ's Disconnect closes the profiles first and only sends the HCI Disconnect after a 2 s timer. These earbuds drop the link themselves as soon as the profiles are closed, so the disconnect really is remote at the HCI level; no reason mapping can show a user's Disconnect.
  - 0011 is reverted in the tree and its patch file deleted. The image goes back to kernel `#18` (`out/halium14/Image-18`, copied to `kernel/build-14/arch/arm64/boot/Image`). The objects in `kernel/build-14` are still `#19`'s, so the next incremental build rebuilds `hci_event.o` and is numbered `#20`.
- Instead, the service now watches the calls themselves: a second system bus connection with `org.freedesktop.DBus.Monitoring.BecomeMonitor` for `org.bluez.Device1` `Disconnect` and `DisconnectProfile` (both used by System Settings' Bluetooth panel). This needs root, which the service has.
  - 5 s after such a call, if the device is still disconnected and Bluetooth is on, the device is dropped from the "last used" list.
  - The `Disconnected` signal and its reason are no longer used.
- Live test of the monitor (2026-11-11; `stone-bt-autoconnect-test.sh --no-restart`, kernel `#19` still running):
  - It started without the "cannot watch" warning.
  - `Device1.Disconnect` via `busctl` (as phablet): 5 s later "Moondrop Nekocake was disconnected by the user; not reconnecting it", and the list became empty. `Connect` put the device back.
  - BlueZ power off and on (`Adapter1.Powered` false, then true, via `busctl`): "powered off; were connected: Moondrop Nekocake", "powered on; reconnecting", connected on the first attempt; the device stayed in the list.
- User tests with it (2026-11-11), both passed:
  - "Disconnect" in System Settings, 10 s, then Bluetooth off and on: the earbuds stayed disconnected.
  - Earbuds into the case, Bluetooth off, out, 10 s, on: connected within a few seconds.

**Image** `out/halium14/boot-ut.img` SHA256 `d9184e3c39a48130599ada3d603cf9f2330f90277016db0d54d3bc41f19a60b3` (copy `out/halium14/boot-ut-d9184e3c.img`), kernel `#18` (`2d655756…`, patches 0001–0010). Compared with `7593d35c…` it adds:
- kernel patch 0010 (clean disconnect before an rfkill block);
- `stone-bt-autoconnect.service` and `bt-autoconnect.py`, byte-identical to the tested copy (SHA256 `01718eec…`);
- init cleanup of the auto-connect test files.

Not yet written.

Still open:
- the intermittent Bluetooth HAL death while Bluetooth is off (seen once; the recovery is now automatic but takes about 13 s);
- empty `logcat`;
- earlier-found journal loss before the NTP sync.


## 14. System journal: the start of every boot is lost

The system journal never held the first ~40 s of a boot (everything before the NTP sync). That cost data in item 2 (USB), item 13 (Bluetooth) and earlier.

What is seen (2026-11-11, image `d9184e3c…`, kernel `#18`):
- `journald.conf.d`: `SystemMaxUse=500M` (`50-ubuntu-touch.conf`, lxc-android-config), `ReadKMsg=no`, `ForwardToSyslog=yes`.
- **The journal sits at its cap** (498.8 MB), and **there is no archived system journal at all**: only the active `system.journal` (8 MB). The other 93 files (491 MB) are `user-32011` (phablet) and `user-1001` (radio, i.e. ofono) journals from 2026-11-10 and -11.
  - They are not busy: about 2,500 lines an hour for phablet (lomiri, maliit-server, media-hub-server) and 775 for radio (ofono). The space is many mostly empty 8 MB files, two per boot.
- The active `system.journal` starts **at the NTP sync** (head realtime 23:08:46, "Initial clock synchronization" at 42.8 s) and held 271 entries.
- **Why system files are lost.** journald's vacuuming orders archived files by sequence number when they belong to the same series, and otherwise by their first timestamp. Each boot starts a new series, and its system journal starts with 1970 timestamps, so files from earlier boots that start in 1970 always come first.
  - At the NTP jump the current boot's file is closed too. It is then the oldest by timestamp, and goes at the next vacuum, while user files from earlier boots (which start after the clock was right) stay.
- **Why 1970:**
  - The Qualcomm RTC cannot be set; `/sys/class/rtc/rtc0/since_epoch` is 1210362 (14 days).
  - UBports' `timekeeper.service` (`/usr/sbin/timekeeper`) stores the offset to real time in `/data/time/timekeep` (= `/var/lib/android-data/time/timekeep`) at shutdown, and restores it at about 11.9 s. The stored offset is right: 1210362 + 1793246372 = now.
  - But at about 14 s the Android container starts the vendor's **`time_daemon`** (`/vendor/bin/time_daemon`, `CAP_SYS_TIME`, `settimeofday`). It sets the clock from the RTC plus its own offsets (`ats_*` in `/data/vendor/time`), which Android's framework updates and Ubuntu Touch never does. adbd's own timestamp at 16.6 s was "01-14 17:40", neither the RTC nor today.
  - systemd-timesyncd's restore from its timestamp file only happens at its start (12 s), and nothing corrects the clock again until NTP.

Fix:
- **`boot/ut-init/init`**: before `switch_root`, set the clock to RTC + `timekeep` offset (via the root filesystem's Python, `time.clock_settime`), only when the result is after 2020-01-01. The init logs it to the kernel log ("clock set to …").
- **`usr/lib/stone/clock-guard.py`**, `stone-clock-guard.service` (`sysinit.target`, before `lxc-android-config`):
  - It waits on a `timerfd` with `TFD_TIMER_CANCEL_ON_SET`, which wakes on every clock change; no polling (ctypes, since Python 3.12 has no `os.timerfd_*`).
  - When the clock is before 2020, it sets RTC + offset again and runs `journalctl --rotate`, so any entries stamped in between stay in a file of their own.
  - Nothing legitimate sets a phone's clock before 2020.
- Live install: `tools/phone-debug/stone-clock-guard-install.sh`. A live install has no init part: the first seconds before the guard starts are still stamped 1970.

Live test of the guard (2026-11-11, image `d9184e3c…`, so without the init part):
- **time_daemon confirmed.** At 14.96 s the guard logged "clock changed: clock was Wed Jan 14 19:18:57 1970; set back to RTC + offset, Wed Nov 11 23:18:29 2026", and rotated the journal.
- The boot's journal now starts at **12.1 s** instead of 42 s.
  - Archived file 12.1–14.96 s (head 23:18:26, correct, kept); active `system.journal` from 23:18:29.
  - Still lost: 0–12.1 s, including the guard's own correction at its start (3.3 s).
  - Until the flush to `/var`, journald writes to `/run`. The flush copies those entries, starting with 1970 ones, into the persistent file, so that file starts in 1970. timekeeper's restore at 12.1 s closed it, and it went at the next vacuum.
  - Hence the init part: nothing may ever be stamped 1970.

Test image `out/halium14/boot-ut-test-clock.img` SHA256 `663a4d80ae984d3c4e772dd7bd8564d926c9dbbf14e877167dc1d69abd951386`: `d9184e3c…` plus the init clock setting and the guard (byte-identical to the live-installed copy), kernel `#18`.

Test of `663a4d80…` (2026-11-12):
- **The journal starts at 3.17 s** ("Journal started", the first entry journald can have; `ReadKMsg=no`, so no kernel lines), stamped 2026-11-12 00:20:29, with **no 1970 entries** in the boot.
  - timekeeper (about 12 s) and the guard (3.34 s) come later, so the init set the clock.
  - Its own "clock set" line had already left the kernel log buffer.
- The guard caught time_daemon again at 15.0 s ("clock was Wed Jan 14 20:21:09 1970; set back … Thu Nov 12 00:20:41 2026").
- The system journal is now several files, all with correct head times: the previous boot's files (23:18:26, 23:18:29) and this boot's (00:20:29, 00:20:38 and the active 00:20:41). timekeeper's restore and the guard's rotation each close one, and none is deleted early.
- **The previous boot survived the reboot**: boot −1 (the guard-only boot) still has 3153 entries, from 12.1 s to its shutdown an hour later; boot −2 is listed too. Until now a previous boot's system journal never survived.
- The cap (`SystemMaxUse=500M`, 501 MB in use) still applies. Vacuuming now drops the oldest files across all users instead of the system's newest.
- After one more reboot: boot −1 (the first boot of `663a4d80…`) has **4027 entries, from "Journal started" at 3.17 s to "Journal stopped" at its shutdown (203 s), no 1970 entries**. Boot 0 starts at 3.11 s, and the guard caught time_daemon again.

Item 14 is done. `out/halium14/boot-ut-test-clock.img` (`663a4d80…`) is the current image, written and confirmed. It is built from the current sources and includes the Bluetooth work of item 13 (`d9184e3c…`, whose own file is kept as `out/halium14/boot-ut-d9184e3c.img`).

## 15. Android log (logcat) reads back empty

Since item 13, `logcat` printed nothing: as phablet, as root from the host, and as root through `lxc-attach`, which still worked for the GNSS debugging on 2026-11-11.

What is seen (2026-11-12, image `663a4d80…`):
- logd runs (`init.svc.logd=running`, `logd.ready=true`, uid 1036). `/dev/socket/logd`, `logdr` (both `srw-rw-rw-`) and `logdw` (`s-w--w--w-`) exist on the host, the same sockets as in the container. Properties: `ro.logd.kernel=true`, `logd.logpersistd.enable=true`, `ro.debuggable=1`, `userdebug`.
- As phablet (which has group `android_log`, AID 1007): `logcat -d -t 3` gives rc 0 and nothing. A line written with `/system/bin/log -t stonetest` is not read back. `logcat -g`: "failed to get the readable 'main,system,crash,kernel' log sizes".
- **The container has its own PID namespace**: logd is pid 1593 on the host and 452 inside (`NSpid: 1593 452`). logd checks a client's credentials by `SO_PEERCRED`, and its supplementary groups through `/proc/<pid>/status`. A host process's pid cannot be mapped into the container's namespace, so logd sees pid 0 and cannot find phablet's `log` group. That explains `-g` failing for phablet.
- It does not explain root reading nothing, even inside the container. Next: `tools/phone-debug/stone-logcat-check.sh` (root) collects:
  - logd's statistics (`logcat -S`);
  - a test line written and read back inside the container, and one from the host;
  - logd's open sockets;
  - the logpersist files in `/data/misc/logd`;
  - the log properties.
  It writes everything to `/home/phablet/logcat-check.txt`.

Result of the check (root):
- Inside the container as root: `logcat -d` gives nothing; `logcat -S` "Failed to read data"; `logcat -g` fails too. A line written with `log` inside the container is not read back. `/data/misc/logd` is empty.
- logd's fds 26–28 are the three sockets init created at boot (the socket files' inodes are 28555/28557/28559). fd 29 is `/proc/kmsg` (`ro.logd.kernel=true`).

**logd is wedged** (probes as phablet, 2026-11-12):
- Thread context switches before and after a write, a read and `logcat -g`: `logd.writer` 5612 → 5612; `logd.control` 4 → 4 (it has handled nearly nothing since boot); `logd.klogd` 6478 → 6478, although the kernel logs constantly; only `logd.reader` moved. All threads are in `S`.
- Raw sockets (Python): `connect()` to `/dev/socket/logd` and `logdr` fails with `EAGAIN`. For Unix sockets that means a full listen backlog: nobody accepts. A datagram to `logdw` times out: its receive queue is full and nobody reads.
- So logd's threads no longer service their sockets, which looks like a deadlock in logd. A guess: the clock jumps of item 14 (logd starts at 6.4 s; then time_daemon goes back 56 years and the guard forward again; before item 14 there were more jumps).
- Next: `tools/phone-debug/stone-logd-debug.sh` (root) saves the thread states, `/proc/<tid>/stack` and `debuggerd -b` for logd, then restarts logd and checks reading and writing. Output in `/home/phablet/logd-debug.txt`.

Result of `stone-logd-debug.sh` (2026-11-12):
- **A deadlock.** `logd.writer`, `logd.control` and `logd.klogd` all wait in `futex_wait` on the same address, `0x558069e600` (`FUTEX_WAIT_BITSET_PRIVATE`, value 2 = a locked, contended mutex, no timeout). It is in logd's own data segment, most likely its global `logd_lock`.
  - `logd.reader` waits with a timeout on another futex (a condition variable), and the main thread is in `sigsuspend` (normal).
  - No thread holds the lock in a way that ends. `debuggerd -b` printed nothing, so there are no user-space stacks.
- `ss`: logd's control socket had 5 connections stuck in `SYN-SENT` (the full backlog).
- **`setprop ctl.restart logd` fixes it**: `logcat -d` returns lines, a test line reads back, and `logcat -g` shows the 256 KiB buffers. 13 minutes later the new logd (pid 11223) still answers `getLogSize` (262144), takes writes, and all its threads are moving.
- The boot instance had wedged early: `logd.control` had only 4 context switches since boot. Suspected trigger: the clock jumps at boot (logd starts at 6.4 s; time_daemon sets 1970 at about 14 s; the guard sets 2026 right after).
- Test: `tools/phone-debug/stone-logd-clock-test.sh` (root) probes logd, sets the clock back to the raw RTC (January 1970) as time_daemon does, lets the guard correct it, and probes again; it restarts logd if it wedged.
- Result: **the clock is not the trigger.** logd was already wedged *before* the jump. It was the instance restarted at 00:47, which still answered at about 00:49. It stayed wedged after the jump, and a restart fixed it again.
- New suspect: **a reader on the host side.**
  - Between 00:49 and the test, the only unusual access was a `/system/bin/logcat -d` run from the host as phablet, in the same health check.
  - Earlier in that boot, the first command of `stone-logcat-check.sh` was a host-side `logcat -d` as root.
  - A host process is pid 0 in logd's PID namespace, and the deadlock fits logd's reader setup: `logd.reader` is in a timed wait, while writer, control and klogd wait on the same lock.
  - Host-side writes, which Halium processes do all the time through libhybris' liblog, are unlikely: logd would wedge right after every restart.
- Test: `tools/phone-debug/stone-logd-trigger-test.sh` (root). Each step starts from a freshly restarted logd, does one kind of host access (write, `getLogSize`, `logcat -d`; as root and as phablet), and checks logd from inside the container with `logcat -g`.

Result (2026-11-12), one fresh logd per step:

| Host access | logd afterwards |
|---|---|
| nothing (2 s idle) | ok |
| write (`log`), root / phablet | ok / ok |
| `getLogSize` on `/dev/socket/logd`, root / phablet | ok / ok |
| `logcat -d`, root | ok |
| **`logcat -d`, phablet** | **wedged** |
| `logcat -d` inside the container, root | ok |

- **Only an unprivileged reader wedges logd.** Every empty log in items 2, 13 and 15 followed a `/system/bin/logcat` run as phablet over adb earlier in the same boot; logd was never stuck from boot by itself.
- With primary group `android_log` (1007, via `sg`), phablet's `logcat -d` still hung logd. So it is not the group check (the PID 0 problem only hides phablet's supplementary groups). **It is the uid.**
  - Android 13+ logd exempts readers below `AID_APP_START` (10000) from the user-consent check for log access. Root and system services are exempt; phablet (32011) counts as an app.
  - For an app, logd asks the framework's `LogcatManagerService` for consent. Halium runs no framework, so the request never returns, and logd deadlocks: `logd.reader` keeps waiting with a timeout, while the writer, control and klogd threads wait on its main lock.
  - The logd binary is not readable as phablet, so this is read from the behaviour rather than from its code.
- Fix:
  - **`usr/bin/logcat`**: as root, it execs `/system/bin/logcat`. Otherwise it refuses with an explanation ("reading Android's log needs root on Ubuntu Touch; use: sudo logcat …"). Nothing on the host had a `logcat` in `PATH` before.
  - **`usr/lib/stone/logd-watchdog.py`**, `stone-logd-watchdog.service` (after `lxc-android-config`): every 30 s it sends a root `getLogSize` to `/dev/socket/logd`, which is safe (see the table). After two failures in a row it runs `lxc-attach -n android -- setprop ctl.restart logd` and logs the result. This covers `/system/bin/logcat` run directly, or anything else that wedges logd.
  - A restart empties logd's in-memory buffers. The lines lost are the ones logd never took while wedged anyway.
  - A stub `LogcatManagerService` that declines or approves at once (via gbinder, like `stone-netd-stub`) would remove the deadlock itself. It is not needed for now.
- Live install: `tools/phone-debug/stone-logd-fix-install.sh`.
- Live test (2026-11-12):
  - logd was wedged by the `sg` test. The watchdog started at 01:01:52, and at 01:03:01 logged "logd did not answer twice; restarted it: logd answers again". The new logd started at 01:02:57.
  - Half a minute later it answered `getLogSize` (262144), and its writer and klogd threads were moving.
  - `logcat -d -t 3` as phablet: the wrapper's message, exit code 1, and logd stays healthy.
  - `sudo logcat -d -t 5` printed the last lines (main and kernel buffers); logd stayed the same process and kept answering.

**Image** `out/halium14/boot-ut.img` SHA256 `92c0d49f9a8ecbe73456d5c9b35e6327f59bb4e2263e75f2a2dcc690b4a12a48` (copy `out/halium14/boot-ut-92c0d49f.img`), kernel `#18`. It is `663a4d80…` (kept as `out/halium14/boot-ut-663a4d80.img`) plus `usr/bin/logcat` and the logd watchdog, all byte-identical to the tested copies. Never written: `16bfa7b0…` (item 3) includes it and was written on 2026-11-12.

## 16. Top panel: an indicator sits on the front camera

The front camera is a punch-hole in the middle of the top edge. Lomiri's top panel was 63 px high (3 grid units of 21 px), and one indicator icon always sat on the camera.

What is seen (2026-11-12):
- Lomiri (24.04-2.x) supports display cutouts through deviceinfo (UBports' "Display cutouts" porting page). It reads these keys from `/etc/deviceinfo/devices/stone.yaml`, in physical pixels:
  - `CollapsedPanelHeight`: the panel height, used in portrait only;
  - `DisplayCutoutsCollapsed` and `DisplayCutoutsExpanded`: rectangles (`x y width height`) that indicators skip, with the panel collapsed or pulled down. The expanded panel is 147 px (7 gu);
  - `DisplayCutoutsCollapsedLight`: the same for the light theme (optional; falls back to the collapsed list).
- When `DisplayCutoutsCollapsed` is set, `lomiri` loads `Panel/WithCutouts` instead of `Panel/WithoutCutouts` at start. Our `stone.yaml` set none of these, so the panel ignored the camera.
- The camera's position, from the vendor overlay `FrameworksResOverlayStone.apk`:
  - `config_mainBuiltInDisplayCutout`: `M -25,52 a 25,25 0 1,0 50,0 …`, a 50 px circle centred horizontally at y 52, so x 515–565 and y 27–77 on the 1080×2400 panel;
  - `rounded_corner_radius` 102 px;
  - Android's own `status_bar_height_portrait` is 104 px.
- The camera reaches 14 px below the 63 px panel.

Fix, in `etc/deviceinfo/devices/stone.yaml`:
- `CollapsedPanelHeight: 95`. 104 px (Android's value, which centres the icons on the camera) looked too tall; 95 px covers the camera with a margin.
- `DisplayCutoutsCollapsed`: `0 0 34 95`, `488 0 104 95`, `1046 0 34 95`. These are the camera with 27 px of room on each side, and the two rounded corners. The corner width follows the porting page's estimate, w ≈ r − √(r² − (r − h/4)²).
- `DisplayCutoutsExpanded`: the same rectangles at 147 px.
- Landscape is unchanged: Lomiri uses neither the height nor the cutouts outside portrait.

Live test (2026-11-12): the yaml was copied to `/etc/deviceinfo/devices/stone.yaml` and `lomiri-full-greeter` restarted (`device-info get DisplayCutoutsCollapsed` printed the rectangles).
- At 104 px: no indicator on or next to the camera, nothing cut by the corners, and the pulled-down panel also keeps clear. The bar looked too tall.
- At 95 px: the right height.

**Image** `out/halium14/boot-ut.img` SHA256 `2edde0c6b6ca88b9a07577fae6ce2034dd39aba419ebd9d94f444137055ad8ba` (copy `out/halium14/boot-ut-2edde0c6.img`), kernel `#18`. It is `92c0d49f…` (item 15) plus the new `stone.yaml`, byte-identical to the tested copy. The kernel and all other ramdisk files are the same; the recovery ramdisk has the same files, only repacked. Never written: `16bfa7b0…` (item 3) includes it and was written on 2026-11-12.

Follow-up (2026-11-16): **a gap right of the camera, sometimes.** With the phone plugged in, the space right of the camera was often empty and the icons crowded to its left. Unlocking sometimes fixed it; unplugging and plugging in brought it back.
- Lomiri's `PanelItemRow.qml` (`recalculateItems()`) places the indicators one by one from the clock leftwards. An item that would overlap a cutout is moved past it, and the space it did not fit into stays empty. A width change re-runs the layout (`widthChanged` is connected); hidden indicators have width 0.
- Measured on two screenshots:
  - Unplugged, the network indicator (signal and Wi-Fi, one item) started about 15 px right of the camera area.
  - Charging, the battery item is 16 px wider (the bolt). That pushed the network item 1 px into the camera area, and it jumped left, leaving about 128 px empty.
  - A two-digit hour (10:00–12:59) is about 22 px wider and would do the same.
- **Fix:** tighter collapsed cutouts in `stone.yaml`:
  - camera `509 0 62 95` (6 px either side of the 50 px hole; the items' own padding still keeps about 16 px visible);
  - right corner `1056 0 24 95` (only the clock sits there; at the height of its text the curve is about 25 px deep, and UBports' guide allows the clock a slight overlap);
  - left corner and the expanded cutouts unchanged.

  Room right of the camera: 46 px instead of 15.
- Live test (`/etc/deviceinfo/devices/stone.yaml`, Lomiri restarted): charging, the network item starts 31 px right of the camera area, and the clock text ends 14 px before the corner area. The layout stayed put while plugging and unplugging (user).
- The flashlight keys had been inserted in the middle of the cutout comment in `stone.yaml`; the file is tidied.
- Image `out/halium14/boot-ut.img` SHA256 `16e2850bf2d8e3fddba7da3b29ee4d06daec2606fcb61206bdcfc9b3af915f7c` (copy `boot-ut-16e2850b.img`), kernel `#20`. It is `99d80009…` (`docs/roadmap-hardware-2.md` item 13) plus this `stone.yaml`, byte-identical to the tested one; kernel and recovery identical. Not yet written.

## 17. Unofficial distribution

Goal: people can install, update and get the sources of the port without anyone at UBports approving anything.

Which steps need UBports (decided 2026-11-12, with the user):
- **Not needed:** item 6 (staying with this layout), item 7 steps 1 and 2 (apt-safe updates), a public repository, releases, the install guide, and an installer config run with `ubports-installer --file`.
- **Needed:** a place in UBports' community-ports group (item 6), an OTA channel on UBports' system-image server (item 7 step 3), a listing in `installer-configs` (item 8), and a page on devices.ubuntu-touch.io (item 9). These become optional later steps.
- **The merges from item 5:** nothing here depends on them. Every upstreamed fix has a working downstream workaround; merges only reduce maintenance. No UBports policy on AI-assisted contributions was found (docs, contribution files, web search, 2026-11-12). Other projects range from outright bans (Redox, COSMIC) to disclosure rules (Drupal).

Planned steps:
1. Item 7 step 1 (patches from whatever is installed, and a check after upgrades), then step 2 (one tested `apt full-upgrade`).
2. Make the repository public. Item 3 removed the personal data and rewrote the history. The old remote history still has to be replaced (force-push, or a fresh public repository).
3. GitHub releases, each with:
   - `boot-ut.img`, the userdata image (compressed) and SHA256SUMS;
   - the kernel fork tag of that image (item 4);
   - `LICENSE`, `licenses/`, `NOTICE` and `SOURCES.md` next to the images.
4. Updates for users: flash the new boot image (the overlay is reapplied on boot), plus apt once item 7 step 1 is done. Note in each release whether the userdata image changed (normally not).
5. Optional: `stone.yml` for `ubports-installer --file`, from `docs/install.md`.
6. Announce it: a thread in the UBports forum's ports section, linking the install guide, the known issues and where to report problems.
7. Later, optional: items 8 and 9. The device page accepts a port with a "manual install" link. The installer's standard flow uses system-image, which this port does not, so a `installer-configs` entry needs custom steps or item 6's move.

## 18. Install on either slot

Goal: the port boots whichever slot crDroid was installed to.

What was seen (first tester report, item 10):
- The tester's crDroid sideload landed on slot `_a`, and the phone hung on the boot logo.
- `stone-dynparts.py` had mapped `/dev/mapper/vendor_a`, following `androidboot.slot_suffix`. But `stone-vendor-fixups.py` had `/dev/mapper/vendor_b` written in. It logged `/dev/mapper/vendor_b missing` and patched nothing.
- Without the `vndservicemanager` patch, vndservicemanager aborts with SELinux off. lightdm with the composer (HWC2) and bluebinder then restarted in a loop.
- The tester changed the path to `vendor_a` in the ramdisk, and it booted.

Why: this unit has always run slot `_b`, so the hardcoded path never failed here. A sideload goes to the inactive slot, so either slot is normal. Everything else already follows the slot:
- `stone-dynparts.py`;
- Halium's `lxc-android-config` (`common.sh` reads `/proc/bootconfig`, then `androidboot.slot_suffix` on the command line);
- the install guide, which flashes `boot` to the current slot.

### Fix (2026-11-24)

- `stone-vendor-fixups.py` takes the slot from `androidboot.slot_suffix`, like `stone-dynparts.py` (or from its first argument), and opens `/dev/mapper/vendor<suffix>`.
- Without a suffix of `_a` or `_b` it changes nothing and says so. The SHA256 pins are unchanged.
- The comment in `init` no longer says `_b`.

Test on this unit (slot `_b`), `tools/phone-debug/stone-vendor-fixups-slot-test.sh`. It runs the new script against the real `vendor_b` and writes to a temporary directory, not to the overlay in use.
1. With no argument it read `_b` from the command line. Its three files (`bin/vndservicemanager`, `build.prop`, `etc/camera/camxoverridesettings.txt`) are byte-identical to the overlay in use.
2. Forced to `_a`, it opened `/dev/mapper/vendor_a`, which is not mapped on this unit, so it stopped with "missing".
3. With an unusable suffix it left the vendor alone.

Not tested here: a real boot from slot `_a`, because this unit's slot `_a` holds another Android. The tester's hand-patched ramdisk did the same thing and booted. Their next boot image will confirm it.

- Image `out/halium14/boot-ut.img` SHA256 `f67b7e3f1bae71862f4e4bfc03a85d1d9c10a039ab4b30739d505fdaa5c30867` (copy `boot-ut-f67b7e3f.img`), kernel `#20`.
- It is `16e2850b…` (item 16) plus the new `stone-vendor-fixups.py` and the `init` comment. The script in the image is byte-identical to the tested one.
- Kernel identical. The recovery's 466 files are identical; its archive differs only in cpio inode numbers and timestamps.
- Not written: superseded by `7b06d627…`, which adds the Bluetooth music volume fix (`docs/roadmap-hardware-2.md` item 13).

## 19. NTSync for Wine

Goal: `/dev/ntsync` on this kernel, so Wine (UTDeck's runtimes) keeps its Windows waits out of wineserver.
- 5.4 has no `futex_waitv`, so Proton's fsync cannot work here; NTSync is the only fast synchronization.
- A wineserver round trip costs 17-25 µs on stone (UTDeck stage 3.3), against about 5 µs on the OnePlus Ace 5.
- There, NTSync took NFSMW from 38 to 60 fps on a cool phone (UTDeck stage 6.4).
- Wine opens `/dev/ntsync` by itself when it exists, so nothing else is needed for UTDeck.

What was found (2026-11-29):
- No 5.4 backport exists. The nearest is FlopKernel's for Android 5.10.
- Upstream v6.18's driver needs two things this kernel lacks:
  - **lockdep macros:** `lockdep_assert()` and `LOCK_STATE_NOT_HELD`, from 5.11 and 5.13.
  - **a timer export:** `schedule_hrtimeout_range_clock()` exists in 5.4, but is not exported to modules. Every NTSync timeout uses it, with either clock.
- Everything else it calls is exported here, including `compat_ptr_ioctl`. It uses no `cleanup.h` or scoped locks.
- A NULL `.llseek` (upstream dropped `no_llseek`) falls back to `no_llseek` in 5.4's `vfs_llseek()`.
- UTDeck's note had the kernel as `5.4.302-qgki` in `kernel/build`. The running kernel is `5.4.283~positron/42e99ef7` #20, from `kernel/build-14`; that note's remark about the missing timer export is right for it.
- The kernel is built with Clang CFI and LTO. A module must therefore be built through the kernel's own build, with its toolchain and flags.

### Fix: an external module

- `kernel/ntsync/` holds upstream v6.18's `ntsync.c` and `include/uapi/linux/ntsync.h`, unchanged (SHA256 in `SOURCES.md`), and `0001-ntsync-build-on-linux-5.4.patch`:
  - the two lockdep macros, empty with lockdep off (as upstream makes them; this kernel has lockdep off), upstream's check with it on;
  - 5.4's own `schedule_hrtimeout_range_clock()` as a static function in the module. On this kernel (`CONFIG_DEBUG_OBJECTS_TIMERS` off) it uses only exported calls (`hrtimer_init_sleeper`, `hrtimer_sleeper_start_expires`, `hrtimer_cancel`) and inline helpers. `__sched` comes from `<linux/sched/debug.h>`.
- `sh build.sh kernel` builds it after the kernel with `M=kernel/build-14/ntsync`, so it gets the kernel's clang, CFI and LTO flags and its symbol versions. **The kernel `Image` does not change** (SHA256 `97d7776b…` before and after).
- The result has vermagic `5.4.283~positron/42e99ef7 SMP preempt mod_unload modversions aarch64`, and its 36 versioned symbols all match `kernel/build-14/Module.symvers`.
- One compiler warning, from 5.4's `typecheck()` in `u64_to_user_ptr()` (a const dummy left uninitialized, only its type compared), is harmless.
- The boot image ships it as `/usr/lib/modules/stone/ntsync.ko`; `build-boot-image.sh` stops if it is missing.
- `stone-ntsync.service` (`multi-user.target`) loads it with `insmod`, like `stone-vhci`. It skips itself if `/dev/ntsync` already exists.
- Games that misbehave can opt out in UTDeck (`UTDECK_NTSYNC=0`).

### Live test (2026-11-29, on the running kernel #20, module loaded by hand)

- `insmod`: `/dev/ntsync` is `crw-rw-rw-` (misc, 10:97, the driver's own mode). The kernel log has only "loading out-of-tree module taints kernel".
- The taint value became 4612. Of that, O (out of tree) is the module's. S (CPU out of spec) and W were set before it: W comes from two `pm_qos_remove_request` warnings raised by PulseAudio's ALSA threads at 19.6 s and 24.9 s. That is a separate, older issue.
- `tools/phone-debug/stone-ntsync-test.py` (as phablet, through the ioctls) passed 14 of 14 checks:
  - **semaphores:** a wait takes a count; a release returns the old count;
  - **timeouts:** 100 ms on the monotonic clock and on the realtime clock both returned `ETIMEDOUT` after 101 ms; an already-past timeout returned at once;
  - **wakes:** an auto-reset event set by another process wakes the wait, with a timeout and with an infinite one;
  - **signals:** a signal interrupts an infinite wait;
  - **wait-all:** a semaphore and a mutex are taken together, and not while the semaphore is 0;
  - **mutexes:** the owner unlocks; when an owner is killed, the next waiter gets `EOWNERDEAD` and the mutex;
  - **ping-pong:** 2000 rounds between two processes, 146-162 µs a round. That is mostly Python's own cost, not a measure of NTSync.
- `rmmod`, then `insmod` again: the device went away and came back, and the test passed 14 of 14 again.
- No warning, CFI report or hung task in the kernel log since the first load.

Image `out/halium14/boot-ut.img` SHA256 `9434056d1415fc2548b544a4fda4911d6c167441a8b4f2aae6dcad2e1c2c3c87` (copy `boot-ut-9434056d.img`), kernel `#20`.
- It is `7b06d627…` (`docs/roadmap-hardware-2.md` item 13, the Bluetooth music volume) plus `ntsync.ko`, `stone-ntsync.service` and its `multi-user.target.wants` link.
- `ntsync.ko` is byte-identical to the tested module (SHA256 `b8da8586…`).
- Kernel identical (`Image` `97d7776b…`); the recovery's files are identical.
- Not yet written. Superseded by `a9f372d3…` (item 20), which adds the qtmir fix.

Next:
- Flash the image and check that the module is loaded at boot: `systemctl status stone-ntsync`, `ls -l /dev/ntsync`.
- Measure with UTDeck: `syncbench` (round trip and ping-pong), then a CPU-bound game against wineserver, as in UTDeck stage 6.4.

## 20. Lomiri with Wine's windows (qtmir)

Reported from UTDeck's stage 6 (its item S1, 2026-11-30), on stone and on the OnePlus Ace 5:
- After about 20 minutes of a Wine game, the screen flashes to Lomiri's wallpaper whenever something moves.
- The flashing then spreads to every window, the shell's icons draw corrupted, screenshots fail, and Lomiri dies.
- The kernel log has GPU page faults on textures Lomiri "already freed", then a GPU hang. Lomiri's own log has `QOpenGLFramebufferObject: Framebuffer incomplete, missing attachment`.
- Lomiri's heap grows by about 1.7 MB a minute while a Wine game runs, full of small objects of the Adreno GL driver.
- Lomiri also died outright, without the flashing: SIGSEGV, or an abort after glibc's "The futex facility returned an unexpected error code". This boot had a SIGSEGV at 18:16 and an abort at 18:27 with the packaged qtmir.

Versions: `qml-module-qtmir0.1` 0.7.2+0~20260902145802.6+ubports24.04.2~1.gbp418ba7 (qtmir commit `418ba723`), Mir 1.8.3, `mir1-platform-graphics-android2-16` at `72f96d2`.

### What was found

Two bugs in qtmir's `MirGlBufferTexture` (`src/modules/QtMir/Application/mirbuffersgtexture.cpp`), the wrapper Lomiri draws a client's buffer through. Both come from one fact: the texture of a `gl::Texture` buffer belongs to Mir, not to qtmir.

**1. qtmir deleted textures Mir still uses.**
- `MirGlBufferTexture` gets its texture id by binding the buffer and reading `GL_TEXTURE_BINDING_2D` back, so the id is the Mir buffer's own texture. `~MirGlBuffer` deleted it nevertheless.
- The android platform's `mga::Buffer` makes one texture per buffer on its first bind and binds the same name ever after; the buffer lives on in the client's queue.
- Its next bind is then of a deleted name: an empty texture (the window draws nothing, the wallpaper shows), or, once `glGenTextures()` has handed the name out again, one of the shell's own (an icon, a framebuffer's attachment). The next such destruction deletes that one in turn.
- This matches the flashing, "Framebuffer incomplete", the corrupted icons and the GPU faults on freed textures.
- Wrappers are destroyed when a subsurface appears or goes away and when a window closes. Wine's windows are a toplevel with an shm buffer plus a subsurface with android buffers, and Wine makes and drops several as a game starts.
- Also found while reading the code: an android buffer is a `gl::TextureSource` too, so the shm wrapper would accept one and retarget its texture to the buffer's EGLImage on every frame drawn. The live tests never hit this (0 type switches).

**2. qtmir rebound a texture Mir had just deleted.**
- Found with an `LD_PRELOAD` tracker in Lomiri (`tools/phone-debug/gltrack/`). It wraps `glGenTextures`, `glDeleteTextures`, `glBindTexture`, `eglMakeCurrent` and the EGLImage calls, and logs counts and anomalies only.
- Wayland clients' buffers reach Lomiri as `WaylandTexBuffer`s (`graphic_buffer_allocator.cpp`): one per commit, each with a texture made from the buffer's EGLImage. When the buffer is released, its texture is deleted on Mir's Wayland thread, in a context sharing Lomiri's texture names. With wiliwili that is about 80 textures made and deleted a second.
- `updateTextureId()` saved the current binding, bound the new buffer to read its id, and bound the saved name again. That name is usually the previous frame's texture, which the Wayland thread had deleted 0.2-5 ms earlier.
- GL still reports a name as bound after another context deletes it, and binding it again creates a new, empty texture under a name the other thread treats as free.
- Measured: about 33 such binds a second, all from that one line (`mirbuffersgtexture.cpp:118`). That is the driver objects piling up in Lomiri's heap, none of which is ever deleted.
- It also leaves the driver's texture table inconsistent between the two threads. With fix 1 alone, Lomiri crashed after 10.5 minutes and again after 1 minute, both times with SIGSEGV inside the Adreno driver's `glBindTexture`, called by `QSGPlainTexture::bind()` for one of Lomiri's own textures: the driver jumped through a NULL table. That is the same signature as the packaged qtmir's deaths.
- Read from the cores on the phone with `tools/phone-debug/core-backtrace.py`, which prints code addresses as library offsets, never memory contents.

Neither bug is stone's: the Ace 5 (Adreno 750) shows the same.

### Fix: qtmir's Application plugin, rebuilt

- `tools/qtmir/` builds `libqtmirapplicationplugin.so` (from `qml-module-qtmir0.1`) from qtmir at `418ba723` plus two patches, cross-built in Docker against UBports 24.04-2.x with Debian's flags (GCC 13.3, LTO).
  - Unpatched, it matches the packaged plugin: same exported and imported symbols, same libraries needed.
  - The patched one adds `libmir1platform.so.18` to the libraries needed. Lomiri has that library loaded already.
- `qtmir-0001-application-dont-delete-textures-that-belong-to-mir-buffers.patch`:
  - `MirGlBufferTexture` no longer deletes its texture.
  - `MirGlBufferTexturesource`'s texture is its own; it frees it through Qt's `QOpenGLSharedResourceGuard`, in its share group: at once when a context of the group is current, else at the next `makeCurrent`. Its destructor also runs on the GUI thread (`~MirSurface`), where the texture used to leak with "MirGlBuffer::~MirGlBuffer: no context".
  - `MirBufferSGTexture` picks the wrapper by the buffer's type and keeps one per type; the first ten switches are logged.
  - The wrapper pointers are guarded by a mutex, because the frame dropper calls `setBuffer()` on the GUI thread while the render thread draws.
- `qtmir-0002-application-dont-rebind-the-previous-texture.patch`:
  - `updateTextureId()` leaves the buffer's texture bound.
  - Qt binds a texture before each draw that needs one. It skips that only when the previous material's `textureId()` equals the new one's (`QSGOpaqueTextureMaterialShader::updateState()`), and then it is this texture that is bound.
- The plugin is shipped in the overlay as `/usr/lib/stone/qtmir/libqtmirapplicationplugin.so` (SHA256 `9f37c44d…`).
  - `display-setup.sh` (step 5, before lightdm) bind-mounts it over the packaged plugin, but only when the packaged plugin is the exact build `0bca91be…` and the copy is `9f37c44d…`.
  - Like the other bind mounts, `99stone-update-fixups` removes it before dpkg runs and mounts it again afterwards, only if the packaged plugin is still that build. After a qtmir update, Lomiri runs the packaged plugin, and this fix has to be rebuilt.

### Live tests (2026-11-30, wiliwili through UTDeck, plugin bind-mounted by hand)

`tools/phone-debug/stone-qtmir-texture-test.sh` installs the plugin (root) and reports, as `status`:
- Lomiri's warnings;
- the GPU faults in the kernel log;
- the count of the Adreno driver objects UTDeck found by their two vtable pointers (counts only).

| Plugin | Driver objects | Dead-name binds | Result |
|---|---|---|---|
| packaged (UTDeck, earlier) | +1,035 a minute in one arena | not measured | flashing from minute 20, then death |
| fix 1 | +2,556 the first minute, then about 42 a second | about 33 a second | SIGSEGV after 10.5 min, and after 1 min |
| fixes 1 and 2 | flat: 95-97 for 26 minutes | 0 for 26 minutes | no flashing (watched on screen), no crash |

With fix 1, the game's start no longer logged "no context", and no framebuffer or GPU fault appeared before the crashes.

The run with both fixes (20:49-21:15, one Lomiri, the tracker loaded throughout):
- no "no context", "Framebuffer incomplete" or buffer type switch in Lomiri's log;
- no GPU page fault, premature free or GPU hang in the kernel log;
- Lomiri's memory 315 MB at the start and 318 MB after 26 minutes (before: about 1.7 MB a minute);
- Mir made and deleted a texture per Wine frame as before (5,444 in the first minute), and the render thread never bound a deleted one.

Not changed, for upstream:
- `mga::Buffer` (android platform) never deletes its texture, so each android buffer that is destroyed leaks one texture name. Lomiri cannot do it for the platform: a buffer handed to the compositor is a shared pointer whose release returns it to the client, so qtmir cannot tell when the buffer itself dies.
- The tracker ran from an LD_PRELOAD drop-in (`~/.config/systemd/user/lomiri-full-greeter.service.d/stone-gltrack.conf`), for diagnostics only; it was deleted after the run.

Image `out/halium14/boot-ut.img` SHA256 `a9f372d3a1fad0817f2b4d50098d152b27114f804e358f26e063ec77b120f442` (copy `boot-ut-a9f372d3.img`), kernel `#20`.
- It is `9434056d…` (item 19, NTSync) plus `/usr/lib/stone/qtmir/libqtmirapplicationplugin.so` (`9f37c44d…`, the tested build), and the changed `display-setup.sh` and `99stone-update-fixups`.
- Kernel identical (`Image` `97d7776b…`); the recovery's files are identical.
- `tools/qtmir/build.sh` is reproducible: a clean rebuild gives `9f37c44d…` again.
- Flashed 2026-11-30 (slot `_b`). After the boot:
  - `stone-display-setup` logged "qtmir: texture ownership fixes in place", and Lomiri runs the patched plugin;
  - `stone-ntsync` is active, `/dev/ntsync` exists (misc minor 98 this time; the minor is dynamic), and `stone-ntsync-test.py` passed 14 of 14 against the module loaded at boot;
  - `stone-bt-volume` is active.

Next:
- Upstream: an issue and a merge request for qtmir with both patches (item 5), and an issue for the android platform's leaked `mga::Buffer` texture. Shown to the user first.
- UTDeck: its S1 can point to this item. The Ace 5 runs the same qtmir, so the same plugin should fix it there.

## 21. Fixes from giuliac-ut

The giuliac-ut port (OnePlus Ace 5) was built from this port's notes. While UTDeck was developed on it, it gained 65 commits (to `dab7327`, 2026-12-11). They were checked on 2026-12-12 for what applies here. The fixes that apply to Ubuntu Touch in general, from both ports, are listed for other ports' maintainers in [fixes-for-other-ports.md](fixes-for-other-ports.md), with their upstream states. This item covers only stone.

Already here, from giuliac-ut or shared with it: `26564e6` (qtmir textures), `221c612` (NTSync), `8d87991` (the earbuds' own volume), `4b4ba95` (LE keyboards, bluebinder, call volume). Several of giuliac-ut's own files came from here in the first place: `mms-route.py`, `apndb-prefer-mvno.py`, `bt-autoconnect.py`, `gnss-netstate.py`, the netd stub, the repowerd config generator, the biometryd build.

### Apply (in this order)

1. **The refresh-rate switch, live** (the user's request). Today's switch saves the choice and restarts lightdm, so open apps close. giuliac-ut's version switches at once:
   - **Mir's Android platform**, rebuilt from source instead of today's byte patch. On `72f96d2`:
     - this port's present-fence patch (`tools/upstream/mir-android2-platform-0001-…`);
     - giuliac-ut's `0001` (Mir reads the display configuration again when the vsync period changes);
     - its `0002` (Mir answers the composer's refresh request with a frame, except within 1.5 s of a display power change);
     - its `0003` (one EGLImage per buffer and display, for screen capture).

     The four apply together without conflicts (checked 2026-12-12).
     - It goes in `display-setup.sh` like the qtmir plugin: a bind mount checked against the stock `146cf674…`.
     - This replaces today's byte patch.
   - **The service:** giuliac-ut's `display-config.py` (`io.giuliac.Display1`, renamed for stone) with this port's HIDL backend. `display-mode.py` already has every call needed: `perform()` ops 3–6 and `OP_REFRESH_SCREEN` 10, which it already sends after a switch.
   - **Settings:** the Brightness section becomes giuliac-ut's slider, or two choices that switch at once. The confirmation dialog goes.
   - The save file and the boot step in `display-setup.sh` stay; `stone-refresh-rate` calls the service.
   - Kernel patch `0008` already sends the panel's rate command at each change.
   - **Live test:** switch 60 and 120 on a still home screen, then while scrolling. Check the panel (`fps-panel.py`), `mirout` on both sockets, and a running app.
   - Also check a wake at each rate, since giuliac-ut's black screen after a wake came from 0002 before its 1.5 s guard.
   - Then check the frame rate while scrolling at 120 Hz against item 11's 95–103 fps, because the rebuilt module replaces the byte patch.
2. **Apps at the panel's real rate:** giuliac-ut's `qtubuntu-0001` (Qt 5 and Qt 6 `ubuntumirclient` plugins).
   - This port has the bug too: item 11's "the test app's own `frameSwapped` counter under-counted by half" was it, so every app animates at double speed at 120 Hz.
   - Needed for item 1's running apps to follow a switch.
   - Installed like the others (bind mount, checked against the stock plugin).
   - **Live test:** a test app through `QT_PLUGIN_PATH` first. Qt's "using vsync: 8.33 ms", and a rotation at its real speed.
3. **adbd:** giuliac-ut's `adbd-0001` fixes this port's segfault on `adb push` (item 2, "adbd sometimes segfaults on `adb push`"; the same freed PAM handle).
   - First check that the stock `/usr/bin/adbd` here is `794973fa…`, the build giuliac-ut's binary (`6ecb71f9…`) was made from. If it is, the binary can be reused; otherwise rebuild with `tools/adbd/build.sh`.
   - `adbd-0002` (adb lost for good after a reset, also seen in item 2) only together with a gadget re-bind. That is the UDC part of giuliac-ut's `usb-recheck.py` with `4e00000.dwc3`, or usb-moded !28.
   - Then check whether `usb-mtp-reconnect.py` is still needed.
   - **Live test:** a directory push and pushes back to back. Then (with 0002) unplug and replug, and a computer resetting the device.
4. **Small files:**
   - `/etc/environment` with `GLIBC_TUNABLES="glibc.rtld.optional_static_tls=4096"`, so `adb shell 'command'` can run libhybris programs (several test scripts set it by hand today).
   - `mms-route.py`: giuliac-ut's re-check on NetworkManager's state changes, the 15 s route check, and the dotfile temporary name.
   - The call handler's crash recovery drop-in (`zz-giuliac-recover.conf`), beside `zz-stone-ucm-ports.conf`.
   - `--elevated-privileges=LSM` for `lxc-attach` in `logd-watchdog.py` and `bt-address.sh`. This only silences a warning.
5. **For UTDeck's Wine games:** qtmir's server library with `qtmir-0003` (Lomiri aborting when a window that minimized itself is activated) and `qtmir-0005`, with Mir's `mir1-0001` (a log line on every frame), `mir1-0004` and `mir1-0006`.
   - giuliac-ut's prebuilt pair also carries its X11-on-the-GPU work and needs its Xwayland, so build a pair with only these patches.

### Test first, then decide

| Fix | Test on stone |
| --- | --- |
| Wake-on-WLAN (`wifi.wake-on-wlan=8`): Wi-Fi dropped at every suspend | `iw phy phy0 wowlan show`; Wi-Fi and `suspend_stats` after a suspend (never measured here) |
| The Bluetooth switch cutting the chip's power (giuliac-ut's rfkill rules, indicator patch, `bt-power-watch.py`) | dmesg and logcat around a toggle off and on; item 13's open "HAL dies while Bluetooth is off" may be this |
| `crtc_event` CPU time (`vblankoffdelay` 0) | `top -H` with the screen on and still, before and after `echo 0 > /sys/module/drm/parameters/vblankoffdelay`; probably small on this video-mode panel |
| GNSS assistance certificates (`gnss-cacert.py`, HIDL `vendor.qti.hardware.cacert@1.0`, declared in this vendor's manifest) | logcat "Waited one second for vendor.qti.hardware.cacert"; `xtradownloadtime` in `xtra.sqlite` |
| `ims_rtp_daemon` restart loop | logcat "Dpl initialize Failure", init restarts |
| The A/B slot marked successful (`mark-boot-successful`) | `fastboot getvar slot-successful:b` and `slot-retry-count:b` |
| `console-setup.service` failing | `systemctl --failed` |
| A CPU floor in a user's cgroups (`CONFIG_UCLAMP_TASK_GROUP=y` here) | `cat /sys/fs/cgroup/cgroup.controllers`; only for UTDeck |
| Game controllers' raw HID rule | a pad in Steam Input or SDL; only for UTDeck |
| 60 fps video | `dumpsys media.camera` frame-rate ranges; a camera recording here had just under 24 fps (`roadmap-hardware-2.md`, item 3) |
| Bluetooth background scan with the LE keyboard paired, during suspend | `suspend_stats` and wakeup sources. giuliac-ut's fix (LL privacy) cannot work on 5.4 |

### Not applicable here

- Android 16 / AIDL only:
  - the ringback patch (the HIDL interface uses a bool);
  - `qcrilam-bridge`, `hfd-feedback`, the KeyMint shared secret, the tethering stub for `nicmd`.
- The droid audio module only (this port uses UCM). This covers the reader thread for recording while playing, the audio policy's 16-bit inputs, `bt-sco-hal`, and the stuck binder in PulseAudio.
- Kernel 6.1 only:
  - MTP: this kernel has `f_mtp` (`0007`).
  - The 5 s controller drop: 5.4's `hci_conn_security` waits instead.
  - `hci_vhci` legacy SCO: this port has `0009`.
  - The Bluetooth suspend notifier quirk: 5.4 has none.
- OnePlus only: the alert slider, under-display fingerprint light, UPower's charger units, `usb-recheck.py`'s cable event replay, horae, the thermal levels.
- The QMS / QHDC GNSS wait: no QMS on this vendor.
- NFC: absent on this unit.
- X11 on the GPU (Xwayland with DRI3, landscape X screen, lower resolutions) and Morph's `--display=none`: they need giuliac-ut's Xwayland. They could follow once item 1 and the Mir rebuild are in place.
- Waydroid (giuliac-ut's stage 8): Halium 16 images. This port would need its own Halium 14 images first; parts that would carry over are listed in `fixes-for-other-ports.md`.

### Items 1 and 2: implementation (2026-12-12)

Read on the phone first: the packaged files are the builds giuliac-ut's patches were made for.
- `mir1-platform-graphics-android2-16` `1.8.0~…~72f96d2`: stock `146cf674…`, today under the byte patch `bc58bdfd…`.
- `qtubuntu-android` and `qtubuntu-qt6` `0.66~20260611093408.21~b4f0209`: `af0545ba…` and `433aff7e…`, the same as giuliac-ut's.
- `adbd` `794973fa…`, the same as giuliac-ut's (for item 3).

**Mir's Android platform:** `tools/mir-android2-platform/build.sh`, with Debian's flags as `tools/qtmir/`.
- The patches, in order:
  - `0001`: this port's present-fence patch;
  - `0002`–`0004`: giuliac-ut's `0001`–`0003`.
- Unpatched, the build has the packaged module's `.text` size (`0x391a0`), libraries, exports and imports.
- Patched: `ce1c1040…`, the same from two builds.
- It goes to `usr/lib/stone/mir/` in the overlay.
- `display-setup.sh` bind-mounts it over the stock `146cf674…`, in place of the byte patch. It is mounted from the root filesystem, not from `/run`.

**The apps' plugins:** `tools/qtubuntu/build.sh` (giuliac-ut's script).
- Qt 5 `a4c48278…`, Qt 6 `677ac933…`: byte for byte giuliac-ut's tested builds.
- They go to `usr/lib/stone/qtubuntu/qt5|qt6/`, bind-mounted over the stock plugins.

**The service:** `usr/lib/stone/display-service.py` (`stone-display.service`, root).
- It offers `io.stone.Display1`, the interface of giuliac-ut's `io.giuliac.Display1`: `RefreshRates`, `RefreshRate`, `SetRefreshRate(u)`. The backend is `display-mode.py`'s HIDL client.
- It keeps the choice in `/etc/stone/refresh-rate`.
- D-Bus policy: `etc/dbus-1/system.d/io.stone.Display1.conf`.
- At its start it sets the saved rate if the panel is in another mode. `display-setup.sh` still sets a saved 60 before lightdm, so the session starts at that rate.

**Settings:** `RefreshRate.qml` offers one choice per panel rate ("Standard (60 Hz)", "Smooth (120 Hz)").
- A tap switches at once through the service. The restart dialog is gone, and the section is hidden when the service does not answer.
- `refresh_rate.py` is giuliac-ut's, over D-Bus.
- `stone-refresh-rate 60|120` calls the service, as any user. When the service does not answer, root switches the panel directly.

**Removed:** the request path (`stone-refresh-rate.path`, `stone-refresh-rate-request.service`, `refresh-rate-request.sh`, the tmpfiles entry). The init deletes their installed copies.

**Also changed:**
- `update-fixups.py` reports the qtmir and qtubuntu copies too.
- `tested-versions.txt` lists `qml-module-qtmir0.1`, `qtubuntu-android` and `qtubuntu-qt6`.
- `SOURCES.md` and `NOTICE` cover the new binaries.

**Live test:** `tools/phone-debug/stone-refresh-live-test.sh`.
- It installs everything until the next reboot: bind mounts, and the service as a transient unit. Then it restarts lightdm with the rebuilt Mir module.
- Its other commands: `status`, `set 60|120`, `anim` (`anim-speed.qml`, a Qt 5 app printing degrees and frames per second) and `wake` (`stone-wake-test.py`, giuliac-ut's virtual power key test).
- Pushed to the phone: `stone-refresh-live.tar` `639bfc86…` and the script.

### Items 1 and 2: live test (2026-12-12)

After `install` and an unlock:
- Every copy was in place, and the system compositor ran the rebuilt module.
- The service found "60 Hz (config 2), 120 Hz (config 0)" and started at 120 Hz.

| Test | Result |
| --- | --- |
| A Qt 5 app at 120 Hz (`anim-speed.qml`) | Qt's "Animation Driver: using vsync: 8.33 ms"; 180.0 degrees a second (the real speed) at 120 frames a second |
| A switch on a still home screen, 120 → 60 → 120 | the panel's vsync 8.35 → 16.71 → 8.35 ms within the same second; the system compositor and Lomiri (`mirout`) followed each time; the composer chose its other 60 Hz variant, config 3, by itself |
| The app running through a switch | 120 frames a second, then Qt's "animation driver switched to timer mode" and 60 frames a second at 60 Hz, then 120 again; 178–181 degrees a second throughout |
| System Settings > Brightness | the switch is instant, no dialog, apps stay open; the smoothness difference is significant (user) |
| The app drawer scrolled at 120 Hz, 25 s | 92.5–101.7 committed frames a second, mean 98.3, GPU at 700 MHz: as with the byte patch (item 11: 95–103) |
| The app drawer scrolled at 60 Hz after a live switch, 20 s | 58.7–59.8, mean 59.3: a frame on every refresh |
| Wakes (`stone-wake-test.py`, a virtual power key) | 20 of 20 at 120 Hz, 10 of 10 at 60 Hz, each with new frames on the panel |
| The kernel log | no GPU page fault or hang |

The phone was set back to 120 Hz (saved).

Image `out/halium14/boot-ut.img` SHA256 `84d0ef9c022147501b95175fc90ee22916ddb53649557ac2c1666724bfe6ca98` (copy `boot-ut-84d0ef9c.img`), kernel `#20`. Not flashed yet.
- It is `a9f372d3…` (item 20) plus items 1 and 2 above. The overlay changes are the new and changed files listed there, and the request path removed. The init also deletes the request path's installed files.
- The kernel is identical (`97d7776b…`), and the recovery's contents are identical (466 entries).
- To check after the boot:
  - `stone-display-setup` logs "compositor: present-fence wait removed, live refresh rate switch" and both "qtubuntu (Qt 5/6): apps get the panel's refresh rate" lines;
  - `stone-display.service` is active;
  - `stone-refresh-rate.path` is gone;
  - the Settings section switches;
  - `anim-speed.qml` turns at 180 degrees a second with no override.
- Flashed 2026-12-12 (slot `_b`). After the boot:
  - `stone-display-setup` logged:
    - "compositor: present-fence wait removed, live refresh rate switch";
    - "settings: refresh rate section added to Brightness";
    - "qtmir: texture ownership fixes in place";
    - "qtubuntu (Qt 5): apps get the panel's refresh rate", and the same for Qt 6.

    The four copies are mounted from `/usr/lib/stone`: `ce1c1040…`, `a4c48278…`, `677ac933…`, `9f37c44d…`.
  - `stone-display.service` is active ("60 Hz (config 2), 120 Hz (config 0)", 120 Hz at start).
  - The request path's unit, script and tmpfiles entry are gone.
  - `anim-speed.qml` with no override: Qt's step 8.33 ms, 180 degrees a second at 120 frames a second.
  - `stone-refresh-rate 60`, then `120`, as phablet: the panel, the system compositor and Lomiri each followed within 2 s; 120 is saved.
  - `stone-ntsync`, `stone-bt-volume` and Lomiri are active. No failed units, and no GPU fault in the kernel log.

### Item 3: adbd (2026-12-12)

**What this port had:** all three faults of giuliac-ut's `docs/stage4-hardware.md`, item 19.
1. adbd segfaults a moment after a file sync: item 2's "adbd sometimes segfaults on `adb push`". The cause is a freed PAM handle used again in UBports' `0020-services-Run-file-sync-operations-in-a-fork-with-PAM.patch`.
2. When adbd dies, the kernel unbinds the whole gadget (adb, MTP, USB networking), and only usb-moded binds it, at a mode change. This port recovered after 40 s–1 min only through a mode change usb-moded made itself.
3. After a `DISABLE` that is not a cable change, adbd never opens its endpoint again: item 2's "adbd logs `FUNCTIONFS_DISABLE` … never re-arms" after the computer's reset. glibc's `pthread_kill()` returns 0 for a thread that has exited, so `StopWorker()` waits forever.

**Built:** `tools/adbd/build.sh`, giuliac-ut's, with `adbd-0001` and `adbd-0002`.
- The package's own source: Android's `packages/modules/adb` at `android-14.0.0_r45`, with UBports' `packaging/adbd` at `6391ffe9`.
- Unpatched, it has the packaged `/usr/bin/adbd`'s 436 dynamic symbols, needed libraries and runpath (stock `794973fa…`, extracted from the root filesystem tarball).
- Patched: `c8233e36…`, installed to `usr/lib/stone/adbd/adbd`. The code is the same as giuliac-ut's tested `6ecb71f9…`; only the 20-byte build ID differs, because that build image had newer glibc headers.
- `display-setup.sh` bind-mounts it over the stock build, and `adbd.service.d/zz-stone-adbd-copy.conf` orders adbd after that unit.

**The binder:** `usr/lib/stone/usb-gadget-rebind.py` (`stone-usb-gadget-rebind.service`, root).
- It is the gadget-binding part of giuliac-ut's `usb-recheck.py`, with this phone's controller `4e00000.dwc3`.
- On each `udc` event it binds the gadget again within 10 s, if it is unbound, usb-moded is settled in a mode with `ffs.adb`, and adbd's `ep1` exists.
- It is needed because with 0002 adbd closes endpoint 0 at every disconnect, and the kernel then unbinds the gadget.

**Live test** (`tools/phone-debug/stone-adbd-live-test.sh`: bind mount and a transient binder until a reboot; installed over SSH on Wi-Fi, since it restarts adbd):

| Test | Packaged adbd | Rebuilt adbd with the binder |
| --- | --- | --- |
| 9 directory pushes (42 files, 24 MB) each followed by a shell, then 12 single-file pushes (3 pulls with the fix) | no crash this time (the crash does not come on demand, as on giuliac-ut); 33 PAM sessions opened, 11 closed: only the shells', none of the pushes' | no crash; 34 opened, 33 closed (the open one was the counting shell); the pulled file identical |
| adbd restarted by `install` | | gadget unbound, bound again by the binder, adb back |
| adbd killed with SIGSEGV | (item 2: back after 40 s–1 min) | gadget bound again 0.83 s after the kill, adb back by itself |
| Cable out about 15 s, then in | (works already) | works: this port's usb-moded leaves the mode 0.1 s after the unplug, stops adbd and starts it again at the plug-in, so 0002 is not involved here |
| The computer resets the device, cable in (`usbreset` on the PC, as KDE's MTP backend did in item 2) | `DISABLE`, "destroying transport UsbFfs", then nothing; adb gone until a replug 47 s later | the same adbd (same pid) reopened its endpoint 40 ms after `DISABLE`; `BIND`, `ENABLE` 0.7 s after the reset; gadget bound again by the binder; USB adb answered with no restart, replug or mode change |

- **The computer's adb server after the reset:** a reset in place sends the computer no hotplug event, so its running adb server does not list the phone again by itself. A fresh adb server (another `ADB_SERVER_SOCKET`) found it at once. A replug or `adb kill-server` does the same for the running one.
- **Found on the way:** writing `disconnect` to `/sys/class/udc/4e00000.dwc3/soft_connect` (giuliac-ut's stand-in for a computer going to sleep) **resets the phone**.
  - The PMIC's power-off reason is "Triggered from PS_HOLD (MSM Controlled Shutdown)", and ramoops kept no record.
  - Nothing in the port or in usb-moded's configfs backend writes `soft_connect`.
  - The test script's `softreset` command does, so do not use it on this kernel. `usbreset` on the computer is the test instead.

Image `out/halium14/boot-ut.img` SHA256 `03a9f9c1addd1654313434420be07a1dbf929497b9539f0c27a2602b369eed66` (copy `boot-ut-03a9f9c1.img`), kernel `#20`. Not flashed yet.
- It is `84d0ef9c…` (items 1 and 2) plus item 3:
  - `usr/lib/stone/adbd/adbd` (`c8233e36…`, 0755);
  - `usb-gadget-rebind.py` with its unit and wants link;
  - the adbd ordering drop-in;
  - the changed `display-setup.sh`, `update-fixups.py`, `tested-versions.txt` and apt hook.
- The kernel and the recovery's contents are identical.
- To check after the boot:
  - `stone-display-setup` logs "adbd: push crash and disconnect fixes in place";
  - adbd runs `c8233e36…`;
  - `stone-usb-gadget-rebind` is active;
  - push sessions are closed;
  - a `usbreset` on the computer brings adb back without a replug.
- Flashed 2026-12-12 (slot `_b`). After the boot:
  - `stone-display-setup` logged all seven steps, "adbd: push crash and disconnect fixes in place" last.
  - adbd runs `c8233e36…` from `/usr/lib/stone/adbd`.
  - `stone-usb-gadget-rebind` and `stone-display` are active. No failed units, no adbd crash, no GPU fault.
  - **The boot itself showed item 2's case fixed.**
    - 18.1 s: `ENABLE`.
    - 23.1 s: `DISABLE`, the computer resetting the device at its first MTP probe.
    - The same adbd opened its endpoint 0.17 s later, and the binder bound the gadget (23.35 s); `ENABLE` came 0.7 s after the reset.
    - Before, adbd stayed dead from this point until `usb-mtp-reconnect.py`'s replug at session start.
  - 6 directory pushes, 10 single-file pushes and a pull: 21 PAM sessions opened, 20 closed (the open one was the counting shell). The same adbd throughout; the pulled file identical.
  - `usbreset` on the computer: the same adbd, `BIND` 0.16 s after `DISABLE`, the gadget bound again, `ENABLE` 0.7 s after the reset. A fresh adb server on the computer listed the phone at once.

### Item 4 and item 2's session-start replug (2026-12-12)

**Changes:**
- **`etc/environment`** (new in the overlay; no package owns the file): the stock `PATH` line plus `GLIBC_TUNABLES="glibc.rtld.optional_static_tls=4096"`. pam_env reads it for every PAM session, so `adb shell 'command'` and ssh with a command can run libhybris programs. Login shells and systemd's managers already had the value from lxc-android-config.
- **`mms-route.py`:** giuliac-ut's three additions:
  - a new check on NetworkManager's `StateChanged`;
  - a check every 15 s that puts back routes NetworkManager removed;
  - the hosts file's temporary name is a dotfile, which dnsmasq skips.
- **`lomiri-telephony-service-handler.service.d/zz-stone-recover.conf`:** when the call handler ends with anything but success, Mission Control is restarted. Otherwise later calls have only the ringback tone until a reboot (seen on giuliac-ut).
- **`--elevated-privileges=LSM`** for `lxc-attach` in `logd-watchdog.py` and `bt-address.sh`. LXC 5.0.3 asks the container for a seccomp profile it does not have, under the old key, and logs "Unsupported config key lxc.seccomp"; the flag skips that.
- **`usb-mtp-reconnect.py`:** no replug at session start.
  - That replug was for adb, which the computer's reset at boot used to end for good; the rebuilt adbd now re-arms by itself (item 3).
  - A computer already attached at session start now counts as having got the MTP device while locked. So the unlock's replug, which MTP's storage list needs, still comes.

**Live test** (`tools/phone-debug/stone-small-fixes-test.sh`: bind mounts until a reboot, the user drop-ins as phablet):

| Test | Before | After |
| --- | --- | --- |
| `adb shell 'test_egl_configs'` | "Failed to load hybris linker … cannot allocate memory in static TLS block" | runs (EGL 1.5); `GLIBC_TUNABLES` set in the adb shell |
| The call handler killed (SIGKILL) | | Mission Control restarted (new pid), and it started a new handler itself; a call afterwards had audio (user) |
| Mobile data on, Wi-Fi switched off and on (user) | (giuliac-ut: routes gone until the 10-minute refresh) | "routes missing, putting them back" at the next 15 s check, the 7 host routes back within a second; MMS works (user); no dnsmasq load failure |
| `lxc-attach` to the container | 2 "lxc.seccomp" log lines per attach | none with the flag |
| A boot with the cable in, then an unlock (with the session-start replug removed) | two replugs: at session start and at the unlock | one replug, at the unlock. adb stayed up through the boot: the computer's reset at 23.1 s was absorbed by the rebuilt adbd and the binder. The computer's MTP listed the phone's internal storage and SD card |

The test drop-in for the MTP script (in phablet's `~/.config`) was removed after the test.

Image `out/halium14/boot-ut.img` SHA256 `4820e12140e531e49e5d1b0079d3258856e2740152ae52adde2f9c7e2a4f6690` (copy `boot-ut-4820e121.img`), kernel `#20`. Not flashed yet.
- It is `03a9f9c1…` (item 3) plus this section's changes:
  - new: `etc/environment` and the handler drop-in;
  - changed: `mms-route.py`, `logd-watchdog.py`, `bt-address.sh` and `usb-mtp-reconnect.py`.
- The kernel and the recovery's contents are identical.
- To check after the boot:
  - `/etc/environment` (0644) has the line, and `adb shell 'test_egl_configs'` runs;
  - the handler has the recovery drop-in;
  - `stone-usb-mtp-reconnect` logs only the unlock's replug;
  - the boot logs no "lxc.seccomp" line from `bt-address.sh`. Each attach logs it twice; the container's own start may still log it.
- Flashed 2026-12-12 (slot `_b`). After the boot:
  - `/etc/environment` is 0644 with the line. An `adb shell` command has `GLIBC_TUNABLES` set, and `test_egl_configs` runs (EGL 1.5).
  - The handler's drop-ins are `zz-stone-recover.conf` and `zz-stone-ucm-ports.conf`. The MTP script has no drop-in left.
  - `stone-usb-mtp-reconnect` logged "PC attached in mtp_adb at session start; reconnecting at the unlock", then one replug at the unlock (45.8 s).
  - The computer's reset at 22.6 s: the binder bound the gadget again 0.26 s later, and adb stayed up.
  - The computer's MTP listed the internal storage and the SD card.
  - No "lxc.seccomp" line in the whole boot (2 per boot before).
  - `stone-mms-route` set its routes and hosts on mobile data with the new script.
  - `stone-display-setup` logged its seven steps.
  - `stone-display`, `stone-usb-gadget-rebind`, `stone-mms-route`, `stone-logd-watchdog` and adbd are active. No failed units, no adbd crash, no GPU fault.

Items 1 to 4 of this item's "Apply" list are done, and item 2's session-start replug is gone. Left: item 5 (qtmir and Mir builds with only the fixes UTDeck's Wine games need) and the "Test first" table.

### Item 5: Mir's and qtmir's server libraries (2026-12-12)

Stone's stock files are the builds giuliac-ut's patches were made for:
- `libmir1server.so.53` `86fec110…` (`libmir1server53` `1.8.3-0ubports1+0~20260922183534.3…gbp5e637d`);
- `libqt5mir1server.so.1` `0091f7de…` (`libqt5mir1server1` `0.7.2+0~20260902145802.6…gbp418ba7`).

giuliac-ut's prebuilt pair also carries its X11-on-the-GPU work and needs its Xwayland, so this port builds its own, with only these patches.

**qtmir** (`tools/qtmir/build.sh`, which now also builds `libqt5mir1server.so.1`):
- `qtmir-0003`, giuliac-ut's 0003, unchanged: Lomiri no longer aborts (`ASSERT: "extraInfo->previousState != Mir::MinimizedState"`) when a window that minimized itself is activated.
- `qtmir-0004`, giuliac-ut's 0005: the shell's first state for a new window no longer undoes a fullscreen its client set itself.
  - Rebased without giuliac-ut's 0004 (Lomiri's orientation passed to Mir for a landscape X screen). Its added `StartState` block now sits before `canRestoreTo()` instead of after 0004's `turnedForShell()`.
  - The patch's added and removed lines are the same as giuliac-ut's; a note in the commit message says so.
- Unpatched, the server library has the packaged one's 1182 exported symbols, needed libraries and soname. Patched: `c47cb42e…`, with the same 1182.
- The QML plugin built from the same tree is still `9f37c44d…` (item 20).

**Mir** (`tools/mir1/build.sh`, giuliac-ut's: upstream's v1.8.3 tarball with UBports' `packaging/mir1` at `5e637dbb`):
- `mir1-0001` (giuliac-ut's 0001): no log line on every subsurface frame. This port's journal held 569,224 of them from earlier Wine games.
- `mir1-0002` (giuliac-ut's 0004): the state an X11 client asks for while its window is mapped is kept.
  - Rebased without giuliac-ut's 0002 and 0003 (opaque regions; a landscape X screen and its rule making screen-sized X11 windows fullscreen).
  - `map()` reads a `_NET_WM_STATE` set before mapping.
  - The surface is never created fullscreen (giuliac-ut's "Found 1": its GPU then read a freed buffer).
  - Once the surface exists, the client's latest state is applied, not the copy taken before the X replies.
  - The two hunks that used the rule's `make_fullscreen` and `covering_fullscreen` were written again without them.
- `mir1-0003` (giuliac-ut's 0006, unchanged): a screen capture session's GL context is released after each capture.
- Patched: `1a34d945…`, the same from two builds, with the packaged library's 481 exported symbols, needed libraries and soname.

**In the overlay:** `usr/lib/stone/mir1/libmir1server.so.53` and `usr/lib/stone/qtmir/libqt5mir1server.so.1`.
- `display-setup.sh` bind-mounts each over the stock build.
- The system compositor and Lomiri both load `libmir1server`; both start after `stone-display-setup` (`Before=lightdm`).
- `update-fixups.py`, `tested-versions.txt` and the apt hook cover them, as do `SOURCES.md` and `NOTICE`.

**Live test** (`tools/phone-debug/stone-mir-server-test.sh`: bind mounts and a lightdm restart; giuliac-ut's `screencast-leak-test.sh`, `x11-screen-probe.py` and `x11-iconify-test.py`, copied to `tools/phone-debug/`):

| Test | Packaged libraries | Rebuilt |
| --- | --- | --- |
| An X11 window whose `_NET_WM_STATE` says fullscreen before it is mapped (SDL2's way) | fullscreen cleared within 0.2 s, the window under the top bar at 1080x2305, 2 of 2 | fullscreen at 1080x2400, 3 of 3 |
| A screen-sized window asking for fullscreen right after mapping (Desk Job's way); and one asking after 500 ms | fullscreen 6 of 6: the probe does not hit the race here (on giuliac-ut it showed only with the real game) | fullscreen 3 of 3; 2 of 2 |
| Screen capture: 5 small and 5 full-size sessions, then 15 full-size (system compositor's kgsl counters) | 10 sessions: `gpu.kernel` 3.1 → 10.9 MB; `egl_image` flat, already fixed by item 1's Mir module | 10 sessions: 3.1 → 13.3 MB, then **the same to the byte over 15 more full-size sessions**. giuliac-ut's result too: at most two sessions' worth held, never more. A capture had the screen in it (97 % non-zero bytes), not black |
| A window minimizing itself at every focus loss, brought back from the app switcher three times (user) | (giuliac-ut: Lomiri aborted at the second return) | Lomiri the same process throughout, no assert |
| A Wine game through UTDeck, 44 s and then 85 s (user) | (about 3600 lines a minute) | 0 per-frame lines. Three `wl_subsurface.place_above` warnings at each game start, another `TODO` of Mir's, not per frame |
| Kernel log | | no GPU page fault |

- The baseline run shows no leak beyond the EGLImages that was proven on this phone: 10 sessions are not enough to tell a plateau from a slope.
- The rebuilt Mir holds a plateau over 25 sessions and frees the rest as giuliac-ut measured. That is what the patch is for.

Image `out/halium14/boot-ut.img` SHA256 `976e0fdbf5c23c44fbd3fae71cdd0c2599fcd7d472df48584e32290ea17a75fa` (copy `boot-ut-976e0fdb.img`), kernel `#20`. Not flashed yet.
- It is `4820e121…` plus item 5:
  - new: `usr/lib/stone/mir1/libmir1server.so.53` (`1a34d945…`) and `usr/lib/stone/qtmir/libqt5mir1server.so.1` (`c47cb42e…`);
  - changed: `display-setup.sh`, `update-fixups.py`, `tested-versions.txt` and the apt hook.
- The kernel and the recovery's contents are identical.
- The image is 68,702,208 bytes; it was 67,084,288, and `boot_b` holds 134,217,728.
- To check after the boot:
  - `stone-display-setup` logs the two new lines, mir1 and "qtmir server";
  - the system compositor and Lomiri map the rebuilt `libmir1server` and Lomiri the rebuilt `libqt5mir1server`;
  - the pre-map fullscreen probe stays fullscreen;
  - a capture works.
- Flashed 2026-12-12 (slot `_b`). After the boot:
  - `stone-display-setup` logged all nine steps, with "mir1: no log line per subsurface frame, X11 window state kept, capture memory freed" and "qtmir server: minimize abort and first-state fullscreen fixes in place".
  - Lomiri maps both libraries from the copies: the inodes in its maps are those of `/usr/lib/stone/mir1/libmir1server.so.53` and `/usr/lib/stone/qtmir/libqt5mir1server.so.1`.
  - The pre-map fullscreen probe: fullscreen at 1080x2400, 2 of 2.
  - A capture has the screen in it (97 % non-zero bytes).
  - No adbd crash, no GPU fault.
  - The one failed unit is `logrotate.service` ("stat of /var/log/syslog failed", "… auth.log failed"). That is lxc-android-config's logrotate file (item 5, !217) at its daily run, not this change.

Items 1 to 5 of this item's "Apply" list are done. Left: the "Test first" table. The memory note "push single files only" was updated with item 3's image.

### The "Test first" table (2026-12-12)

**Read first:**
- As phablet, then with `tools/phone-debug/stone-test-first-probe.sh` (root, read-only; filtered output, MAC addresses and long numbers masked).
- The journal holds no kernel lines on this port: lxc-android-config sets journald's `ReadKMsg=no`. So old boots cannot show suspends or the kernel's side of anything.

| Item | Found on stone | Decision |
| --- | --- | --- |
| `crtc_event` (`vblankoffdelay`) | `vblankoffdelay` -1, written by the vendor's `init.qcom.early_boot.sh` at container start; `crtc_event` 7.5 % of a core with the screen on and still | apply |
| ims_rtp_daemon restart loop | the same failure as giuliac-ut ("qpDplMainLoop : DPL Initialize Failed", "SingoConfig::Init() … Unable to get DPLConfig", exit status 2); 308 restarts in 25 minutes | apply |
| GNSS certificate service (`vendor.qti.hardware.cacert@1.0`) | declared in the vendor manifest, not running: the location service (pid 867) logs "Waited one second for vendor.qti.hardware.cacert" every second, and init "Could not find" it | apply |
| A CPU floor in a user's cgroups | the cpu controller is in cgroup v2; `user.slice`, `user-32011.slice` and `user@32011.service` at `cpu.uclamp.min` 0.00 | apply (for UTDeck) |
| The A/B slot marked successful | `bootctl`: current slot 1 (`_b`), marked successful; slot 0 marked too, not bootable (item 18) | not needed |
| `console-setup.service` | active, result success | not needed |
| 60 fps video | the cameras' target frame-rate ranges end at `[30 30]` (rear: 10-10, 15-15, 13-24, 15-24, 24-24, 13-30, 30-30; front: 10-10, 15-15, 15-24, 24-24, 10-30, 30-30) | not applicable |
| repowerd "Failed to initialize libsuspend" | it then uses `LogindSystemPowerControl`, whose `allow_automatic_suspend()` is empty: **nothing ever starts a suspend** (see the suspend test below; first read as harmless) | to decide |
| Wake-on-WLAN, suspend itself, the LE keyboard's scan during suspend | the Wi-Fi supports Wake-on-WLAN (magic packet, disconnect, patterns, GTK rekey) and nothing sets a trigger; `/sys/power/suspend_stats` 0 and 0 and the SoC's `vmin`/`vlow` counts 0 this boot, with USB power online (the cable keeps the phone awake) | a test unplugged, below |
| The Bluetooth switch cutting the chip's power | | with the suspend test |
| Game controllers' raw HID | no `/dev/hidraw*` without a pad | later, with a pad |

**Fixes:**
- **`usr/share/halium-overlay/android/vendor/bin/init.qcom.early_boot.sh`:** the vendor's script (`a95efbad…`, the phone's), with `echo 0` instead of `echo -1` for `vblankoffdelay` and a comment. It is bind-mounted over the vendor's by the Halium overlay, as `init.qcom.usb.rc` is. With 0 the vblank interrupt is no longer switched off and on for each frame. Mir keeps HWC vsync on while the display is on, so the composer asks for a vblank event every frame.
- **`usr/share/halium-overlay/android/vendor/etc/init/ims_rtp_daemon.rc`:** the vendor's service (`499ad743…`, this vendor's group list), `disabled`, without its restart trigger on `vendor.ims.DATA_DAEMON_STATUS=1`. The daemon is IMS media on the application processor (Wi-Fi calling, video calls); VoLTE voice runs in the modem.
- **`etc/systemd/system/user@.service.d/zz-stone-uclamp.conf`:** `max` in the three groups as each user's manager starts (giuliac-ut's).
- **`usr/lib/stone/gnss-cacert.py` with `stone-gnss-cacert.service`** (as `radio`; giuliac-ut's, unchanged apart from a reference): registers `vendor.qti.hardware.cacert@1.0::IService/default` on hwbinder and answers `getCertificates` from Ubuntu's CA bundle, as the vendor's `CACertService.apk` does on Android.

**Live test** (`tools/phone-debug/stone-test-first-fixes.sh`, until a reboot):

| Test | Result |
| --- | --- |
| `vblankoffdelay` 0, screen on and still, 15 s each | `crtc_event` 9.1 % of a core before, 0.0 % after |
| `ctl.stop vendor.ims_rtp_daemon` | `stopped`; no restart in the next 290 s (the last exit was 2.5 s before the stop); IMS still `Registered`, `VoiceCapable`, `SmsCapable`; a call and an SMS afterwards work (user) |
| `cpu.uclamp.min` written | the three groups read `max` |
| `gnss-cacert.py` started (see the image below) | "120 CA certificates", registered. The XTRA client (`LocSvc_xtra2`) asked twice for a root certificate and got one (`system:d4c339cb.0`) each time, then logged `onInjectXtraData … injectXtraData`: the assistance data downloaded and was handed to the GNSS engine. One more "Waited one second" line, before the registration |

Image `out/halium14/boot-ut.img` SHA256 `ec1aab652a05fc51bdd6478774efc2b26cc057533e3e95227e3dcc4c1328df8f` (copy `boot-ut-ec1aab65.img`), kernel `#20`. Not flashed yet.
- It is `976e0fdb…` (item 5) plus the four fixes above:
  - the vendor's early-boot script with `vblankoffdelay` 0 (0755);
  - `ims_rtp_daemon.rc`;
  - the uclamp drop-in;
  - `gnss-cacert.py` with its unit and wants link.
- The kernel and the recovery's contents are identical.
- To check after the boot:
  - `vblankoffdelay` 0 and `crtc_event` near 0 % with the screen on;
  - `init.svc.vendor.ims_rtp_daemon` stopped with no restarts, IMS registered, a call and an SMS;
  - the three groups at `max`;
  - `stone-gnss-cacert` active, with no "Waited one second" lines and an `injectXtraData`.

### The suspend test (2026-12-12)

`tools/phone-debug/stone-suspend-test.sh` (as phablet), after giuliac-ut's method (its `docs/stage4-hardware.md`, item 11):
- the time asleep is `CLOCK_BOOTTIME` minus `CLOCK_MONOTONIC`;
- the kernel's counters come from `/sys/power/suspend_stats`, the SoC's `soc_sleep/stats` and the 107 wakeup sources in `/sys/class/wakeup`;
- a logger writes a line every 10 s while userspace runs.

The run:
- The phone was unplugged, the screen off, Bluetooth off, untouched for 6 minutes.
- Then the PC pinged it over Wi-Fi every 2 s for 2 minutes.

| | Result |
| --- | --- |
| Time asleep | 0 s: `CLOCK_BOOTTIME` and `CLOCK_MONOTONIC` stayed equal, and the logger wrote every 10 s throughout |
| Suspends | 0 succeeded, 0 failed: **none was attempted** |
| The SoC's deepest sleep (`vmin`) | 0 → 5061 in the 10 minutes off the cable (about 8 a second), and it stopped at the plug-in. Qualcomm's idle power collapse reaches it without a kernel suspend |
| Wi-Fi | up throughout; 60 of 60 pings answered |
| Wakeup sources that counted | `eventpoll` 713, `NETLINK` 709, the PMIC's RTC 489, `qrtr_ws` 193 (the modem), `usb_moded_input` 88, `fpc_ttw_wl` 84 (the fingerprint sensor), the battery 80 + 71, `IPA_WS` 54 |

**Why nothing suspends:**
- repowerd suspends automatically only through libsuspend (`src/adapters/libsuspend/libsuspend.c`), which tries three backends:
  - earlysuspend;
  - autosleep, if `/sys/power/autosleep` exists;
  - legacy (`mem` to `/sys/power/state`), only if `/sys/power/wake_lock` does **not** exist.
- This kernel has `CONFIG_PM_WAKELOCKS=y` and `# CONFIG_PM_AUTOSLEEP is not set`, so none of them fits: "Failed to initialize libsuspend".
- repowerd's fallback, `LogindSystemPowerControl`, has an empty `allow_automatic_suspend()`. It never asks logind to suspend; logind's own idle action is blocked by repowerd's `idle` inhibitor.
- Android's `system_suspend` runs in the container (pid 1645), but it suspends only once Android's framework enables autosuspend, which nothing does on Halium. It also knows nothing of Ubuntu Touch's screen or activity.

**Compared with giuliac-ut:**
- Its kernel has the same settings: `PM_AUTOSLEEP` not set, `PM_WAKELOCKS=y`. UBports' GKI defconfig has `PM_USERSPACE_AUTOSLEEP` instead.
- Yet its suspends were attempted and failing even at stock. What started them there is not in its notes; most likely the Halium 16 side.
- Its three fixes (Wake-on-WLAN, the vhci notifier, LL privacy) only matter once something suspends.

**Ways for stone, to decide:**
1. `CONFIG_PM_AUTOSLEEP=y` in this port's kernel (5.4 has `kernel/power/autosleep.c`). libsuspend then finds its autosleep backend and repowerd suspends as it is designed to: its wake lock held while the screen is on, autosleep when it is off. Needs a kernel build (`#21`) and its tests. Then Wake-on-WLAN, and the Bluetooth keyboard's unfiltered scan, which 5.4 cannot filter (item 21's table), become the next items.
2. Find what starts the suspends on giuliac-ut first, and use the same here if it carries over.
3. Leave it. With the screen off the SoC already reaches its deepest sleep state about 8 times a second; a standby drain measurement (a night unplugged) would say what a real suspend would add.

**Decision (the user, 2026-12-12): way 1, autosleep in the kernel.**

**Kernel `#21`:**
- `CONFIG_PM_AUTOSLEEP=y` added to `kernel/config/halium-sunstone.fragment`.
- `#21 SMP PREEMPT Sat Dec 12 23:10:50 EST 2026`, Image SHA256 `cb6a301dcc437ee42a6a99ab83752022999ad1c7f078c762fce74f7bd98c5c18`, kept as `out/halium14/Image-21`. `#20`'s Image, `.config` and `Module.symvers` are kept in `out/kernel-20/`.
- The `.config` differs from `#20`'s only by `CONFIG_PM_AUTOSLEEP=y`.
- `Module.symvers` is byte-identical (14,416 symbols, the same CRCs), so the vendor modules load as before. `struct wakeup_source` has no autosleep-only fields in this tree; the option adds `kernel/power/autosleep.c` (`pm_autosleep_init`, `queue_up_suspend_work`) and `/sys/power/autosleep`.
- The build's three warnings are in files the full rebuild recompiled: `scripts/mod/modpost.c`, `qpnp-smb5.c` and NTSync's `ntsync.c`.
- `ntsync.ko` and `hci_vhci.ko` came out byte-identical.

**Wake-on-WLAN:** `etc/NetworkManager/conf.d/zz-stone-wake-on-wlan.conf`, `wifi.wake-on-wlan=8` (the magic packet, the vendor's `wowlan_triggers`), giuliac-ut's. Without a trigger, cfg80211 disconnects Wi-Fi at every suspend.

Test image `out/halium14/boot-ut-b9d58a69.img` (SHA256 `b9d58a694f18c97a6da75ae8c70003b9a55d4845beefa4004e8177f1b3dc94ed`):
- It is `ec1aab65…` with kernel `#21` and the Wake-on-WLAN file; the recovery's contents are identical.
- To test after booting it:
  - libsuspend's backend: repowerd logs no "Failed to initialize libsuspend";
  - the suspend test unplugged, first with Bluetooth off: suspends succeed, time asleep counts up, Wi-Fi stays up and pings are answered;
  - then with Bluetooth on and the LE keyboard paired: whether its unfiltered background scan keeps waking the phone;
  - and as daily checks: a call coming in while asleep, an alarm, music with the screen off, charging.

**Flashed 2026-12-12 (slot `_b`), the suspend test again** (unplugged, screen off, Bluetooth off, 6 quiet minutes, then 2 minutes of pings):
- **Before unplugging:** `uname` `#21`, `/sys/power/autosleep` present (`off` with the cable in), repowerd's log without "Failed to initialize libsuspend". `iw phy phy0 wowlan show`: "wake up on magic packet".

| | Kernel `#20` (no autosleep) | Kernel `#21` |
| --- | --- | --- |
| Time asleep | 0 s in about 10 minutes | **565 s** in about 11 minutes off the cable (about 83 %) |
| Suspends | 0 succeeded, 0 failed (none attempted) | **212** succeeded, 71 failed (freeze 8, suspend 8, late 3, noirq 23); the last failure `c800000.qcom,icnss` (the Wi-Fi driver), -16 (busy) |
| The SoC's `vmin` | 5061 | 2377 (fewer, since much of the time was suspended) |
| Wi-Fi | up, 60 of 60 pings answered, 70 ms on average | up (logged at each wake-up), 60 of 60 pings answered, 233 ms on average: each ping woke the phone |
| Wakeup sources | `eventpoll` 713, `NETLINK` 709, RTC 489, `qrtr_ws` 193 | `NETLINK` 5180, `eventpoll` 5178, `usb_moded_input` 580 (most at the unplug and the replug), `bq25890_charger` 276, `sc8551_standalone` 274 (the two charger chips), `qrtr_ws` 219 (the modem), `fpc_ttw_wl` 105 (the fingerprint sensor), RTC 85 |

- giuliac-ut's comparable run slept 61 %.
- What stands out: the charger chips' events, and the `NETLINK` and `eventpoll` sources, most likely the power-supply uevents that follow them. giuliac-ut found Android's health HAL waiting on the uevent socket with `EPOLLWAKEUP`.
- Not looked into yet; the phone sleeps most of the time as it is.

**With Bluetooth on and the LE keyboard connected** (the same test right after; the keyboard stayed connected, untouched):
- Between the first and last unplugged log lines (598 s): asleep 273 s, about **46 %** (83 % with Bluetooth off).
- Suspends +202, failed +97 (freeze +19, suspend +16, noirq +18).
- Pings 60 of 60, 188 ms on average.
- **New among the wakeup sources:** `4a84000.qcom,qup_uart` 368 (the Bluetooth chip's UART) and `hal_bluetooth_lock` 228 (the Bluetooth HAL's wake lock). The others were as in the first run: `eventpoll` 6221, `NETLINK` 6203, `qrtr_ws` 414, RTC 401, the charger chips 280 and 276.
- So the connected keyboard, or the background scan for this phone's other paired LE devices, wakes the phone about every 1.6 s through the UART. Which of the two needs `btmon` (root) during an idle minute.
- This port's 5.4 kernel cannot put devices with an IRK on the controller's accept list, so the scan is unfiltered (giuliac-ut's LL privacy fix needs 6.1). The keyboard is the user's to judge: disconnecting it when unused, or a fix found with `btmon`.

**This image's other fixes, from boot:**
- The Halium overlay mounts the vendor's `init.qcom.early_boot.sh` and `ims_rtp_daemon.rc` copies.
- `crtc_event`: 0 ms of CPU in 10 s with the screen on.
- No `ims_rtp_daemon` exit; IMS `Registered`, `VoiceCapable`, `SmsCapable`.
- The three uclamp groups at `max`.
- `stone-gnss-cacert` active; GNSS has not asked for certificates yet this boot, since no fix has been requested.
- No failed units.

**Daily checks while asleep (the user, 2026-12-13):** an incoming call with the screen off rang; an alarm set a few minutes ahead rang on time, unplugged with the screen off; music played on with the screen off, unplugged; charging works. **Kernel `#21` and image `b9d58a69…` are done.** The kernel fork's `stone-ut` branch has the fragment as a commit and still needs `CONFIG_PM_AUTOSLEEP=y` added (item 4).

**The Bluetooth switch (2026-12-13)** (`tools/phone-debug/stone-bt-switch-capture.sh`: root, read-only, 100 s; the rfkill switches every 0.25 s, the HAL's pid, the kernel's Bluetooth lines, bluebinder's, BlueZ's and `stone-bt-autoconnect`'s journals, Android's Bluetooth log lines; addresses masked). The user switched Bluetooth off, on, off and on in the indicator, about 15 s apart, with nothing connected:
- **Each "off" blocked both Bluetooth rfkill switches**, `bt_power` (`soc:bt_wcn3990`, the vendor's btpower driver) and `hci0`. `/dev/rfkill` is `root:android_input` 0660 and phablet is in `android_input`, so the indicator uses rfkill (giuliac-ut's case before its fix).
- **The HAL (pid 2405) and bluebinder (pid 2664) stayed the same processes** throughout.
- **After each "on", the adapter powered on and BlueZ paged the earbuds** at once (`stone-bt-autoconnect`; `br-connection-page-timeout`, the earbuds were not around). So the chip answered.
- Android's log has no firmware load, subsystem restart or HAL error, only the HAL's in-band sleep handshakes (`IBS_WAKE_IND`, `SLEEP_IND`).
- After each block, the HAL passed packets from the chip to bluebinder for a few seconds ("Writing packet from HAL to vhci device failed: No such device or address", up to 20). The packets went nowhere, since `hci0` was closed.
- **Kernel patch 0010:** "rfkill: no links left after disconnect" at the first block. At the second, "some links left after disconnect": that was `stone-bt-autoconnect`'s page attempt still in progress ("br-connection-aborted-by-local").
- **btpower's `set_block`** (`drivers/bluetooth/btpower.c`, `bluetooth_toggle_radio()`) calls the power setup whenever the state changes, and `bluetooth_power()` logs only with `pr_debug`. So by the code, a block probably powers the chip off as on giuliac-ut. Here the HAL and the chip came back working both times.

So giuliac-ut's failure (no firmware after the unblock, then the HAL dying) did not happen in two rounds. Item 13's one HAL death while Bluetooth was off stays unexplained.

**Decision:** no change for now. If it comes back, giuliac-ut's three pieces apply as they are: the rfkill udev rules, its patched indicator (falls back to BlueZ's `Powered`, a clean mgmt power off with the chip and HAL left up), and `bt-power-watch.py`.

**What the Bluetooth chip sends while idle (2026-12-13)** (`tools/phone-debug/stone-btmon-idle.sh`: root, `btmon` on `hci0` for 60 s, counts only; the cable in, so no suspend, and every message the chip sent counted; the screen off; the LE keyboard connected and untouched; paired also: the earbuds and two game controllers, not connected):

| | In the 60 s |
| --- | --- |
| ACL data | 4 packets in, all on handle 2 (the keyboard) |
| HCI events | none |
| LE advertising reports | 0; no scan enable commands: BlueZ ran no background scan |
| Host commands | none |
| Wakeup sources | `4a84000.qcom,qup_uart` 4, `hal_bluetooth_lock` 2 (the unplugged run: about 37 a minute) |

So neither suspect wakes the phone. The keyboard's link is nearly silent, and there is no scan, so 5.4's unfiltered scan does not come into play here.
- In the unplugged run with Bluetooth on, the UART's wake-ups (368) and the HAL's (228) were close to the number of suspend attempts (202 + 97). The extra wake-ups most likely come with each suspend cycle: the HAL's in-band sleep handshake with the chip over the UART (`IBS_WAKE_IND`/`SLEEP_IND` in its log). That also explains the extra failed attempts.
- Not traced further. Android uses the same HAL and kernel driver, so it may pay the same.
- Still to test: Bluetooth on with nothing connected, unplugged, to tell "Bluetooth on" from "the keyboard connected".

**Skipped (the user, 2026-12-13):** the remaining tests below. Each takes long runs for little gain on a phone whose standby drain is fine. **Item 21 is closed** with image `b9d58a69…` on the phone.

Left from the "Test first" table, not done:
- **Game controllers' raw HID rule:** with a pad.
- **Optional:** the charger chips' and `NETLINK` wake-ups with Bluetooth off.

### Upstream state (read 2026-12-12)

- Only libncicore #46 is merged. Every other merge request from both ports is open, and nothing is in the 24.04-2.x archive.
- Waiting for an answer from this side:
  - lxc-android-config !217: the maintainers suggest dropping the logrotate file instead.
  - docs.ubports.com !724: a reviewer asked whether it contains AI output.
  - kernel-nothing-sm7325 !1: the same reviewer said UBports' coming AI policy will likely reject it.

## 22. Release `ut24-4`, before a pause

For a few weeks after this release the test phone runs other Linux distributions (such as LuneOS and Droidian), which this repository does not cover; work on this port resumes after that. Upstreaming of the fixes it shares with giuliac-ut goes from giuliac-ut's repository (the user, 2026-12-13).

**The image:** `boot-ut.img` = `out/halium14/boot-ut-b9d58a69.img`, SHA256 `b9d58a694f18c97a6da75ae8c70003b9a55d4845beefa4004e8177f1b3dc94ed`, kernel `#21`. It is the image flashed and tested in item 21.
- A rebuild of the committed tree (`ecb8cf9`) gave `9c889618…`. It has the same kernel (`cb6a301d…`), the same header apart from the ramdisk's size, and every file of the ramdisk and of the recovery identical; only the archive's metadata (file times) differs.
- The release ships the tested file, as earlier releases did.
- The userdata image is unchanged since `ut24-1`: everything since then is in the boot image's overlay.

**The kernel fork:**
- `tools/make-kernel-fork.sh` regenerated the branch `stone-ut`, tag `boot-b9d58a69` = `54f7dc3353b44995bd8c3e7dc0670c2608c1d288`, in the worktree `out/kernel-fork`. It is crDroid's commit, patches `0001`–`0015`, and the fragment commit.
- It differs from the published `boot-ca678721` (`e0144c10`, the fork's `stone-ut` tip) only by the five autosleep lines in the fragment. The fragment commit's message names opportunistic sleep now.
- To publish (the user):
  ```
  git -C out/kernel-fork push --force-with-lease=stone-ut:refs/tags/boot-ca678721 https://github.com/alpha-liu-01/android_kernel_xiaomi_sm6375.git stone-ut boot-b9d58a69
  ```
- The script took a relative directory from inside the kernel tree (`git -C`), and its first run put the worktree there; it was removed. The script now makes the path absolute.

**README:**
- It says the port pauses for a few weeks after this release while the phone runs other distributions, and resumes after that.
- The status is updated: the live refresh-rate switch and apps at the real rate; suspend with Wi-Fi kept; GNSS assistance; adb's recovery; Wine games.
- Known issues:
  - adbd's crash on `adb push` is gone (fixed);
  - the apt line is corrected: `apt full-upgrade` was tested in item 7;
  - Bluetooth's cost to sleep is added.
- The rebuild scripts in `tools/*/build.sh` and `docs/fixes-for-other-ports.md` are listed.

**Release notes:** `out/release-ut24-4/notes.md` (not in the repository), with `boot-ut.img` and `SHA256SUMS` next to it. To publish (the user, or on their word):
```
gh release create ut24-4 out/release-ut24-4/boot-ut.img out/release-ut24-4/SHA256SUMS --title "Ubuntu Touch 24.04.2 20261213 update" --notes-file out/release-ut24-4/notes.md
```

## Sources

- [UBports installer configs](https://github.com/ubports/installer-configs) (v2 schema, `Spacewar.yml`)
- [halium-generic-adaptation-build-tools](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools) (`gsi-port-ci.yml`, `make-bootimage.sh`, `deviceinfo.sample`)
- [devices.ubuntu-touch.io source](https://gitlab.com/ubports/infrastructure/devices.ubuntu-touch.io) (`data/devices`, `portStatus.json`, `progressStages.json`)
- [UBports porting: Display cutouts](https://docs.ubports.com/porting/configure_test_fix/device_info/DisplayCutouts.html) (deviceinfo keys, units, the corner estimate)
- [UBports porting introduction](https://docs.ubports.com/porting/introduction/Intro.html) and [UBports installer porting notes](https://ubports-docs-dev.readthedocs.io/en/latest/_sources/porting/finalize/UBports_installer.rst.txt)
