import SwiftUI
import WidgetKit

struct SLAgentQuickWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let date: Date
    let snapshot: SLWidgetSnapshot?

    private let quickSlots: [(slot: String, name: String, icon: String)] = [
        ("antigravity", "反重力", "sparkles"),
        ("gemini", "Gemini", "wand.and.stars"),
        ("dsh", "DSH", "bolt"),
        ("doubao", "豆包", "bubble.left.and.bubble.right"),
    ]

    var body: some View {
        let snap = snapshot
        let isLive = snap?.isLive(at: date) == true
        let targetSlot = isLive ? (snap?.activeSlot ?? "full_screen") : "full_screen"

        switch family {
        case .accessoryInline:
            Label(
                isLive ? "SL · \(snap?.statusDetail ?? "在线")" : "SL 远程 · 未连接",
                systemImage: "cloud.fill"
            )
            .widgetURL(SLRemoteDeepLink.url(slot: targetSlot))

        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "cloud.fill").font(.caption2)
                    Text(isLive ? (snap?.activeAgent ?? "SL 远程") : "SL 远程").font(.caption.weight(.semibold)).lineLimit(1)
                }
                Text(isLive ? "在线 · \(snap?.statusDetail ?? "")" : (snap?.phase == .suspended ? "后台待机 · 轻点重连" : "已断开 · 轻点连接电脑"))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .widgetURL(SLRemoteDeepLink.url(slot: targetSlot))

        case .systemSmall:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "cloud.fill")
                        .font(.title3.weight(.semibold))
                        .widgetAccentable()
                    Spacer()
                    Text(isLive ? (snap?.statusDetail ?? "在线") : (snap?.phase == .suspended ? "待机" : "未连接"))
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(isLive ? (snap?.activeAgent ?? "远程工作台") : "远程工作台")
                    .font(.headline)
                    .lineLimit(1)
                Text(isLive ? (snap?.hostName ?? "已连接") : "轻点连接电脑")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(2)
            .widgetURL(SLRemoteDeepLink.url(slot: targetSlot))

        default:
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(snap?.hostName ?? "SL 远程控制台", systemImage: "cloud.fill")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .widgetAccentable()
                    Spacer()
                    Text(isLive ? "在线 · \(snap?.statusDetail ?? "")" : (snap?.phase == .suspended ? "待机" : "未连接"))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                SLGlassGroup(spacing: 8) {
                    HStack(spacing: 8) {
                        ForEach(quickSlots, id: \.slot) { item in
                            Link(destination: SLRemoteDeepLink.url(slot: item.slot)) {
                                VStack(spacing: 6) {
                                    ZStack(alignment: .topTrailing) {
                                        Image(systemName: item.icon)
                                            .font(.system(size: 16, weight: .semibold))
                                            .frame(width: 34, height: 34)
                                            .widgetAccentable()
                                        if isLive && snap?.activeSlot == item.slot {
                                            Circle()
                                                .fill(Color.green)
                                                .frame(width: 6, height: 6)
                                        } else if isLive && snap?.completedSlot == item.slot {
                                            Circle()
                                                .fill(Color.orange)
                                                .frame(width: 6, height: 6)
                                        }
                                    }
                                    Text(item.name)
                                        .font(.caption2.weight(.semibold))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.vertical, 6)
                                .slGlass(in: RoundedRectangle(cornerRadius: 14), interactive: true)
                            }
                        }
                    }
                }
            }
            .padding(2)
        }
    }
}
