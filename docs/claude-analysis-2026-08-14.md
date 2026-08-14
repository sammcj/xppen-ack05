# ACK05 Vendor Bitmask Mode — Investigation and Port

**Date:** 2026-08-14
**Scope:** Reverse-engineering the ACK05's vendor HID protocol on macOS, confirming it on hardware, and porting it into this driver alongside the existing Bluetooth scancode path.

This is a record of an investigation, not a design spec. It documents what was tried, what was measured, what turned out to be wrong, and what shipped. The protocol tables here are the reference for `Sources/ACK05Core/Device/`.

## 1. Summary

The ACK05 has a **vendor bitmask mode** that reports all eleven buttons, including the dial click, as discrete bits. Sending it one magic packet switches it out of keyboard emulation entirely. Confirmed working on macOS over both USB-C and the 2.4 GHz dongle. Not reachable over Bluetooth.

Before this work the driver was Bluetooth-only, decoded ten buttons from keyboard scancodes, needed a `CGEventTap` to swallow the device's own keystrokes, and treated K11 (the dial click) as unreachable. It now runs both paths and picks by transport.

| Transport | Path | Buttons | Dial click | Suppression needed |
| --- | --- | --- | --- | --- |
| USB cable | vendor bitmask | 11 | yes | no |
| 2.4 GHz dongle | vendor bitmask | 11 | yes | no |
| Bluetooth | keyboard scancode | 10 | no | yes, `CGEventTap` |

Both paths run concurrently. Only the vendor path dispatches while it is attached, so a machine with USB and Bluetooth both live does not double-fire. The keyboard path stays running so its suppressor eats the scancodes emitted before the mode switch lands, and so Bluetooth takes over the moment USB goes away. Transport changes need no restart.

## 2. The protocol

### 2.1 The mode switch

Send this as an Output report to the vendor collection (usage page `0xFF0A`, usage `0x01`):

```
02 b0 04 00 00 00 00 00 00 00
```

The first byte is also the report ID. The device acknowledges with `02 b0 01 00 ...`, echoing the command byte with what looks like a status of 1.

The packet was sniffed from XP-Pen's own Windows driver by the kymars Linux project. `IOHIDDeviceSetReport` accepts it as either an Output or a Feature report. The other collections reject the Output write with `0xe0005000` and accept the Feature write as an apparent no-op.

### 2.2 Frame layout

After the switch, input arrives on the vendor collection as 32-byte frames with report ID `0x02`:

```
02 f0 <k1..k8> <k9,k10,k11> .. .. .. <dial> ...
   ^^ 0xF0 = button frame, 0xF2 = status frame
```

| Byte | Mask | Input |
| --- | --- | --- |
| 1 | `0xF0` | button frame marker |
| 1 | `0xF2` | status frame, never observed in any capture |
| 2 | `0x01` `0x02` `0x04` `0x08` | K1, K2, K3, K4 |
| 2 | `0x10` `0x20` `0x40` `0x80` | K5, K6, K7, K8 |
| 3 | `0x01` `0x02` | K9, K10 |
| 3 | `0x04` | **K11, dial click** |
| 7 | `0x01` `0x02` | dial CW, dial CCW |
| — | all zero | release |

Buttons emit press and release frames. The dial emits pulses with no release.

### 2.3 What the mode switch changes

**The keyboard collection goes silent.** One trailing release frame arrives after the switch, then nothing. Every subsequent press comes from `0xFF0A` only.

That is the important consequence, and its value was demonstrated by accident during the baseline capture. Before the switch the firmware's keystrokes were reaching the terminal: `^O` and `^N` appeared in the output, and K8's `Ctrl+Z` suspended the capture process. After the switch, none of that happens. No suppression, no 50 ms correlation window, no keyboard-layout dependence.

### 2.4 Collections exposed over USB

| Usage page | Usage | Max input report | Role |
| --- | --- | --- | --- |
| `0x01` | `0x06` / `0x02` | 8 | keyboard and mouse, the scancode path |
| `0x0D` | `0x02` | 10 | digitizer |
| `0xFF0A` | `0x01` | 32 | vendor bitmask collection |
| `0xFF00` | `0x01` | 64 | second vendor page, purpose unknown |

Device is VID `0x28BD`, PID `0x0202` on both USB and Bluetooth. The `0x01` collections appear twice over USB and deliver identical reports, so a naive reader sees every press doubled.

### 2.5 The scancode path, for reference

What the firmware emits when it is *not* in bitmask mode. This is what the Bluetooth path decodes.

