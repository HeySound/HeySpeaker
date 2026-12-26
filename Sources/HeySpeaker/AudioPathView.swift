import SwiftUI
import CoreAudio

struct AudioPathView: View {
    let session: SpeakerSession
    @ObservedObject var audio: AudioModel
    @ObservedObject var path: AudioPathModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let output = audio.current {
                route(output)
                if let info = path.details {
                    driver(info)
                    if session.pathOrigin == .home {
                        hint(tr("在「音箱控制」连接支持的音箱后，可从控制页查看音箱端读数。",
                                "Connect under Speaker controls and open Audio Path there for speaker readings."))
                    }
                } else {
                    Text(tr("当前输出暂时不可读，稍后刷新。", "Output details unavailable. Refresh to retry."))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(tr("当前没有 Mac 音频输出。", "No current Mac output.")).foregroundStyle(.secondary)
            }
            if session.pathOrigin == .edifier { EdifierPath(model: session.edifier, details: path.details) }
            if session.pathOrigin == .lumina { LuminaPath(model: session.lumina, details: path.details) }
            if let info = path.details, info.wired { cableCard(info) }
            if let output = audio.current, !output.uid.isEmpty {
                PathNote(path: path, uid: output.uid).id(output.uid)
            }
            HStack {
                Button {
                    audio.refresh()
                    path.refresh()
                    session.refreshSpeaker()
                } label: { Label(tr("刷新", "Refresh"), systemImage: "arrow.clockwise") }
                Spacer()
                Button(tr("音频 MIDI 设置…", "Audio MIDI Setup…")) {
                    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.audio.AudioMIDISetup") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }.controlSize(.small)
        }
    }

    private func route(_ output: AudioOutput) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "desktopcomputer").font(.title2)
                Rectangle().frame(height: 1).foregroundStyle(.quaternary)
                Text(output.connection).font(.caption.bold()).foregroundStyle(.tint)
                    .padding(.horizontal, 10).padding(.vertical, 4).background(.tint.opacity(0.1), in: Capsule())
                Rectangle().frame(height: 1).foregroundStyle(.quaternary)
                Image(systemName: session.isSpeaker(output) ? "hifispeaker.2.fill" : "speaker.wave.2.fill")
                    .font(.title2)
            }.accessibilityElement(children: .combine)
            Text(output.name).font(.headline).lineLimit(2).multilineTextAlignment(.center)
            if let info = path.details, info.streams.count == 1, let format = info.streams[0].physical {
                Text(format.summary).foregroundStyle(.secondary).font(.callout).monospacedDigit()
            }
        }.frame(maxWidth: .infinity).speakerCard()
    }

    private func driver(_ info: OutputDetails) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: tr("Mac 输出", "Mac output"), source: "Core Audio")
            if let running = info.running {
                detail(tr("设备状态", "Device state"), running ? tr("使用中", "In use") : tr("空闲", "Idle"))
            }
            if let name = path.endpoint?.protocolName {
                detail(tr("传输协议", "Protocol"), name)
            }
            if let rate = info.nominalRate {
                detail(tr("系统采样率", "Nominal rate"), SignalFormat.rateText(rate))
            }
            if info.streams.isEmpty { detail(tr("输出流", "Output stream"), tr("不可用", "Unavailable")) }
            ForEach(info.streams.indices, id: \.self) { i in
                let stream = info.streams[i]
                if info.streams.count > 1 { Text(tr("输出流 ", "Stream ") + String(i+1)).font(.caption.bold()) }
                if let connector = stream.connector { detail(tr("输出端口", "Terminal"), connector) }
                if let f = stream.physical {
                    detail(tr("驱动格式", "Driver format"), f.name)
                    if let bits = f.bitDepth { detail(tr("位深", "Bit depth"), "\(bits) bit") }
                    if f.rate != info.nominalRate { detail(tr("驱动采样率", "Driver rate"), SignalFormat.rateText(f.rate)) }
                    detail(tr("声道", "Channels"), f.channelText)
                } else { detail(tr("驱动格式", "Driver format"), tr("未报告", "Not reported")) }
                if let v = stream.virtual, v != stream.physical {
                    detail(tr("虚拟格式", "Virtual format"), v.summary + " · " + v.channelText)
                }
            }
            if info.bluetooth {
                detail(tr("蓝牙编码", "Bluetooth codec"), info.codec ?? tr("未确认", "Unconfirmed"))
                if info.codec == nil {
                    hint(tr("Mac 的 PCM 输出无法说明蓝牙实际采用的编码和码率。",
                            "PCM on the Mac cannot identify the wireless codec or bitrate."))
                }
            }
            if !info.supportedRates.isEmpty || info.bufferFrames != nil || info.latencyFrames != nil ||
                info.streams.contains(where: { !$0.available.isEmpty }) {
                Divider()
                DisclosureGroup(tr("设备能力与缓冲", "Device rates & buffering")) {
                    VStack(alignment: .leading, spacing: 8) {
                        if info.streams.contains(where: { !$0.available.isEmpty }) {
                            ForEach(info.streams.indices, id: \.self) { index in
                                let modes = info.streams[index].available
                                if info.streams.count > 1 && !modes.isEmpty {
                                    Text(tr("输出流 ", "Stream ") + String(index+1)).font(.caption.bold())
                                }
                                ForEach(modes, id: \.self) { mode in
                                    Text(mode).monospacedDigit().font(.caption)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        } else if !info.supportedRates.isEmpty {
                            Text(info.supportedRates.joined(separator: "  ·  ")).monospacedDigit()
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let frames = info.bufferFrames {
                            detail(tr("缓冲区", "Buffer"), tr("\(frames) 帧", "\(frames) frames"))
                        }
                        if let delay = info.latencyFrames {
                            detail(tr("设备报告延迟", "Device latency"), tr("\(delay) 帧", "\(delay) frames"))
                        }
                        hint(tr("仅为驱动报告，歌曲原始格式和端到端延迟未知。",
                                "Driver values only. Track format and end-to-end latency are unknown."))
                    }.padding(.top, 6)
                }
            }
        }.speakerCard()
    }

    private func cableCard(_ info: OutputDetails) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: tr("Mac 端口线材", "Mac port cables"), source: "USB-C · e-marker")
            if path.cables.isEmpty {
                hint(tr("未读到 USB-C 电子标记。普通线或扩展坞下游的线可能不提供规格。",
                        "No USB-C marker found. Basic and downstream cables may not report their specs."))
            } else {
                if let usb = path.endpoint, usb.port != nil {
                    if usb.viaHub {
                        hint(tr("这里显示 Mac 到扩展坞的线材，下游音箱线未知。",
                                "Mac-to-hub cable only. The downstream speaker cable is unknown."))
                    } else {
                        hint(tr("已匹配当前 USB 输出端口。标称速率与音频码率无关。",
                                "Matched to the USB output port. Data speed is separate from audio bitrate."))
                    }
                } else {
                    hint(tr("按 Mac 端口列出，未确认哪根连接音箱。",
                            "Listed by Mac port. The audio cable is unconfirmed."))
                }
                ForEach(path.cables.indices, id: \.self) { index in
                    let cable = path.cables[index]
                    Divider()
                    detail(tr("USB-C 端口 \(cable.port)", "USB-C port \(cable.port)"),
                           cable.active ? tr("主动式", "Active") : tr("被动式", "Passive"))
                    detail(tr("标称速率", "Rated speed"), cable.speed ?? tr("未知", "Unknown"))
                    if let amps = cable.amps { detail(tr("额定电流", "Rated current"), "\(amps) A") }
                    if let chip = CableCatalog.vendors[cable.vendor] {
                        detail(tr("标记厂商", "Marker vendor"), chip)
                    }
                    detail("VID / PID", cable.identity)
                    if !cable.candidates.isEmpty {
                        detail(tr("可能型号", "Possible matches"), cable.candidates.joined(separator: "\n"))
                    }
                }
            }
            if info.transport == kAudioDeviceTransportTypeHDMI {
                hint(tr("HDMI 线可扫描包装上的认证标签核对型号，再填写下方备注。",
                        "Scan the HDMI certification label on the packaging to check the model and record it below."))
            }
        }.speakerCard()
    }
}

