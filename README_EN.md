<p align="center"><img src="images/HeySpeaker.png" alt="HeySpeaker" width="104"></p>
<h1 align="center">HeySpeaker</h1>
<p align="center">Native macOS speaker manager for Hi-Fi enthusiasts. Explore audio protocols, sample rates, bit depth and USB-C cable specifications.</p>
<p align="center"><strong><a href="https://github.com/HeySound/HeySpeaker/releases/download/v0.3/HeySpeaker-arm64.dmg">Download HeySpeaker 0.3</a></strong> · Apple Silicon · macOS 26+</p>
<p align="center"><a href="README.md">简体中文</a> · <a href="https://github.com/HeySound/HeySpeaker/releases/tag/v0.3">Release notes</a> · <a href="https://github.com/HeySound/HeySpeaker/releases/tag/v0.2">0.2 archive</a> · <a href="https://github.com/HeySound/HeySpeaker/releases/tag/v0.1-beta.1">0.1 Beta 1 archive</a></p>

<p align="center">
  <img src="images/en-home.png" width="330" align="top" alt="Mac audio outputs and speaker controls">
  <img src="images/en-audioPath-dark.png" width="330" align="top" alt="Audio Path with USB format and cable e-marker">
</p>

## Getting started

Quit any older copy, open the DMG and drag **HeySpeaker** into Applications. Launch it and click the speaker icon in the menu bar. Version 0.3 keeps local preferences from 0.2 and 0.1 Beta 1 and can run alongside [HeyBuds](https://github.com/abaichuan1017/HeyBuds). The app is ad hoc signed and has not been notarized by Apple. macOS may block the first launch. [Apple guidance](https://support.apple.com/en-us/102445)

- **Switch outputs.** Choose a device under Mac audio outputs. Adjust volume and mute where the driver supports them.
- **Choose alerts.** Pin additional outputs as speakers to receive connection, disconnection and volume alerts. Use the “…” menu to customize them.
- **Inspect the signal path.** Open Audio Path from the main panel to see your Mac’s default output. To compare this with the input on a speaker, connect through Speaker controls and open Audio Path there.

## Setup & feedback

1. Open **Setup & feedback** and download [HeySound Helper 1.0](https://github.com/abaichuan1017/HeyBuds/releases/download/v2.0/HeySoundHelper-arm64.dmg). Quit HeySpeaker and any phone controller, then select speakers in Helper.
2. Test Bluetooth audio output and speaker controls separately. Switching inputs may interrupt playback. Save and reopen HeySpeaker. Choose a record under **Setup & feedback** to see the connection, volume, lighting or input checks from that session.
3. Keep the record on your Mac or expand the JSON preview. Click **Send privately** to send it through Cloudflare to the maintainer’s private GitHub repository without signing in. HeySpeaker never submits automatically. If delivery fails, you can retry or export the record.

Reports contain the standard model or generic Bluetooth speaker category, software versions and results. They exclude device nicknames, Bluetooth addresses, serial numbers, timestamps, logs and gear notes. You can export JSON, draft an email or confirm before opening the preview on GitHub. Submitted public issues are visible to everyone. You can also [open a blank issue](https://github.com/HeySound/HeySpeaker/issues/new) without a setup record.

## Reading Audio Path

| Section | Available details |
| --- | --- |
| Mac output | Protocol, sample rate, bit depth, channels, supported driver formats, buffering and device-reported latency |
| Speaker report | Input, firmware and BLE control signal on supported speakers. Some EDIFIER firmware also reports decoder flags and LDAC preferences |
| Mac port cables | Cable type, rated speed, current and possible models when macOS exposes a USB-C e-marker. Keep cable and gear notes for each output |

For example, **PCM · 24 bit · 96 kHz** describes the format reported by the driver. It cannot establish lossless playback, the Bluetooth codec or the actual wireless bitrate. A cable’s speed rating describes data capacity. With a dock, your Mac may only see the upstream cable. [Measurement guide and limitations](AUDIO_PATH.md)

## Experimental speaker controls

Choose your model, click **Find speaker**, allow Bluetooth access and select a device. Control requires Bluetooth even when playing over USB or AUX. Changing inputs may interrupt playback. Keep the panel open until it reads back the setting.

| Model | Speaker inputs | Lighting |
| --- | --- | --- |
| [EDIFIER M60](EDIFIER.md) | Bluetooth, USB, AUX | Smart backlight timer and sensitivity |
| [EDIFIER M90](EDIFIER.md) | Bluetooth, USB, HDMI, optical, AUX | Unavailable |
| [Klipsch ProMedia Lumina 2.1](LUMINA.md) | Bluetooth, analog, PC (USB-C), USB | Static, breathing, rainbow, aurora, music and off |

<p align="center">
  <img src="images/en-edifier.png" width="330" align="top" alt="EDIFIER M60 input and backlight">
  <img src="images/en-lumina-dark.png" width="330" align="top" alt="Klipsch Lumina lighting">
</p>

Screenshots use simulated devices. Speaker protocols and USB-C cable identification have been tested with simulated data and await hardware verification. Lumina requires model 1073451 and firmware 1.0.1. Quit the phone controller first and refresh if readings lag.

Scanning starts on request. Returning home or closing the panel ends the control connection. HeySpeaker does not record audio or capture your screen. Gear notes stay on your Mac.

## Development and feedback

Run these commands at the repository root on Apple silicon with Swift 6.4, the macOS 27 SDK and Python 3. No HeyBuds checkout is required.

```sh
swift test --no-parallel
bash build.sh
python3 tools/check.py dist/HeySpeaker-arm64.dmg
```

[Report an issue](https://github.com/HeySound/HeySpeaker/issues) · [GPL-3.0-or-later](LICENSE) · [WhatCable data license](WhatCable-LICENSE.txt)

Thanks to [WhatCable and usb-e-marker](AUDIO_PATH.md), [kralonur](EDIFIER.md) and [idlivada](LUMINA.md) for cable data and protocol documentation. HeySpeaker is an independent community project unaffiliated with the listed brands.