| Button | Modifier | Scancode | Emulated |
| --- | --- | --- | --- |
| K1 | `0x01` | `0x12` | Ctrl+O |
| K2 | `0x01` | `0x11` | Ctrl+N |
| K3 | `0x00` | `0x3E` | F5 |
| K4 | `0x02` | `0x00` | Shift |
| K5 | `0x01` | `0x00` | Ctrl |
| K6 | `0x04` | `0x00` | Alt |
| K7 | `0x01` | `0x16` | Ctrl+S |
| K8 | `0x01` | `0x1D` | Ctrl+Z |
| K9 | `0x00` | `0x2C` | Space |
| K10 | `0x03` | `0x1D` | Ctrl+Shift+Z |
| Dial CW | `0x01` | `0x57` | Ctrl+Keypad+ |
| Dial CCW | `0x01` | `0x56` | Ctrl+Keypad- |

These are keyboard scancodes interpreted against the host's active layout, which is why on AZERTY K8's undo arrives as `Ctrl+W` and closes the document instead. The bitmask path is immune.

## 3. How it was confirmed

Three throwaway scripts, all in `scripts/`, run against real hardware.

### 3.1 `spike-usb-bitmask.swift`

Captures a baseline, sends the magic packet, captures again, decodes against the known layout and flags any set bit the layout does not explain.

Result: the switch is accepted, the device acknowledges, and all ten known buttons plus both dial directions decode exactly as predicted.

| Frame | Decoded |
| --- | --- |
| `02 f0 01 00 ...` | K1 |
| `02 f0 02 00 ...` | K2 |
| `02 f0 04 00 ...` | K3 |
| `02 f0 08 00 ...` | K4 |
| `02 f0 10 00 ...` | K5 |
| `02 f0 20 00 ...` | K6 |
| `02 f0 40 00 ...` | K7 |
| `02 f0 80 00 ...` | K8 |
| `02 f0 00 01 ...` | K9 |
| `02 f0 00 02 ...` | K10 |
| `02 f0 00 00 00 00 00 01 ...` | dial CW |
| `02 f0 00 00 00 00 00 02 ...` | dial CCW |
| `02 f0 00 00 ...` | release |

Before the switch, the vendor collection produced no traffic whatsoever. So the magic packet **is** required on this hardware; the device does not boot into bitmask mode.

### 3.2 `probe-k11-bitmask.swift`

Isolates the dial click, with K9 as a control so that a null result would be trustworthy rather than ambiguous.

K11 registers cleanly at **byte 3, mask `0x04`**. The control registered 1:1, so the capture was sound. That closes the last unknown: every physical input on the device is accounted for.

One implementation detail found here: K11 produced noticeably more frames than presses, where K9 was one frame per press. Either the dial click repeats while held or it bounces. Harmless for an edge-triggered parser that emits only on set changes, which is what shipped, but a naive per-frame dispatcher would double-fire.

### 3.3 Dongle check

Re-ran the same probe with the 2.4 GHz dongle instead of the cable. Identical behaviour: reaches bitmask mode, reports K11, same bit layout. No code path distinguishes the two, and none is needed.

## 4. Things this investigation got wrong

Recorded because the wrong answers were plausible and cost time.

**K11 does not emit `Ctrl+]`.** An early prediction had it emitting `06 01 30` on the scancode path. That was inferred from David Revoy's report that input-remapper catches K11 as `Ctrl+$` on a French AZERTY layout, mapped back through the US `]` position to HID usage `0x30`. Hardware says otherwise. What K11 actually emits on the scancode path is a bare null report:

```
COL2[up=0x1 u=0x2] id=0x06 len=8 bytes=06 00 00 00 00 00 00 00
COL3[up=0x1 u=0x2] id=0x06 len=8 bytes=06 00 00 00 00 00 00 00
```

No modifier, no scancode, one per press, delivered on two duplicate collections. Revoy's `Ctrl+$` observation remains unexplained; possibly a firmware revision difference, possibly input-remapper surfacing something at a different layer.

This vindicates an approach that had been dismissed earlier in the investigation. Detecting a null report that arrives while no key is currently held really is the only way to see K11 on the scancode path. The state check is what separates "K11 pressed" from "some other key released", since every release is also a null report. It was not implemented here, because bitmask mode makes K11 a real bit and the heuristic unnecessary, but the dismissal was wrong.

**The vendor collection's usage is `0x01`, not `0x02`.** An earlier revision of this document claimed otherwise and asserted that every existing implementation had it wrong. That was a misread of `ioreg` field-block alignment. The probe reports `COL1[up=0xff0a u=0x1]`, and the Linux driver opens `usage_page 0xff0a, usage 0x1`. The existing implementations were correct.

**The original design spec assumed bitmask mode worked over Bluetooth.** `docs/superpowers/specs/2026-04-16-ack05-macos-driver-design.md` §2 states the driver binds to the vendor collection over a BLE pairing. It does not: the collection is not published over BLE at all, which is why the original spike failed and why the driver ended up on the scancode path. The spec's device section is stale in that respect.

