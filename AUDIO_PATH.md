# Audio Path · 音频链路

打开菜单栏的「音频链路」即可查看 Mac 默认输出。需要查看音箱端时，先从「音箱控制」查找并选中设备，再点控制页内的「音频链路」。可在此页返回控制页，回到主页或关闭菜单会释放蓝牙会话。更改了实体音箱的输入后点「刷新」重读。

- **Mac 输出**按驱动返回的物理格式、虚拟格式和采样率显示。展开「设备能力与缓冲」可查看驱动支持的格式组合、缓冲帧数和设备报告的延迟。驱动格式不能证明音源无损，延迟也不包括整个播放链路。Mac 只报告 PCM 时，蓝牙编码显示「未确认」。
- **音箱回读**与 Mac 输出分别读取。音箱可能正接收其他设备的声音。信号强度来自蓝牙控制连接。LDAC 偏好、高清标记与实际编码是不同的信息。
- **线材**按 USB-C 电子标记列出。仅在能唯一映射 USB 音频设备时关联端口，扩展坞场景只标明上游线。匹配型号是社区记录中的候选，多个品牌可能使用相同标记。没有标记或没有读到并不表示线材有问题。
- **线材与器材备注**可记录线材型号、长度和解码器等，每个 Mac 输出单独保存，可编辑和清除。HDMI 线可先自行扫描[包装上的认证标签](https://www.hdmi.org/spec21sub/ultrahighspeedcable/)。普通模拟音频线和光纤线没有可供此应用读取的型号。

## Implementation and limits

Open **Audio Path** from the menu to inspect the default output. For the speaker side, connect through **Speaker controls** and open **Audio Path** there. The detail page reuses that session. Press **Refresh** after using a physical remote. Back keeps the controls available. Returning home or closing the popover releases them.

- Core Audio reports per-stream physical and virtual formats, nominal rates and hardware buffer/latency values. The displayed modes preserve the channel, bit-depth and sample-rate combinations returned by the driver. No playback tap, audio recording, format change or background polling is used. A running Bluetooth device needs an explicit, unambiguous physical codec for the codec row. PCM alone cannot confirm the wireless codec, bitrate or lossless playback.
- USB Audio Class numbers are taken from matching audio streaming interfaces. The [Apple TN3190](https://developer.apple.com/documentation/technotes/tn3190-usb-audio-device-design-considerations) identity is matched locally using manufacturer, product, instance and interface numbers. Ambiguous or missing matches leave the port unassigned. The I/O Registry can vary between Macs and macOS releases. With a hub, the Mac can only identify a cable on the upstream port. USB-C identity, data speed and current are self-reported capabilities. They cannot establish audio quality or retail identity.
- Edifier reads input and firmware first. Extended decoder and LDAC preference reads require [M60 2.4.1](https://github.com/kralonur/edifier-speakers-ble/blob/985ca8f50a4898af32a2769cb4b0fb1bd8962aa5/docs/edifier-m60-ble.md) or [M90 2.5.1](https://github.com/kralonur/edifier-speakers-ble/blob/985ca8f50a4898af32a2769cb4b0fb1bd8962aa5/docs/edifier-m90-ble.md). Decoder flags may lag or have multiple meanings. No codec settings are written. Published DSP and codec capabilities come from [Edifier M60](https://www.edifier.com/int/global/p/computer-speakers/m60) and [M90](https://www.edifier.com/int/global/p/computer-speakers/m90). [Klipsch Lumina](LUMINA.md) retains its model/firmware checks. BLE signal strength describes the control link.
- Notes are stored locally under a digest of the output UID. Clear them in the editor for that output. This feature does not upload identifiers, measurements or notes.
- The [WhatCable catalog](https://github.com/darrylmorley/whatcable/blob/997b277c8cc0766b9eb8243d316b274d9eec1f26/data/web/cables.json) supplied selected community reports, shortened for display. Match on nonzero VID/PID, VDO1, cable type and XID. Keep ambiguous models together. [WhatCable license](WhatCable-LICENSE.txt) is included with the app. The implementation uses system frameworks and independent Swift code informed by [WhatCable](https://github.com/darrylmorley/whatcable/tree/997b277c8cc0766b9eb8243d316b274d9eec1f26) and [usb-e-marker](https://github.com/nhecker/usb-e-marker/tree/622cdce79ae9558bf923be5c909f9e67745b3ce8).

For an optional read-only check on a Mac with an available default output, run `SPEAKER_LOCAL_READ=1 swift test --no-parallel` from the repository root. Confirm the displayed format against Audio MIDI Setup, then check a marked USB-C cable with a direct connection and a dock. Repeat with a second cable attached. Speaker readback and hot plugging require physical verification.