private struct SectionLabel: View {
    let title: String
    let source: String
    var body: some View {
        HStack {
            Text(title).font(.headline)
            Spacer(minLength: 6)
            Text(source).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private func detail(_ title: String, _ value: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
        Text(title).foregroundStyle(.secondary).fixedSize()
        Spacer(minLength: 0)
        Text(value).monospacedDigit().multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
    }.accessibilityElement(children: .combine)
}

private func hint(_ title: String) -> some View {
    Text(title).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
}

private struct PathNote: View {
    @ObservedObject var path: AudioPathModel
    let uid: String
    @ViewState private var editing = false
    @ViewState private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(tr("线材与器材备注", "Cable & gear notes"), systemImage: "pencil")
                Spacer()
                if !editing {
                    Button(path.note.isEmpty ? tr("添加", "Add") : tr("编辑", "Edit")) {
                        draft = path.note
                        editing = true
                    }
                }
            }
            if editing {
                TextField(tr("线材型号、长度、解码器…", "Cable model, length, DAC…"), text: $draft, axis: .vertical)
                    .lineLimit(1...4).onChange(of: draft) { _, text in
                        if text.count > 120 { draft = String(text.prefix(120)) }
                    }
                hint(tr("手动记录，仅保存在此 Mac，跟随当前输出。", "Manual note, stored on this Mac for this output."))
                HStack {
                    if !path.note.isEmpty {
                        Button(tr("清除", "Clear")) { path.save("", for: uid); editing = false }
                    }
                    Spacer()
                    Button(tr("取消", "Cancel")) { editing = false }
                    Button(tr("保存", "Save")) { path.save(draft, for: uid); editing = false }
                }
            } else if !path.note.isEmpty {
                Text(path.note).fixedSize(horizontal: false, vertical: true)
                hint(tr("手动记录 · 仅本机", "Manual · On this Mac"))
            }
        }.controlSize(.small).speakerCard()
    }
}

