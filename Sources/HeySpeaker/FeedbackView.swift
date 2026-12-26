// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import UniformTypeIdentifiers

struct SpeakerFeedbackView: View {
    @ObservedObject var feedback: SpeakerFeedback
    @ViewState private var confirmPublic = false
    @ViewState private var actionMessage = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let entry = feedback.selected {
                history(entry)
                preview(entry.report)
                sharing(entry.report)
                Divider()
            } else {
                Label(tr("尚无可用的适配记录", "No valid setup records yet"), systemImage: "checklist")
                    .font(.headline)
                Text(tr("用助手测试蓝牙输出、音量或支持的音箱控制。保存后重新打开 HeySpeaker，即可查看结果并选择是否反馈。",
                        "Use Helper to test Bluetooth output, volume or supported speaker controls. Save and reopen HeySpeaker to review the results and decide whether to share them."))
            }
            VStack(alignment: .leading, spacing: 7) {
                Link(destination: SpeakerReport.helperURL) {
                    Label(tr("下载 HeySound Helper 1.0", "Download HeySound Helper 1.0"), systemImage: "arrow.down.circle")
                }
                Text(tr("开始音箱适配前，请先退出 HeySpeaker 和手机控制应用。",
                        "Quit HeySpeaker and any phone controller before starting speaker setup."))
                    .font(.callout).foregroundStyle(.secondary)
            }.speakerCard()
            Link(tr("其他问题 · 新建空白公开 Issue…", "Other issues · Open a blank public issue…"),
                 destination: SpeakerReport.newIssue).font(.callout)
        }.fixedSize(horizontal: false, vertical: true)
    }

    private func history(_ entry: SpeakerFeedback.Entry) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(tr("本机适配记录", "Local setup history")).font(.headline)
                Text(entry.checked.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if feedback.entries.count > 1 {
                Menu("\(feedback.index + 1) / \(feedback.entries.count)") {
                    ForEach(feedback.entries.indices, id: \.self) { index in
                        let item = feedback.entries[index]
                        Button("\(index + 1). \(item.report.model) · \(item.checked.formatted(date: .abbreviated, time: .standard))") {
                            confirmPublic = false
                            actionMessage = ""
                            feedback.select(index)
                        }
                    }
                }.fixedSize().disabled(feedback.state == .sending)
                    .accessibilityLabel(tr("选择适配记录", "Select a setup record"))
            }
        }
    }

    private func preview(_ report: SpeakerReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("反馈预览", "Report preview")).font(.caption).foregroundStyle(.secondary)
            Text(report.model).font(.headline)
            Text("HeySpeaker \(report.version) · HeySound Helper \(report.helper)").foregroundStyle(.secondary)
            Divider()
            ForEach(["connection", "volume", "lighting", "input"], id: \.self) { key in
                if let result = report.results[key] {
                    HStack {
                        Text(["connection": tr("连接", "Connection"), "volume": tr("音量", "Volume"),
                              "lighting": tr("灯光", "Lighting"), "input": tr("输入源", "Input")][key] ?? key)
                        Spacer()
                        Text(["passed": tr("通过", "Passed"), "skipped": tr("已跳过", "Skipped"),
                              "failed": tr("未通过", "Failed"), "stopped": tr("已停止", "Stopped"),
                              "restoreFailed": tr("恢复未确认，请检查音箱", "Check restoration")][result] ?? result)
                            .foregroundStyle(result == "restoreFailed" ? Color.orange : Color.secondary)
                    }
                }
            }
            if let data = try? report.encoded() {
                DisclosureGroup(tr("查看 JSON", "View JSON")) {
                    Text(verbatim: String(decoding: data, as: UTF8.self))
                        .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.font(.caption)
            }
        }.speakerCard()
    }

    @ViewBuilder private func sharing(_ report: SpeakerReport) -> some View {
        Text(tr("仅在你点击后，通过 Cloudflare 将预览中的型号、版本和结果发送到维护者的 GitHub 私有仓库。无需登录。报告不含时间、设备昵称、蓝牙地址或日志。",
                "Send only the previewed model, versions and results via Cloudflare to the maintainer’s private GitHub repository. No sign-in needed. The report excludes dates, nicknames, Bluetooth addresses and logs."))
            .font(.callout).foregroundStyle(.secondary)
        if feedback.canSend && !confirmPublic {
            Button(tr("私下发送", "Send privately")) {
                actionMessage = ""
                Task { await feedback.submit(report) }
            }.buttonStyle(.borderedProminent)
        }
        status.font(.callout)
        if confirmPublic {
            Text(tr("打开草稿时，预览内容将传给 GitHub。提交 Issue 后所有人都能看到。",
                    "Opening the draft sends the preview to GitHub. Anyone can read the issue once you submit it."))
            HStack {
                Button(tr("取消", "Cancel")) { confirmPublic = false }
                Button(tr("打开公开草稿", "Open public draft")) {
                    confirmPublic = false
                    draft(report, publicIssue: true)
                }
            }
        } else {
            HStack {
                Button(tr("导出…", "Export…")) { export(report) }
                Button(tr("邮件草稿…", "Email draft…")) { draft(report, publicIssue: false) }
                Button(tr("公开 Issue…", "Public issue…")) { actionMessage = ""; confirmPublic = true }
            }.controlSize(.small).disabled(feedback.state == .sending)
        }
        if !actionMessage.isEmpty { Text(actionMessage).font(.callout) }
    }

    @ViewBuilder private var status: some View {
        switch feedback.state {
        case .ready: EmptyView()
        case .sending: ProgressView(tr("正在发送…", "Sending…")).controlSize(.small)
        case .sent: Label(tr("已私下发送，谢谢。", "Sent privately. Thank you."), systemImage: "checkmark.circle")
        case .duplicate: Text(tr("维护者已收到相同报告。", "This report was already received."))
        case .throttled: Text(tr("发送过于频繁。记录仍在本机，请稍后重试。", "Too many requests. The record is still on your Mac. Try again later."))
        case .failed: Text(tr("未确认送达。记录仍在本机，可重试或导出。", "Delivery unconfirmed. The record is still on your Mac. Retry or export it."))
        }
    }

    private func draft(_ report: SpeakerReport, publicIssue: Bool) {
        actionMessage = ""
        guard let url = try? report.draft(publicIssue: publicIssue), NSWorkspace.shared.open(url) else {
            actionMessage = tr("无法打开草稿，请改用导出。", "Couldn’t open the draft. Try exporting instead.")
            return
        }
    }

    private func export(_ report: SpeakerReport) {
        actionMessage = ""
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "HeySpeaker.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try report.encoded().write(to: url, options: .atomic)
            actionMessage = tr("已导出反馈预览。", "Report exported.")
        } catch {
            actionMessage = tr("导出失败，原记录仍在本机。", "Export failed. The original record is still on your Mac.")
        }
    }
}