## 5. Corroborating evidence

Four independent sources agree on the protocol, which is the main reason to trust it.

**kymars, Rust userland driver for Linux.** The authoritative reference, because it implements the mode switch rather than merely documenting it. Opens `usage_page 0xff0a, usage 0x01`, sends the same ten-byte packet with a comment describing it as sniffed from the official application, reads a 32-byte buffer, and gates the write on bus type: USB sends it, Bluetooth hits `panic!("Bluetooth connection is currently not supported!")`. It decodes ten buttons and never accounts for K11.

**jayphen, a third macOS driver.** The only surveyed macOS implementation reading the vendor collection, and the only source that had K11 at byte 3 mask `0x04` before this investigation confirmed it. Its matching technique is worth noting: match on VID and PID only with no usage-page filter, open every collection, then discriminate on report content with `data.count >= 8, data[1] == 240`. That sidesteps fighting IOKit over vendor-collection matching.

One contradiction inside that repo resolves in favour of its code: its notes claim bit `0x10` is a touch or proximity flag, while its code assigns `0x10` to K5. kymars independently assigns `0x10` to K5. The note is stale.

**libwacom.** Ships a data file matching `usb|28bd|0202`, describing the device as a "Hanvon Ugee Shortcut Remote":

```
[Buttons]
Left=A;B;C;D;E;F;G;H;I;J;K;
EvdevCodes=BTN_SOUTH;BTN_0;BTN_1;BTN_2;BTN_3;BTN_4;BTN_5;BTN_6;BTN_7;BTN_8;BTN_9;
DialNumModes=4
Dial=A
```

Eleven discrete buttons with `BTN_*` codes rather than keyboard scancodes. That is the device in vendor bitmask mode, in production, on another operating system. `Dial=A` identifies K11 as the dial's own button. `DialNumModes=4` is unexplained and may be a host-side convention rather than a device feature.

Positional mapping, libwacom letters against this driver's numbering:

| libwacom | evdev code | Here | Position |
| --- | --- | --- | --- |
| A | BTN_SOUTH | K11 | dial centre |
| B | BTN_0 | K1 | top row left |
| C | BTN_1 | K2 | top row middle |
| D | BTN_2 | K3 | top row right |
| E | BTN_3 | K4 | middle row left |
| F | BTN_4 | K5 | middle row middle |
| G | BTN_5 | K6 | middle row right |
| H | BTN_6 | K7 | tall right |
| I | BTN_7 | K8 | bottom left |
| J | BTN_8 | K9 | bottom wide |
| K | BTN_9 | K10 | bottom right |

**David Revoy's teardown.** A FLOSS-only Linux investigation, CC-BY 4.0, October 2024, updated August 2025. Source of the layout-dependence warning and the hardware detail below. Also published a full `hid-recorder` capture covering the dial and every key, which is a stronger protocol reference than any hand reverse-engineering, though it was not needed in the end.

## 6. Hardware and firmware notes

**Custom firmware is not currently viable.** The MCU is a Nordic nRF52833 (marked `M52833 QIAAA0`). QMK does not support the nRF52 family, and the only toolchain is Nordic's proprietary one. Revoy spent a day on this and found no route in.

**ZMK is the better premise, but blocked on hardware access.** ZMK is built on Zephyr and targets nRF52 natively, so the obstacle Revoy hit does not apply to it. What does apply: you need SWD test points on the PCB, a debug probe, and the stock firmware is very likely locked with APPROTECT. No firmware dump means no way back, so it is a one-way trip on a working device. The one public ZMK repo for the ACK05 is an unmodified module template at a single "Initial commit" with no board definition and no keymap; someone reserved the name.

**Onboard configuration memory is unverified.** The manual claims it and the Windows driver has Save and Import, but Revoy suspects host-side persistence rather than a device feature. Do not build on it.

**Bluetooth does not work at all on Linux for this device.** The BLE-as-HID-keyboard path in this driver is ahead of the Linux state of the art.

## 7. What shipped

New files in `Sources/ACK05Core/Device/`:

- `BitmaskReportParser.swift` — pure, edge-triggered, thirteen bits. Rotation emits `.pulse` with no release; everything else emits `.pressed` / `.released` on set changes, which also absorbs the repeat frames K11 emits while held.
- `VendorInputDevice.swift` — matches the vendor collection by usage page only, sends the mode switch on **every attach** so replug and wake recover by themselves. A failed `SetReport` logs rather than throwing.
- `ACK05InputDevice.swift` — path coordinator. Runs both, gates keyboard events on `!vendorAttached`, throws only if neither path starts.