@ViewBuilder private func inputCheck(_ input: SpeakerInput, transport: UInt32) -> some View {
    if input.isDifferent(from: transport) {
        Label(tr("两端的连接方式不同。若要直连播放，请核对音箱输入和 Mac 输出。",
                 "Connections differ. For direct playback, check the speaker input and Mac output."),
              systemImage: "exclamationmark.triangle")
            .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
    }
}

private struct EdifierPath: View {
    @ObservedObject var model: EdifierModel
    let details: OutputDetails?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "EDIFIER " + (model.session?.profile.rawValue ?? ""),
                         source: tr("音箱回读", "Speaker report"))
            if let session = model.session, let input = session.input {
                if model.checkingPath {
                    ProgressView().controlSize(.small)
                } else {
                    detail(tr("上次读取的输入", "Last input read"), session.profile.inputs[Int(input)-1])
                    if session.firmware != nil, let info = details, let transport = info.transport,
                       let source = session.reportedInput {
                        inputCheck(source, transport: transport)
                    }
                    if let firmware = session.firmware { detail(tr("固件", "Firmware"), firmware) }
                    if let signal = model.signal { detail(tr("控制信号", "BLE signal"), "\(signal) dBm") }
                    if let badge = session.decoderLabel { detail(tr("解码标记", "Decoder flag"), badge) }
                    if let mode = session.preferenceLabel { detail(tr("LDAC 偏好", "LDAC preference"), mode) }
                    if session.firmware != nil && !session.verifiedFirmware {
                        hint(tr("此固件尚未验证，仅显示输入与固件。", "Decoder reads unavailable on this firmware."))
                    }
                    if !model.status.isEmpty { hint(model.status) }
                }
                Divider()
                SectionLabel(title: tr("音箱规格", "Speaker specs"), source: "EDIFIER")
                detail(tr("支持的编码", "Supported codecs"), "SBC · LDAC")
                detail(tr("数字处理", "DSP"), "24 bit · 96 kHz")
                hint(tr("音箱和 Mac 输出独立读取。高清标记可能滞后，偏好与规格均不能确认当前编码。",
                        "Read separately from Mac output. Flags may lag. Preferences and specs do not identify the active codec."))
            } else { hint(model.status.isEmpty ? tr("控制已断开", "Control disconnected") : model.status) }
        }.speakerCard()
    }
}

private struct LuminaPath: View {
    @ObservedObject var model: LuminaModel
    let details: OutputDetails?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "ProMedia Lumina 2.1", source: tr("音箱回读", "Speaker report"))
            if let status = model.status {
                if model.phase == .busy { ProgressView().controlSize(.small) }
                else {
                    detail(tr("音箱输入", "Speaker input"), status.input.title)
                    if let transport = details?.transport {
                        inputCheck(status.input.reportedInput, transport: transport)
                    }
                    detail(tr("固件", "Firmware"), "1.0.1")
                    if let signal = model.signal { detail(tr("控制信号", "BLE signal"), "\(signal) dBm") }
                    hint(tr("音箱输入可能延迟更新，独立于 Mac 的输出设置。",
                            "Input readback may lag. It is independent of Mac output."))
                }
            } else { hint(model.message.isEmpty ? tr("控制已断开", "Control disconnected") : model.message) }
        }.speakerCard()
    }
}
