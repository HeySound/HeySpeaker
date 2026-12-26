<p align="center"><img src="images/HeySpeaker.png" alt="HeySpeaker" width="104"></p>
<h1 align="center">HeySpeaker</h1>
<p align="center">专为 Hi-Fi 发烧友打造的原生 macOS 音箱管理工具，支持查看音频传输协议、采样率、位深及 USB-C 线材规格。</p>
<p align="center"><strong><a href="https://github.com/HeySound/HeySpeaker/releases/download/v0.2/HeySpeaker-arm64.dmg">下载 HeySpeaker 0.2</a></strong> · Apple Silicon · macOS 26+</p>
<p align="center"><a href="README_EN.md">English</a> · <a href="https://github.com/HeySound/HeySpeaker/releases/tag/v0.2">更新说明</a> · <a href="https://github.com/HeySound/HeySpeaker/releases/tag/v0.1-beta.1">0.1 Beta 1 归档</a></p>

<p align="center">
  <img src="images/zh-home.png" width="330" align="top" alt="菜单栏中的输出设备和音箱控制">
  <img src="images/zh-audioPath-dark.png" width="330" align="top" alt="音频链路中的 USB 音频格式和线材电子标记">
</p>

## 开始使用

退出旧版，打开 DMG，将 **HeySpeaker** 拖到「应用程序」。打开后，点击菜单栏的音箱图标。0.2 沿用 0.1 Beta 1 的本机偏好，可与 [HeyBuds](https://github.com/abaichuan1017/HeyBuds) 同时运行。安装包使用本地签名，未经 Apple 公证，首次打开可能被拦截。[Apple 说明](https://support.apple.com/zh-cn/102445)

- **切换输出**　在「Mac 声音输出」中点选设备。驱动支持时，可直接调音量或静音。
- **设置提醒**　用图钉将其他输出标为音箱，接收连接、断开和音量提醒。右上角「…」可分别开关提醒。
- **查看链路**　在首页打开「音频链路」查看 Mac 默认输出。要对照音箱实际选择的输入，先在「音箱控制」连接设备，再从控制页进入「音频链路」。

## 怎么看音频链路

| 位置 | 可以查看什么 |
| --- | --- |
| Mac 输出 | 传输协议、采样率、位深、声道、驱动支持的格式组合、缓冲和设备报告的延迟 |
| 音箱端 | 支持的机型可读输入源、固件和蓝牙控制信号。部分漫步者固件还可读解码标记和 LDAC 偏好 |
| Mac 端线材 | 系统能读取 USB-C 电子标记时，显示线材类型、标称速率、额定电流和可能的型号。可为每个输出单独记录线材与器材 |

例如，看到 **PCM · 24 bit · 96 kHz**，说明驱动报告了该格式。仅凭这行数据无法确认音源无损、蓝牙编码或实际传输码率。线材标称速率描述数据传输能力。使用扩展坞时，Mac 可能只能识别连接扩展坞的那根线。[读数说明与限制](AUDIO_PATH.md)

## 音箱控制（实验性）

在对应型号下点击「查找音箱」，允许蓝牙访问并选中设备。即使通过 USB 或 AUX 播放，控制也需要蓝牙。切换输入可能中断播放，请等待面板读回设置。

| 型号 | 音箱输入 | 灯光 |
| --- | --- | --- |
| [漫步者 M60](EDIFIER.md) | 蓝牙、USB、AUX | 智能背光时长与感应灵敏度 |
| [漫步者 M90](EDIFIER.md) | 蓝牙、USB、HDMI、光纤、AUX | 暂未提供 |
| [Klipsch ProMedia Lumina 2.1](LUMINA.md) | 蓝牙、模拟、PC（USB-C）、USB | 常亮、呼吸、彩虹、极光、音乐律动和关闭 |

<p align="center">
  <img src="images/zh-edifier.png" width="330" align="top" alt="漫步者 M60 输入与背光">
  <img src="images/zh-lumina-dark.png" width="330" align="top" alt="Klipsch Lumina 灯效">
</p>

截图使用模拟设备。音箱协议和 USB-C 线材识别已用模拟数据验证，尚待真机核对。Lumina 限型号 1073451、固件 1.0.1。请先退出手机控制应用，读数有延迟时可手动刷新。

仅在主动查找时扫描附近音箱。返回首页或关闭面板会释放控制连接。HeySpeaker 不录音、不采集屏幕，设备备注仅保存在本机。

## 开发与反馈

在仓库根目录使用 Apple Silicon Mac、Swift 6.4、macOS 27 SDK 和 Python 3 构建，无需检出 HeyBuds。

```sh
swift test --no-parallel
bash build.sh
python3 tools/check.py dist/HeySpeaker-arm64.dmg
```

[反馈问题](https://github.com/HeySound/HeySpeaker/issues) · [GPL-3.0-or-later](LICENSE) · [WhatCable 数据许可](WhatCable-LICENSE.txt)

感谢 [WhatCable 和 usb-e-marker](AUDIO_PATH.md)、[kralonur](EDIFIER.md) 和 [idlivada](LUMINA.md) 公开线材数据和协议记录。HeySpeaker 是独立社区项目，与所列品牌无隶属关系。
