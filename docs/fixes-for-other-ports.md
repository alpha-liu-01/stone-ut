# Fixes other Ubuntu Touch ports can reuse

This list is for maintainers of Ubuntu Touch ports. It covers fixes made in two ports by the same maintainer, which apply to other devices too.
- [stone-ut](https://github.com/alpha-liu-01/stone-ut): Redmi Note 12 5G. Snapdragon 4 Gen 1, Halium 14, a crDroid 14 vendor (HIDL HALs), kernel 5.4.
- [giuliac-ut](https://github.com/alpha-liu-01/giuliac-ut): OnePlus Ace 5. Snapdragon 8 Gen 3, Halium 16, a crDroid 12 vendor (AIDL HALs), kernel 6.1.

Both run **Ubuntu Touch 24.04-2.x**:
- Mir 1.8.3, and Mir's Android platform `mir-android2-platform` at `72f96d2`;
- qtmir `418ba723`;
- Qt 5.15 for Lomiri and most apps.

So most fixes below fit any 24.04-2.x device as they are. The list was written on 2026-12-12. The upstream states were read on that day.

Each entry gives:
- **Symptom:** what a user sees.
- **Who:** which devices have the bug.
- **Check:** how to tell whether your device has it.
- **Fix:** where the patch or file is.
- **Upstream:** whether it has been offered upstream or merged.

Paths starting with `giuliac-ut:` or `stone-ut:` are in those repositories.

## How to apply a fix without breaking updates

Most fixes are rebuilt Ubuntu Touch libraries or programs. Both ports cross-build them in Docker against the UBports 24.04-2.x archive, with the same patches and build flags as the package. Each component's `build.sh` lives in `tools/<component>/` and is reproducible: two builds give the same SHA-256.

Install a rebuilt file without overwriting the packaged one. An overwritten file is either lost at the next `apt upgrade`, or it breaks dpkg.
- stone-ut does this in `usr/lib/stone/display-setup.sh`:
  - at boot, it **bind-mounts** the rebuilt file over the packaged path;
  - it does this only if the packaged file has the SHA-256 the patch was made for, so after a package update the stock file is used and the journal says why;
  - an apt hook (`etc/apt/apt.conf.d/99stone-update-fixups`) unmounts the copies around dpkg.
- giuliac-ut builds its own images: `tools/build-rootfs.sh` checks the packaged file's SHA-256, then puts the rebuilt file in place.

Two rules for a live test:
- **Copy the file somewhere that is not `noexec`.** `/run` is `noexec`, and a library bind-mounted from it fails with "failed to map segment".
- **Stop the program before you swap it.** A library still in use stays "busy" for `umount`; stone-ut's test scripts stop lightdm first, then use `umount -l`.

The prebuilt binaries in both repositories can be reused on another device only if your packaged file has the same SHA-256. The SHA-256 a patch expects is in each build script and in `SOURCES.md` / `NOTICE.md`. Otherwise, run the build script: it fetches the source at the commit the package was built from.

## Summary

| # | Fix | Who | Upstream (2026-12-12) |
| --- | --- | --- | --- |
| 1 | Lomiri flashes to the wallpaper, then crashes, with Wine games | every device | qtmir !192, draft |
| 2 | 120 Hz panels stuck at 60 fps (the present-fence wait) | Qualcomm composers, at least on video-mode panels | mir-android2-platform !21, ready, not merged |
| 3 | Qt 5 apps animate at double speed at 120 Hz | every device with a panel faster than 60 Hz | not offered |
| 4 | Changing the refresh rate without restarting the display | every device whose composer can switch modes | not offered (design to discuss) |
| 5 | Screen capture fails after 30 to 60 sessions | every device that records the screen | not offered |
| 6 | adbd segfaults after `adb push`; adb, MTP and USB networking lost after an unplug | every device | adbd !12 (draft), !13 (draft); usb-moded !28 (draft) |
| 7 | `adb shell 'command'` and ssh with a command: libhybris programs fail | every Halium device | not offered |
| 8 | Lomiri aborts when a window that minimized itself is activated | every device (X11 and SDL games) | qtmir !193, draft |
| 9 | An X11 game's fullscreen undone right after it starts | every device | not offered |
| 10 | Mir writes a log line on every frame of every Wine game | every device | not offered |
| 11 | Calls without audio after the call handler crashed | every device | not offered |
| 12 | MMS sent over Wi-Fi after Wi-Fi was switched off and on | every device with MMS | not offered |
| 13 | Wi-Fi dropped at every suspend | devices whose Wi-Fi supports Wake-on-WLAN | not offered |
| 14 | Bluetooth music too quiet | every device | not offered |
| 15 | Ringback tone stays on after the call is answered | Qualcomm AIDL radio | ofono-binder-plugin-ext-qti !30, draft |
| 16 | Playback breaks up while a program records | devices on pulseaudio-modules-droid | pulseaudio-modules-droid #147, draft |
| 17 | The Bluetooth switch cuts the chip's power | devices on bluebinder with rfkill | ayatana-indicator-bluetooth #63, draft |
| 18 | NFC tags not read | NXP controllers | libncicore #46 **merged** (not released yet); nfcd-binder-plugin #22, draft |
| 19 | Kernel: NTSync for Wine | 5.4 and 6.1 kernels | not offered |
| 20 | Kernel 6.1: MTP, Bluetooth reconnect, Bluetooth call audio | GKI 6.1 ports | kernel-android-common !13, !14, !15, drafts |
| 21 | Kernel 5.4: wideband Bluetooth calls, AppArmor | 5.4 ports | docs.ubports.com !723, !724 |
| 22 | The phone never suspends: no libsuspend backend (`CONFIG_PM_AUTOSLEEP` missing) | Halium kernels with wake locks and no autosleep | not reported |
| 23 | Smaller items | see section 23 | various |

**Nothing has been merged into the 24.04-2.x archive yet.** The only merged change is libncicore #46, on its `master` branch.

## 1. Lomiri flashes to the wallpaper, then crashes, with Wine games

- **Symptom:** after a while with a Wine or other Wayland game on screen (about 20 min on stone), the screen flashes to the wallpaper. Then icons break and Lomiri crashes. The journal has "Framebuffer incomplete", and the kernel log has GPU page faults.
- **Who:** every 24.04-2.x device. It shows most with clients that commit many Wayland buffers.
- **Cause:** qtmir's `MirGlBuffer` wrappers had two bugs.
  - They deleted a texture that belongs to Mir's buffer.
  - They re-bound a texture name that Mir's Wayland thread had just deleted. That leaks one driver object per frame and corrupts the driver's texture table.
- **Fix:** two patches to qtmir's QtMir.Application QML plugin (`libqtmirapplicationplugin.so`):
  - `stone-ut:tools/qtmir/qtmir-0001-application-dont-delete-textures-that-belong-to-mir-buffers.patch`
  - `stone-ut:tools/qtmir/qtmir-0002-application-dont-rebind-the-previous-texture.patch`

  The build is `stone-ut:tools/qtmir/build.sh`. It expects the stock plugin `0bca91be…`, and gives `9f37c44d…`.
- **Tested:** 26 min of a Wine game on stone. No flashing, no crash, no GPU fault, Lomiri's memory flat. Notes: `stone-ut:docs/roadmap-release.md`, item 20.
- **Upstream:** [qtmir !192](https://gitlab.com/ubports/development/core/qtmir/-/merge_requests/192), to `main`, draft. A branch for 24.04-2.x is in the fork.

## 2. 120 Hz panels stuck at 60 fps: the present-fence wait

- **Symptom:** the panel runs at 120 Hz, but scrolling looks like 60. Lomiri spends half of each frame blocked in `eglSwapBuffers`.
- **Who:** seen with Qualcomm's composer on stone, whose panel runs in video mode. Not seen on giuliac's command-mode panel.
- **Check:** `/sys/class/drm/sde-crtc-0/measured_fps` while scrolling. Stone's `tools/phone-debug/fps-panel.py` reads it once a second.
- **Cause:** in the system compositor, `RealHwc2Wrapper::set()` (`real_hwc2_wrapper.cpp`) waits for the previous frame's present fence after presenting a frame. The code carries the comment "FIXME: is needed at all?". Each wait costs a whole vsync.
- **Fix:** `stone-ut:tools/upstream/mir-android2-platform-0001-server-dont-block-on-the-previous-frames-present-fence.patch`, built by `stone-ut:tools/upstream/build-mir-android2-platform.sh`.
  - Stone ships it today as a byte patch of the stock `graphics-android2.so.16` (stock `146cf674…`), applied in `display-setup.sh`.
- **A second limit on Adreno:** the GPU governor kept the GPU at a low clock, because each frame is serialized and the GPU looks only about 60 % busy.
  - Setting `/sys/class/kgsl/kgsl-3d0/devfreq/mod_percent` to 200 lets it ramp up by itself.
  - With both fixes, stone got 95–103 fps of 120.
  - Notes: `stone-ut:docs/roadmap-hardware-2.md`, item 11.
- **Upstream:** [mir-android2-platform !21](https://gitlab.com/ubports/development/core/hybris-support/mir-android2-platform/-/merge_requests/21), ready since 2026-11-12, not reviewed.

## 3. Qt 5 apps animate at double speed at 120 Hz

- **Symptom:** on a 120 Hz panel, every app's animations run twice as fast as intended. A QML `frameSwapped` counter in an app counts only half the frames. Qt's log says "Animation Driver: using vsync: 16.67 ms".
- **Who:** every device whose panel is faster than 60 Hz.
- **Cause:** two bugs in qtubuntu's `ubuntumirclient` plugin (`src/ubuntumirclient/qmirclientscreen.*`, unchanged up to `main` `977a4c0`).
  - `QMirClientScreen` stores Mir's refresh rate but does not override `refreshRate()`, so Qt always sees 60.
  - `updateMirOutput()` reads the old values after it writes the new ones, so no change of rate, scale or geometry ever reaches Qt.
- **Fix:** `giuliac-ut:tools/qtubuntu/qtubuntu-0001-QMirClientScreen-report-the-output-s-refresh-rate-to-Qt.patch`.
  - It is made against qtubuntu `b4f0209` (`qtubuntu-android` 0.66).
  - `giuliac-ut:tools/qtubuntu/build.sh` builds the Qt 5 plugin and the Qt 6 one, which has the same source.
  - Install path: `/usr/lib/aarch64-linux-gnu/qt5/plugins/platforms/libqpa-ubuntumirclient.so`.
  - Before installing it system-wide, test it on one app with `QT_PLUGIN_PATH`.
- **Tested:** a 2 s rotation measured 360 degrees a second before and 180 after; Qt's step was 8.33 ms. Notes: `giuliac-ut:docs/stage3-display-performance.md`, item 3, "Step 3".
- **Upstream:** not offered yet. It is small and independent of the rest of the refresh-rate work, so it can go first.

## 4. Changing the refresh rate without restarting the display

Stock Ubuntu Touch has no refresh-rate setting. Mir reads the panel's mode once, at start.

**giuliac-ut's version** (a slider in System Settings that switches at once) has five parts. Parts 1–3 are generic; part 4 is a small service per vendor.

1. **Mir follows a live switch:** `giuliac-ut:tools/mir-android2-platform/mir-android2-platform-0001-android-read-the-display-configuration-again-when-the-refresh-rate-changes.patch`.
   - Mir watches the vsync intervals. When 8 in a row agree with each other but not with the configured period, it reads the display configuration again through its hotplug path, at most every 2 s.
   - The system compositor, Lomiri and apps then get the new rate. Running Qt 5 apps follow through Qt's own timer fallback.
2. **A switch reaches a still screen:** `…-0002-android-answer-the-composer-s-refresh-request-with-a-redraw.patch`, which builds on 0001.
   - The composer applies a new mode only at its next commit, so it asks its client for a frame (`onRefresh`). Mir ignored that request; the patch makes Mir compose a frame.
   - It does not answer requests within 1.5 s of a display power change. Without that guard, a compositor restart at a wake could hang and leave the screen black.
   - Without a service that switches modes, this patch does nothing useful.
3. **Apps get the rate:** fix 3 above (qtubuntu).
4. **A system service around the vendor's display configuration service:** `giuliac-ut:overlay/system/usr/libexec/giuliac/display-config.py`.
   - It runs as root and uses python3-gbinder. On the system bus it is `io.giuliac.Display1`, with properties `RefreshRates` and `RefreshRate` and a method `SetRefreshRate(u)`.
   - It sets the mode, asks for a screen refresh, and keeps the choice across boots. Its D-Bus policy is `io.giuliac.Display1.conf`.
   - giuliac's backend is Qualcomm's AIDL `vendor.qti.hardware.display.config.IDisplayConfig` V11: transactions 4–7 and `refreshScreen` 11.
   - On HIDL vendors, `vendor.display.config@2.0::IDisplayConfig` does the same through `perform()` ops 3–6 and 10. `stone-ut:usr/lib/stone/display-mode.py` is a working client for it.
   - Other composers need their own backend. Only the D-Bus interface is shared.
5. **The slider:** `giuliac-ut:patches/lomiri-system-settings/0001-Brightness-refresh-rate-slider.patch`. It adds a `Loader` to the Brightness page for `giuliac-ut:overlay/system/usr/share/giuliac/settings/RefreshRate.qml` and `refresh_rate.py`.
   - The section stays hidden when the service does not answer.

Two optional pieces apply the same idea to Qt 6 apps and web views:
- **Morph's Qt 6 plugin:** qtubuntu 0001 built for Qt 6.
- **Web views in Chromium (Qt WebEngine):** `giuliac-ut:tools/qtwebengine/qtwebengine-0001-Run-Chromium-s-frame-timer-at-the-screen-s-refresh-rate.patch`, made against 6.11.2. UBports has since moved to 6.11.3, so check that it still applies.

**Upstream:** not offered. The Mir patches and the slider need a vendor-neutral service behind them. giuliac-ut's sharing notes (`docs/stage7-sharing.md`) list this as a design to discuss with UBports first.

**Stone's older version** saves the choice and restarts lightdm (`stone-refresh-rate`, the Brightness page section). It needs none of the patches above, but open apps close at each switch.

**On a video-mode panel, check the panel's own rate command.** Stone's Samsung panel needed `stone-ut:kernel/patches/0008-dsi-send-refresh-rate-command-on-first-frame.patch`. Without it, a boot straight into 60 Hz flickers. The patch is in Xiaomi's sm6375 display driver, also in crDroid 16.0, and was reported as [moonstone#4](https://github.com/xiaomi-sm6375-devs/android_kernel_xiaomi_moonstone/issues/4).

## 5. Screen capture fails after 30 to 60 sessions

- **Symptom:** each screen recording or screenshot session through `mirscreencast` leaks system compositor GPU memory, about 14 MB a session on giuliac. After 30 to 60 sessions every capture fails with `EGL_BAD_ALLOC`.
- **Who:** every device using Mir's Android platform.
- **Fix:** two patches.
  - `giuliac-ut:tools/mir-android2-platform/mir-android2-platform-0003-android-keep-one-eglimage-per-buffer-and-display-not-per-context.patch`: `mga::Buffer` keyed its EGLImages by display and context, so each capture's new GL context added one image per long-lived buffer.
  - `giuliac-ut:tools/mir1/mir1-0006-compositor-release-a-screencast-sessions-gl-context-after-each-capture.patch`: Mir, in `libmir1server.so.53`, kept each session's GL context.
- **Tested:** the compositor's EGLImage memory stayed the same to the byte over 69 sessions. Notes: `giuliac-ut:docs/utcapture-port-items.md`, C1.
- **Upstream:** not offered.
- **Combining patches:** the four `mir-android2-platform` patches (fix 2, fix 4's 0001 and 0002, and this 0003) apply together on `72f96d2` without conflicts (checked 2026-12-12).
- **Not fixed by these:** `mga::Buffer::tex_bind()` keeps one GL texture per buffer and never deletes it, which leaks one texture per destroyed Android buffer (`stone-ut:docs/roadmap-release.md`, item 20). Not reported yet.

## 6. adbd crashes after `adb push`, and adb, MTP and USB networking are lost after an unplug

- **Symptom 1:** `adbd.service` dies with `SIGSEGV` about a second after an `adb push` or `adb pull`, especially a directory push or several pushes in a row. USB comes back about 40 s to 1 min later.
- **Symptom 2:** after an unplug, or after the computer resets the device, adbd logs `FUNCTIONFS_DISABLE` and never re-arms. adb stays gone until the USB mode is changed.
- **Who:** every 24.04-2.x device.
- **Cause and fix:**
  - **Symptom 1:** UBports' `0020-services-Run-file-sync-operations-in-a-fork-with-PAM.patch` frees the PAM handle and then uses it. The fix is `giuliac-ut:tools/adbd/adbd-0001-services-keep-the-sync-services-pam-handle-until-its-session-is-closed.patch`.
  - **Symptom 2:** glibc 2.34 and later return 0 from `pthread_kill()` for a thread that has exited, so `StopWorker()` waits forever. The fix is `…/adbd-0002-daemon-usb-dont-wait-forever-for-a-usb-worker-thread-that-has-exited.patch`.
  - Both are made against adbd `1:14.0.0+r45-0ubports1+0~20260505122413.7+ubports24.04.2~1.gbp6391ff`, stock `/usr/bin/adbd` `794973fa…`. The built binary is `giuliac-ut:overlay/system/usr/bin/adbd`, `6ecb71f9…`.
- **0002 needs a partner:** with it alone, the kernel unbinds the whole gadget at each unplug and nothing binds it again, so MTP and USB networking go too. Something must bind the gadget again:
  - giuliac-ut's watcher, `giuliac-ut:overlay/system/usr/libexec/giuliac/usb-recheck.py` (only its UDC part is generic; change the UDC name for your device), or
  - usb-moded with [usb-moded !28](https://gitlab.com/ubports/development/core/packaging/usb-moded/-/merge_requests/28).
  - 0001 can be used alone.
- **Notes:** `giuliac-ut:docs/stage4-hardware.md`, item 19.
- **On stone** (`stone-ut:docs/roadmap-release.md`, item 21), with `stone-ut:usr/lib/stone/usb-gadget-rebind.py` as the binder:
  - **Pulling the cable:** usb-moded leaves the mode at once and restarts adbd, so 0002 is not involved. It matters when **the computer resets the device with the cable in**. `usbreset` on the computer shows it: the packaged adbd stays dead until a replug, while the fixed one re-arms in under a second.
  - **The computer's adb server:** after such a reset, a running adb server does not list the phone again by itself (no hotplug event); a fresh one does.
  - **Don't use `soft_connect` as the test:** writing `disconnect` to `/sys/class/udc/*/soft_connect` reset the phone on this 5.4 kernel with Qualcomm's dwc3 driver.
- **Testing 0001:** the crash itself does not come on demand. Count the PAM session lines instead: with the bug, a push's session is opened but never closed.
- **Upstream:**
  - [adbd !12](https://gitlab.com/ubports/development/core/packaging/adbd/-/merge_requests/12) (0001): draft;
  - [adbd !13](https://gitlab.com/ubports/development/core/packaging/adbd/-/merge_requests/13) (0002): draft, waiting for usb-moded !28;
  - usb-moded !28: draft.
- **Related, stone-ut:** at boot, the computer probes MTP before `mtp-server` runs, resets the device, and breaks adb. Separately, a computer that connects while the phone is locked never sees its storage. `stone-ut:usr/lib/stone/usb-mtp-reconnect.py` does a software replug in both cases (`stone-ut:docs/roadmap-release.md`, item 2).

## 7. `adb shell 'command'` and ssh with a command: libhybris programs fail

- **Symptom:** a libhybris program started with `adb shell 'command'` or `ssh phone command` fails with "cannot allocate memory in static TLS block". The same program works from an interactive shell.
- **Who:** every Halium device.
- **Cause:** lxc-android-config sets `GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096` for login shells and for systemd's managers. A PAM session without a login shell reads only `/etc/environment`.
- **Fix:** `giuliac-ut:patches/environment/0001-environment-static-TLS-for-libhybris-in-every-PAM-session.patch`, one line in `/etc/environment` (no package owns that file):

  ```
  GLIBC_TUNABLES="glibc.rtld.optional_static_tls=4096"
  ```

- **Upstream:** not offered. It needs a home that can ship it, such as a `pam_env` line in adbd's PAM files.

## 8. Lomiri aborts when a window that minimized itself is activated

- **Symptom:** an X11 game minimizes itself when it loses focus (SDL does this by default). Lomiri aborts on `ASSERT: "extraInfo->previousState != Mir::MinimizedState"` when the window is brought back. Every app closes.
- **Who:** every device.
- **Fix:** `giuliac-ut:tools/qtmir/qtmir-0003-mirserver-dont-abort-when-a-window-that-minimized-itself-is-activated.patch`, in qtmir's server library `libqt5mir1server.so.1`. To reproduce: `giuliac-ut:tools/phone-debug/x11-iconify-test.py`.
- **Upstream:** [qtmir !193](https://gitlab.com/ubports/development/core/qtmir/-/merge_requests/193), draft. It applies to both `main` and 24.04-2.x.

## 9. An X11 game's fullscreen undone right after it starts

- **Symptom:** a game asks for fullscreen right after mapping its window, but comes up under the top bar, about four times in five. With a game that keeps drawing at the full size, this also causes GPU write faults.
- **Who:** every device.
- **Fix:** two patches, both needed.
  - `giuliac-ut:tools/mir1/mir1-0004-frontend_xwayland-keep-the-state-an-x11-client-asks-for-while-its-window-is-mapped.patch`: Mir wrote an old copy of the state back over the request.
  - `giuliac-ut:tools/qtmir/qtmir-0005-mirserver-dont-let-the-shells-first-state-undo-a-clients-own-fullscreen.patch`: Lomiri applied the app's saved state over the request.
  - Notes: `giuliac-ut:docs/stage3-display-performance.md`, "P14".
- **Upstream:** not offered.
- **Note on giuliac's prebuilt libraries:** giuliac's `libmir1server.so.53` and `libqt5mir1server.so.1` also carry its X11-on-the-GPU work (`mir1-0002`, 0003, 0005 and `qtmir-0004`), and they only work as a pair. To take only fixes 5, 8, 9 and 10, use stone-ut's builds:
- `stone-ut:tools/mir1/`: giuliac-ut's 0001 and 0006, plus 0004 rebased as `mir1-0002`;
- `stone-ut:tools/qtmir/`: giuliac-ut's 0003, plus 0005 rebased as `qtmir-0004`.

giuliac-ut's 0004 and 0005 do not apply without its X11 patches (`mir1` 0002 and 0003, `qtmir` 0004). Stone's rebased versions don't need them and are tested on stone (`stone-ut:docs/roadmap-release.md`, item 21, "Item 5"). With the packaged Mir, a window that set fullscreen before mapping (SDL2's way) came up under the top bar every time; with the fix it stays fullscreen.

## 10. Mir writes a log line on every frame of every Wine game

- **Symptom:** while a game runs, Lomiri's journal gets "TODO: wl_subsurface.visiblity not implemented" once per frame, 3600 lines a minute at 60 fps.
- **Who:** every device running a client that draws into a Wayland subsurface (Wine's Wayland driver does).
- **Fix:** `giuliac-ut:tools/mir1/mir1-0001-frontend_wayland-dont-log-a-warning-on-every-subsurface-buffer.patch`, which removes one line from Mir 1.8.3. Upstream Mir 2 removed the function entirely.
- **Upstream:** not offered.

## 11. Calls without audio after the call handler crashed

- **Symptom:** after `lomiri-telephony-service-handler` crashes (seen once: a libpulse assertion when the earbuds went back to music after a call), later calls have only the ringback tone until a reboot.
- **Who:** every device.
- **Cause:** D-Bus starts a new handler, but Mission Control no longer hands it the calls.
- **Fix:** `giuliac-ut:overlay/system/usr/lib/systemd/user/lomiri-telephony-service-handler.service.d/zz-giuliac-recover.conf`. When the handler ends with anything but success, it restarts `telepathy-mission-control-5`.
- **Upstream:** not offered.

## 12. MMS sent over Wi-Fi after Wi-Fi was switched off and on

- **Symptom:** MMS fails while Wi-Fi is on.
- **Who:** every device with a carrier that needs the MMS APN on mobile data.
- **Cause:** Ubuntu Touch's MMS daemon sends through the default route, which is Wi-Fi when Wi-Fi is up.
- **Fix:** `stone-ut:usr/lib/stone/mms-route.py` adds host routes for the MMS proxy and MMSC through the cellular interface.
- **giuliac's copy** (`giuliac-ut:overlay/system/usr/libexec/giuliac/mms-route.py`) adds three things:
  - a new check when NetworkManager's state changes;
  - a check every 15 s that puts back routes NetworkManager removed (switching Wi-Fi off and on removes them);
  - a dotfile temporary file, so dnsmasq does not log a load failure at every boot.
- **Upstream:** not offered. It belongs in nuntium or its packaging.

## 13. Wi-Fi dropped at every suspend

- **Symptom:** Wi-Fi disconnects each time the phone sleeps.
- **Who:** devices whose Wi-Fi supports Wake-on-WLAN.
- **Cause:** with no Wake-on-WLAN trigger, cfg80211 disconnects at suspend. The vendor's `wowlan_triggers` in `wpa_supplicant_overlay.conf` are not used by NetworkManager.
- **Check:** `iw phy phy0 wowlan show`, and Wi-Fi's state after a suspend.
- **Fix:** `giuliac-ut:overlay/system/usr/lib/NetworkManager/conf.d/zz-giuliac-wake-on-wlan.conf`, which sets `wifi.wake-on-wlan=8` (magic packet). Notes: `giuliac-ut:docs/stage4-hardware.md`, item 11.
- **Upstream:** not offered.

## 14. Bluetooth music too quiet

- **Symptom:** music on Bluetooth earbuds stays quiet at full volume.
- **Who:** every device; it depends on the earbuds.
- **Cause:** the earbuds' own volume (AVRCP absolute volume) stayed low; PulseAudio's volume only scales the stream.
- **Fix:** `stone-ut:usr/lib/stone/bt-volume.py`, a user service (`stone-bt-volume.service`) that keeps the earbuds' own volume up. Notes: `stone-ut:docs/roadmap-hardware-2.md`, "Quiet music". giuliac-ut has the same as `bt-volume.py`.
- **Upstream:** not offered.

## 15. Ringback tone stays on after the call is answered

- **Who:** Qualcomm AIDL radio (`ofono-binder-plugin-ext-qti`). The HIDL interface uses a bool and is not affected.
- **Fix:** `giuliac-ut:patches/ofono-binder-plugin-ext-qti/0001-qti_radio_ext_aidl-ringback-tone-START-is-2-STOP-is-1.patch`, 8 lines: QTI's tone START is 2 and STOP is 1.
- **Upstream:** [!30](https://gitlab.com/ubports/development/core/hybris-support/ofono-binder-plugin-ext-qti/-/merge_requests/30), draft.

## 16. Playback breaks up while a program records

- **Symptom:** a program that plays and records at the same time (a game with voice chat, a call app) gets broken-up sound.
- **Who:** devices using `pulseaudio-modules-droid`. stone-ut uses ALSA's UCM and is not affected.
- **Cause:** the droid source's IO thread waited in the audio HAL's reads, so each record latency query held PulseAudio's main thread for up to 20 ms.
- **Fix:** `giuliac-ut:tools/pulseaudio-modules-droid/pulseaudio-modules-droid-0001-droid-source-read-the-HAL-in-a-thread-of-its-own.patch`. It reads the HAL in a thread of its own.
- **Upstream:** [mer-hybris/pulseaudio-modules-droid #147](https://github.com/mer-hybris/pulseaudio-modules-droid/pull/147), draft.

## 17. The Bluetooth switch cuts the chip's power

- **Symptom:** after Bluetooth is switched off and on in the indicator (or flight mode is used), Bluetooth fails until a reboot. The chip comes back powered but without its firmware, and the vendor's HAL dies.
- **Who:** bluebinder devices where an rfkill block powers the chip down.
- **Fix:**
  - `giuliac-ut:tools/ayatana-indicator-bluetooth/ayatana-indicator-bluetooth-0001-bluez-fall-back-to-BlueZ-s-Powered-when-dev-rfkill-cannot-be-opened.patch`: the indicator falls back to BlueZ's `Powered` when `/dev/rfkill` cannot be opened;
  - `giuliac-ut:overlay/system/usr/lib/udev/rules.d/72-giuliac-rfkill.rules` and `86-giuliac-rfkill.rules`;
  - `giuliac-ut:overlay/system/usr/libexec/giuliac/bt-power-watch.py`;
  - notes: `giuliac-ut:docs/stage4-hardware.md`, items 2 and 14.
- **stone-ut's version:** `stone-ut:kernel/patches/0010-bluetooth-disconnect-links-before-rfkill-close.patch` and `usr/lib/stone/bt-autoconnect.py` (`stone-ut:docs/roadmap-release.md`, item 13).
- **Upstream:** [AyatanaIndicators/ayatana-indicator-bluetooth #63](https://github.com/AyatanaIndicators/ayatana-indicator-bluetooth/pull/63), draft.

## 18. NFC tags not read with NXP controllers

- **Fix:** `giuliac-ut:tools/libncicore/libncicore-0001-Poll-passively-only-in-reader-writer-mode.patch` and `giuliac-ut:tools/nfcd-binder-plugin/nfcd-binder-plugin-0001-Report-power-on-after-coreInitialized-and-prediscover.patch`. The two need each other.
- **Upstream:** [libncicore #46](https://github.com/mer-hybris/libncicore/pull/46) **merged 2026-12-09**, not in a release yet (newest tag 1.2.0); [nfcd-binder-plugin #22](https://github.com/mer-hybris/nfcd-binder-plugin/pull/22), draft.

## 19. Kernel: NTSync for Wine

`/dev/ntsync` (Linux 6.14) lets Wine wait on Windows events, mutexes and semaphores in the kernel instead of asking wineserver. On a 32-bit game measured with fsync, a similar mechanism, wineserver went from 21–26 % of a core to 1 %.
- **Kernel 6.1:** upstream's v6.18 driver plus fix `61611481f7b5` (`giuliac-ut:kernel/ntsync/0001-ntsync-reject-wait-ioctls-with-zero-owner.patch`), built as a module: `giuliac-ut:kernel/ntsync/`, `giuliac-ut:tools/build-ntsync.sh`.
- **Kernel 5.4:** the same driver with `stone-ut:kernel/ntsync/0001-ntsync-build-on-linux-5.4.patch`, built as a module and loaded by `stone-ntsync.service`. Notes: `stone-ut:docs/roadmap-release.md`, item 19.
- **Loading:** load the module at boot from a unit that marks the attempt, so a crash during loading switches it off at the next boot instead of looping. A GKI backport that loaded early in boot ended in a boot loop on another device.
- **Upstream:** not offered.

## 20. Kernel 6.1: MTP, Bluetooth reconnect, Bluetooth call audio

For ports on UBports' shared GKI tree (`kernel-android-common`, `android14-6.1-halium`) or a vendor 6.1 kernel:

| Fix | giuliac-ut | Upstream |
| --- | --- | --- |
| MTP: Qualcomm's `f_mtp` ported to 6.1 (every GKI port lacks it) | `kernel/mtp/`, `tools/build-mtp.sh` | [!13](https://gitlab.com/ubports/porting/community-ports/android12/generic/kernel-android-common/-/merge_requests/13), draft |
| Bonded controllers and earbuds dropped 5 s after reconnecting (the encryption key size) | `kernel/bluetooth/0001-Bluetooth-hci_event-Fix-not-using-key-encryption-size-when-its-known.patch` | [!14](https://gitlab.com/ubports/porting/community-ports/android12/generic/kernel-android-common/-/merge_requests/14), draft |
| Bluetooth call audio through the vendor HAL (legacy SCO setup in `hci_vhci`) | `kernel/vhci/0001-Bluetooth-hci_vhci-legacy-SCO-setup-option.patch` | [!15](https://gitlab.com/ubports/porting/community-ports/android12/generic/kernel-android-common/-/merge_requests/15), draft |
| Deep sleep with Bluetooth on (no HCI commands at suspend) | `kernel/vhci/0002-Bluetooth-hci_vhci-leave-the-controller-alone-at-suspend.patch` | the same quirk is in !10 (another author; giuliac's test report is posted there) and !12 |

Kernel 5.4 does not have the 5 s drop.

## 21. Kernel 5.4: wideband Bluetooth calls, AppArmor

- **mSBC (wideband) Bluetooth calls** on kernels before 5.14, with SCO over PCM: `stone-ut:kernel/patches/0009-bluetooth-msbc-sco-offload-via-enhanced-setup.patch`. It is documented for porters in [docs.ubports.com !724](https://gitlab.com/ubports/docs/docs.ubports.com/-/merge_requests/724). A reviewer has asked a question there that is not answered yet.
- **AppArmor on 5.4:** the four commits in order, plus a build fix for newer 5.4 stable kernels: `stone-ut:kernel/patches/0011` to `0015`, documented in [docs.ubports.com !723](https://gitlab.com/ubports/docs/docs.ubports.com/-/merge_requests/723).
- **Binder without a security context when the LSM has none:** `stone-ut:kernel/patches/0002`. UBports' GKI tree already has the same change.

## 22. The phone never suspends: no libsuspend backend

- **Symptom:** with the screen off and the cable out, the phone never suspends. `/sys/power/suspend_stats/success` and `fail` both stay at 0: suspend isn't failing, it is never attempted. repowerd's log at start says "Failed to create LibsuspendSystemPowerControl: Failed to initialize libsuspend", then "Trying LogindSystemPowerControl".
- **Who:** Halium kernels with `CONFIG_PM_WAKELOCKS=y` and without `CONFIG_PM_AUTOSLEEP` (`/sys/power/wake_lock` exists, `/sys/power/autosleep` doesn't), unless something on the Android side suspends instead. Many vendor 5.4 trees and UBports' GKI defconfig are configured like this.
- **Cause:**
  - libsuspend (`repowerd:src/adapters/libsuspend/libsuspend.c`) tries earlysuspend, then autosleep (needs `/sys/power/autosleep`), then legacy (needs `/sys/power/wake_lock` to be absent). With wake locks and no autosleep, none fits.
  - repowerd's fallback, `LogindSystemPowerControl`, has an empty `allow_automatic_suspend()`, so it never asks for a suspend. Its `idle` inhibitor also blocks logind's own idle action.
- **Check:** `ls /sys/power/autosleep`; repowerd's start-up lines; `suspend_stats` after a few minutes unplugged with the screen off. Measure time asleep as `CLOCK_BOOTTIME` minus `CLOCK_MONOTONIC`: `stone-ut:tools/phone-debug/stone-suspend-test.sh` does it as phablet, with the wakeup sources. The journal can't show it, because lxc-android-config's journald doesn't read the kernel log.
- **Fix:** `CONFIG_PM_AUTOSLEEP=y` in the kernel. On stone's 5.4 it changed no exported symbol (`Module.symvers` byte-identical), so the vendor modules were unaffected. With it, repowerd uses libsuspend's autosleep backend.
- **Also needed once the phone suspends:** a Wake-on-WLAN trigger (fix 13), or Wi-Fi drops at every suspend.
- **Tested:** stone was asleep 83% of 11 minutes unplugged (212 suspends; before: 0 s). Incoming calls, alarms, music with the screen off and charging all work while it sleeps. A connected Bluetooth keyboard lowered it to 46%, through the chip's UART.
- **Notes:** `stone-ut:docs/roadmap-release.md`, item 21, "The suspend test".
- **Upstream:** not reported. The empty logind backend could be raised with repowerd, and the kernel option belongs in a port's own config.

## 23. Smaller items

| Fix | Who | Where |
| --- | --- | --- |
| Port names: telephony-service finds no earpiece or speaker on devices with UCM call audio | UCM (ALSA) audio | binary patch `stone-ut:tools/patch-telephony-ports.py`; [lomiri-telephony-service #76](https://gitlab.com/ubports/development/core/lomiri-telephony-service/-/work_items/76) proposes a match by port type |
| MVNO APNs matched by GID1 or IMSI are skipped on ofono-sailfish | MVNO SIMs | `tools/apndb-prefer-mvno.py` (both ports, tied to one SIM); [ofono-apndb-plugin #2](https://gitlab.com/ubports/development/core/ofono-apndb-plugin/-/work_items/2) |
| `logrotate.service` fails every day (no syslog daemon on 24.04) | every device | [lxc-android-config !217](https://gitlab.com/ubports/development/core/hybris-support/lxc-android-config/-/merge_requests/217); the maintainers suggest dropping the file instead, and wait for an answer |
| Every Wi-Fi network listed twice (a second `wlan1` interface managed too) | Qualcomm Wi-Fi with two interfaces | `stone-ut:…/NetworkManager/conf.d/stone-wlan1-unmanaged.conf` |
| logcat reads back empty | Halium 14 vendors with this logd | `stone-ut:usr/lib/stone/logd-watchdog.py`, `stone-ut:usr/bin/logcat` (release item 15) |
| The start of every boot is missing from the journal (the clock set back to 1970) | devices whose RTC or time daemon starts at 1970 | `stone-ut:usr/lib/stone/clock-guard.py` (release item 14); giuliac-ut instead runs the vendor's `time_daemon` without `SYS_TIME` |
| The A/B slot not marked successful | A/B devices whose bootloader counts retries | `giuliac-ut:overlay/system/usr/libexec/giuliac/mark-boot-successful` with `giuliac-boot-successful.service` |
| `console-setup.service` fails at every boot (read-only `/etc`) | every device | `giuliac-ut:overlay/system/…/console-setup.service.d/zz-giuliac-read-only-etc.conf` |
| "Unsupported config key lxc.seccomp" at every `lxc-attach` | every Halium device that attaches to the container | add `--elevated-privileges=LSM` (`giuliac-ut` commit `0346e9e`) |
| Game controllers' raw HID nodes for the user (Steam Input, SDL) | every device | `giuliac-ut:overlay/system/usr/lib/udev/rules.d/70-giuliac-gamepad-hidraw.rules` |
| A CPU floor (`cpu.uclamp.min`) in a user's own cgroups | kernels with `CONFIG_UCLAMP_TASK_GROUP` | `giuliac-ut:overlay/system/usr/lib/systemd/system/user@.service.d/zz-giuliac-uclamp.conf` |
| 60 fps video recording | cameras whose HAL offers 60 fps | `giuliac-ut:patches/camera-app/0001-Video-frame-rate-option-30-or-60-fps.patch`, `giuliac-ut:tools/qtubuntu-camera/qtubuntu-camera-0001-Offer-60-fps-for-video-recording.patch` |
| Fingerprint unlock with the screen off, with haptics | devices with an always-on fingerprint sensor | `giuliac-ut:patches/lomiri/0001-Greeter-fingerprint-with-the-screen-off-and-haptic-feedback.patch` |
| Battery time estimates wrong for chargers reporting other units | some chargers (OnePlus) | `giuliac-ut:tools/upower/upower-0001-Let-udev-properties-declare-odd-charge_now-and-current_now.patch` |
| python-gbinder: signed integers, null objects, registration callback, handler lifetimes | anyone writing binder services in Python | [waydroid/gbinder-python #24](https://github.com/waydroid/gbinder-python/pull/24), ready for review |
| GNSS assistance (XTRA) certificates and network state | Qualcomm GNSS | `giuliac-ut:overlay/system/usr/libexec/giuliac/gnss-cacert.py`; `gnss-netstate.py` (both ports) |
| The A/B slot hard-coded in the port's own scripts | ports with their own init | `stone-ut` commit `2fb17ef` |

giuliac-ut's own inventory, with the X11-on-the-GPU work and the Qualcomm Halium 16 helpers not listed here, is in `giuliac-ut:docs/stage7-sharing.md` and `docs/stage8-waydroid.md` ("W8").
