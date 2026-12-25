import SwiftUI

struct SLDispatchView: View {
    let state: SLActivityAttributes.ContentState
    let stale: Bool
    let lockScreen: Bool

    var body: some View {
        SLGlassGroup(spacing: 6) {
            if lockScreen {
                HStack(spacing: 10) {
                    Image(systemName: stale ? "arrow.clockwise" : "tray.full")
                    Text(stale ? "状态已过期，轻点刷新" : state.actionTitle)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption)
                }
                .foregroundStyle(!stale && state.actionTitle == "暂无待办" ? Color.secondary : Color.primary)
                .padding(16)
                .slGlass(in: RoundedRectangle(cornerRadius: 24), interactive: true)
            } else if stale || (state.dispatches ?? []).isEmpty {
                Text(stale ? "轻点刷新窗口状态" : state.connectionState)
                    .font(.caption)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .slGlass(in: Capsule(), interactive: true)
            } else {
                HStack(spacing: 5) {
                    ForEach(state.dispatches ?? []) { item in
                        Link(destination: SLRemoteDeepLink.url(slot: item.id)) {
                            VStack(spacing: 4) {
                                Text(item.name).font(.caption.weight(.semibold))
                                Text(item.status.rawValue)
                                    .font(.caption2)
                                    .foregroundStyle(item.status.needsAttention ? Color(red: 0.76, green: 0.61, blue: 0.39) : Color.secondary)
                            }
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .slGlass(in: RoundedRectangle(cornerRadius: 16), interactive: true)
                        }
                    }
                }
            }
        }
    }
}
