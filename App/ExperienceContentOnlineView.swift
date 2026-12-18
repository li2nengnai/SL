import SwiftUI
import UIKit

@MainActor struct SLContentOnlineSection: View {
    @ObservedObject var updates: ExperienceUpdates
    @Environment(\.openURL) private var openURL
    @State private var active: UUID?
    @State private var task: Task<Void, Never>?
    @State private var connecting = false
    @State private var challenge: SLGitHubContentClient.DeviceCode?
    @State private var notice: String?
    @State private var failed = false

    var body: some View {
        Section {
            if !updates.onlineConfigured {
                LabeledContent("在线内容更新", value: "未配置")
                    .accessibilityIdentifier("sl-content-not-configured")
            } else if updates.needsAuthorizationCleanup {
                Label("需清除之前的本机授权", systemImage: "exclamationmark.shield")
                    .accessibilityIdentifier("sl-content-cleanup-pending")
                Button("重试清除本机授权", systemImage: "arrow.clockwise") { disconnect() }
                    .accessibilityIdentifier("sl-content-cleanup-retry")
            } else if updates.connected {
                Button("更新资料库间距", systemImage: "arrow.down.circle") {
                    run(connect: false)
                }
                .accessibilityIdentifier("sl-content-update")
                .disabled(active != nil || updates.cacheUnavailable)

                Button("断开此设备", systemImage: "link.badge.minus") { disconnect() }
                    .accessibilityIdentifier("sl-content-disconnect")
            } else {
                Button("连接 GitHub", systemImage: "link") { run(connect: true) }
                    .accessibilityIdentifier("sl-content-connect")
                    .disabled(active != nil || updates.cacheUnavailable)
            }

            if let challenge {
                VStack(alignment: .leading, spacing: 8) {
                    Text("连接码").font(.subheadline).foregroundStyle(.secondary)
                    Text(challenge.userCode).font(.title2.monospaced()).textSelection(.enabled)
                    Text("只在 GitHub 官方页面输入连接码。不要把它发给别人。")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("打开 GitHub 授权页面", systemImage: "arrow.up.right.square") {
                        let openedFor = active
                        openURL(SLGitHubContentClient.devicePage) { accepted in
                            guard !accepted, openedFor != nil, active == openedFor else { return }
                            report("未能打开 GitHub 官方授权页面，请重试。", error: true)
                        }
                    }
                }
            }

            if active != nil {
                ProgressView(connecting ? "等待 GitHub 授权…" : "正在验证体验更新…")
                Button("取消", role: .cancel) { stop(showNotice: true) }
                    .accessibilityIdentifier("sl-content-cancel")
            }

            if let notice {
                Label(notice, systemImage: failed ? "exclamationmark.circle" : "info.circle")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("sl-content-feedback")
            }
        } header: {
            Text("在线体验更新")
        } footer: {
            if updates.onlineConfigured {
                Text("一键检查并应用资料库间距，可退回。不会更新 App、桌面、云海或学习记录。")
            } else {
                Text("没有配置可信的私人更新源，不会发送网络请求。仍可从文件导入体验包。")
            }
        }
        .onDisappear { stop(showNotice: false) }
    }

    private func run(connect: Bool) {
        stop(showNotice: false)
        notice = nil
        connecting = connect
        let mark = UUID()
        active = mark
        task = Task {
            defer {
                if active == mark {
                    active = nil
                    task = nil
                    challenge = nil
                }
            }
            do {
                if connect {
                    try await updates.connect { code in
                        guard active == mark, !Task.isCancelled else { return }
                        challenge = code
                    }
                    guard active == mark, !Task.isCancelled else { return }
                    report("GitHub 已连接。以后点一次「更新资料库间距」即可。")
                } else {
                    let outcome = try await updates.applyOnline()
                    guard active == mark, !Task.isCancelled else { return }
                    switch outcome {
                    case .current: report("资料库间距已是最新版。")
                    case .updated(let pack): report("已更新为\(pack.density.title)（线上第 \(pack.revision) 版）。")
                    }
                }
            } catch {
                guard active == mark, !Task.isCancelled else { return }
                report(message(error), error: true)
            }
        }
    }

    private func stop(showNotice: Bool) {
        active = nil
        task?.cancel()
        task = nil
        challenge = nil
        updates.cancelOnline()
        if showNotice { report("操作已取消。保留当前资料库间距。") }
    }

    private func disconnect() {
        stop(showNotice: false)
        do {
            try updates.disconnect()
            report("已清除这台设备上的授权，保留当前间距。")
        } catch { report(message(error), error: true) }
    }

    private func message(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "没能完成，保留当前资料库间距。"
    }

    private func report(_ text: String, error: Bool = false) {
        notice = text
        failed = error
        UIAccessibility.post(notification: .announcement, argument: text)
    }
}
