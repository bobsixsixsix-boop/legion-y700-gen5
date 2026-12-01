# kernel-y28 (`7.3.0-tb323fu-t52-y28`)

Incremental build on top of `y27` adding native Novatek TDDI LPWG Double-Tap-to-Wake (DT2W).

## Patches over `y27`

1. `1070-drm-panel-novatek-nt36523-keep-baldur-TDDI-alive-for-DT2W.patch`
   - Exports `nt36523_set_gesture_wake(bool)` from built-in `panel-novatek-nt36523.c`.
   - When enabled on `baldur_csot_desc`, `nt36523_unprepare()` skips asserting `reset_gpio` and keeps `vddio` balanced via `pinfo->kept_awake`.
   - On next `nt36523_prepare()`, runs full `nt36523_reset()` + DSI init + DSC PPS so wake-up display/touch state is clean.
   - When disabled (`dt2w=0`), `nt36523_unprepare()` executes the exact stock `y27` path.
2. `1071-input-nt36536-add-LPWG-double-tap-to-wake-with-sysfs-toggle.patch`
   - Exposes `/sys/bus/spi/devices/spi0.0/dt2w` (`0`/`1`) and module parameter `dt2w_default` (default `true`).
   - On `nvt_ts_suspend()` (called from `panel_unpreparing` before `nt36523_unprepare`), sends `EVENT_MAP_HOST_CMD (0x50) = 0x13`, keeps IRQ active, calls `enable_irq_wake()`, and enables panel keep-awake.
   - In `nvt_ts_work_func()` while asleep (`!bTouchIsAwake && ts->gesture_active`), reads 109-byte gesture packet, unwraps `DATA_PROTOCOL (30)` + `FUNCPAGE_GESTURE (1)`, and on `GESTURE_DOUBLECLICK (15)` (800 ms debounce) emits `KEY_F24` on dedicated `NVTWakeup` input device.
   - Why `KEY_F24` on a separate `NVTWakeup` device: KWin 6.6 `DpmsInputEventFilter::keyboardKey()` explicitly ignores `Qt::Key_WakeUp` (`KEY_WAKEUP=143`); `KEY_F24` wakes KWin DPMS cleanly, is a no-op when awake, keeps `NVTCapacitiveTouchScreen` pure `touch`, and does not trigger `ID_INPUT_KEYBOARD`.
   - On `nvt_ts_resume()`, pauses IRQ outside `ts->lock` before firmware reload to avoid deadlock/SPI race.

## Userspace integration

- `linux/display/dt2w/` -> `/usr/local/bin/y700-dt2w [status|on|off|toggle|apply]`, `/etc/udev/rules.d/90-y700-dt2w.rules`, `/etc/sudoers.d/y700-dt2w`, `/etc/y700-dt2w.conf`.
- `linux/controlpanel/y700-control-center/` -> 「双击亮屏」 `WideTile` toggle in `colATop`.