Supporting changes:

- `Button.dialClick` already existed in the enum and the UI already drew it. It was built speculatively and had never received an event. It now has a default binding of `Shift+F16`.
- `status.json` gained an optional `inputPath` so the UI can show the active transport. Optional so older files still decode.
- Preferences → Advanced displays the active path and says to connect over USB when the dial click is unavailable.
- `InjectedEventMarker` (sentinel `0xAC05` in `.eventSourceUserData`) stamps synthesised events so a binding whose output overlaps its own trigger is not eaten by our own tap. Written for the scancode path before bitmask mode was confirmed, briefly slated for deletion, and kept because the Bluetooth path still needs it.
- 19 new tests in `BitmaskReportParserTests.swift` using frames captured from hardware, plus 4 for the injection marker. Suite went 55 → 78, all passing.

`profileCycleButton` deliberately stays `nil`. Binding it to K11 would silently take the dial click's own binding away, and K11 only reports on two of the three transports.

## 8. Open questions

- **Does bitmask mode survive sleep?** The one question that could still affect the design. Mitigated by re-sending the packet on every attach, but not tested across a sleep cycle.
- **What is in the `0xF2` status frames?** Likely battery. Never observed in any capture, so there is nothing to decode yet.
- **What is the `0xFF00` collection with its 64-byte reports for?**
- **Why does jayphen receive bitmask frames without ever sending the magic packet?** There is no `SetReport` anywhere in that repo. On this hardware the vendor collection is silent until the packet is sent. Possibly a firmware revision difference, possibly their devices retained the mode from a prior run of the official XP-Pen driver.
- **Does `kIOHIDOptionsTypeSeizeDevice` work here?** If seizure succeeds on the Bluetooth path, the firmware's keystrokes never reach the window server and `KeystrokeSuppressor` could be deleted along with its 50 ms correlation race. Roughly twenty lines to spike. This is the most valuable outstanding item.
- **Are there SWD test points on the PCB, and is APPROTECT set?** Decides whether the ZMK route is possible at all.

## 9. Not done

**Multi-key chord sequences.** Bindings such as `Cmd+K` then `Cmd+S`. `KeystrokeAction` posts exactly one key plus flags. Adding an action case taking `[[String]]`, reusing `KeyCodeMap.partition` per step with a short gap between components, plus a row in `BindingEditor`, is roughly 40 lines. The junosuarez driver has this and it is the one feature worth taking from it.

**Gesture support.** Press, double press and long press, distinguished by a suffix on the mapping key with 0.5 s thresholds. jayphen has this; nothing else surveyed does.

**Bluetooth via a custom GATT service.** jayphen reaches the device over BLE through service `FFE0`, notify characteristic `0003`, carrying the same payload as USB. If that works it is a second route to Bluetooth that avoids HID keyboard emulation entirely, which would make all three transports layout-invariant and let the suppressor go. Unverified here.

## 10. Sources

Implementations surveyed:

- junosuarez/xppen-ack05 — <https://github.com/junosuarez/xppen-ack05>, MIT. Scancode path, null-report K11 heuristic, chord sequences.
- kymars — Rust userland driver for Linux. Authoritative for the vendor bitmask protocol.
- jayphen — macOS menu-bar driver reading the vendor collection. Originally `smartfastlabs` Python, rewritten in Swift April 2026. Source of the K11 bit position.
- polyjitter/zmk-keyboard-xp-pen-ack05 — <https://github.com/polyjitter/zmk-keyboard-xp-pen-ack05>. Empty template, no ACK05 content.

References:

- David Revoy, "Configuring the XPPen ACK05 remote with only FLOSS on GNU/Linux" — <https://www.davidrevoy.com/article1047/configuring-the-xppen-ack05-remote-with-only-floss-on-gnulinux-my-investigation-and-workarounds>, CC-BY 4.0
- ACK05 `hid-recorder` capture — <https://gitlab.freedesktop.org/libevdev/udev-hid-bpf/-/issues/32>
- wacom-hid-descriptors — <https://github.com/linuxwacom/wacom-hid-descriptors/issues/415>
- libwacom data file for the ACK05, source of the eleven-button `BTN_*` declaration

## 11. Safety note

Every driver in this class, this one included, holds Accessibility and Input Monitoring and executes whatever shell or AppleScript sits in its config file. Anything that can write that file gets code execution in your session. That is inherent to the category, not a defect. `scripts/install-agent.sh` does `chmod 600` on the config, which is the right default.

None of the surveyed implementations makes network calls, ships telemetry, pulls third-party dependencies, requires `sudo`, or installs a kext. All run as per-user LaunchAgents. All are heavily AI-authored, this one included. Read the diff before granting any of them an event tap.
