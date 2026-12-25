// Bottom navigation & extraction nav-lock pattern adapted from OpenHOYI
// TaskNavigationModel.kt, TaskNavigationView.kt, MainActivity.kt (GPL-2.0).
import SwiftUI
import OpenDATACore

enum OHDest: String, CaseIterable {
    case home, curves, history, beans, scale, settings

    var label: String {
        switch self {
        case .home: return "首页"
        case .curves: return "曲线"
        case .history: return "历史"
        case .beans: return "豆子"
        case .scale: return "秤"
        case .settings: return "设置"
        }
    }

    var iconName: String {
        switch self {
        case .home: return "nav_home"
        case .curves: return "nav_curves"
        case .history: return "nav_history"
        case .beans: return "nav_beans"
        case .scale: return "nav_scale"
        case .settings: return "nav_settings"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @Environment(\.colorScheme) private var scheme

    @State private var destination: OHDest = .home
    @State private var showOnboarding = false

    private var accent: OHThemeKey { OHThemeKey.fromStored(model.settings.accentName) }

    private var visibleDests: [OHDest] {
        var list: [OHDest] = [.home, .curves, .history]
        if model.settings.showBeansInNav { list.append(.beans) }
        if model.settings.showScaleInNav { list.append(.scale) }
        list.append(.settings)
        return list
    }

    var body: some View {
        ZStack {
            if model.isExtractionVisible {
                ExtractionRunningView()
                    .transition(.opacity)
            } else {
                VStack(spacing: 0) {
                    Group {
                        switch destination {
                        case .home: HomeView(onSelectTab: { destination = $0 })
                        case .curves: CurvesView()
                        case .history: HistoryView()
                        case .beans: BeansView()
                        case .scale: ScaleView()
                        case .settings: SettingsView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    bottomBar
                }
            }
        }
        .overlay(alignment: .top) {
            if let toast = model.toastText, !toast.isEmpty {
                Text(toast)
                    .font(.caption.weight(.medium)).foregroundStyle(.white).multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Color.black.opacity(0.82)).clipShape(Capsule())
                    .padding(.top, 54)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .sheet(isPresented: $model.isAIChatPresented) { AIChatView() }
        .sheet(item: $model.brewPrepProfile) { p in BrewPreparationSheet(profile: p) }
        .sheet(item: $model.editorLaunch) { launch in NavigationStack { ProfileEditorView(launch: launch) } }
        .sheet(item: $model.beanFormDraft) { bean in BeanFormSheet(initialBean: bean) }
        .sheet(item: $model.reviewDraftLaunch) { launch in ReviewDraftSheet(launch: launch) }
        .sheet(isPresented: $model.inboxSheetPresented) { NavigationStack { ProposalInboxView() } }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView {
                UserDefaults.standard.set(true, forKey: "opendata.oh.onboarded")
                showOnboarding = false
            }
        }
        .onAppear {
            model.bootstrapOnAppear()
            showOnboarding = !UserDefaults.standard.bool(forKey: "opendata.oh.onboarded")
        }
        .onChange(of: model.settings.showBeansInNav) { v in if !v && destination == .beans { destination = .home } }
        .onChange(of: model.settings.showScaleInNav) { v in if !v && destination == .scale { destination = .home } }
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.borderColor(for: scheme)).frame(height: 0.5)
            HStack(spacing: 0) {
                ForEach(visibleDests, id: \.self) { item in
                    Button { destination = item } label: {
                        VStack(spacing: 3) {
                            OHVectorIcon(name: item.iconName, color: destination == item ? accent.accent : Theme.muted)
                                .frame(width: 22, height: 22)
                            Text(item.label).font(.system(size: 11, weight: destination == item ? .semibold : .regular))
                                .foregroundStyle(destination == item ? accent.accent : Theme.muted)
                        }
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Theme.surface(for: scheme))
        }
    }
}

struct OnboardingView: View {
    var onDone: () -> Void
    @State private var acknowledged = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer(minLength: 20)
            ZStack {
                RoundedRectangle(cornerRadius: 22).fill(Theme.key().accent).frame(width: 72, height: 72)
                OHVectorIcon(name: "nav_home", color: .white).frame(width: 38, height: 38)
            }
            Text("欢迎使用 OpenDATA").font(.largeTitle.bold()).foregroundStyle(Theme.ink)
            Text("基于 OpenHOYI 界面与交互蓝本移植，专为温豆季 DATA-S 打造。").font(.subheadline).foregroundStyle(Theme.muted)

            VStack(alignment: .leading, spacing: 12) {
                Label("内置 HOYI.AI（DeepSeek）与 Open MCP。AI 与外部工具只能读取状态、生成提案，绝不直接启动机器。", systemImage: "sparkles")
                Label("所有曲线提案只会在你打开原生编辑器并手动点「保存」后入库；下发咖啡机需你再次确认并校验回执。", systemImage: "hand.raised.fill")
                Label("萃取界面全屏锁定底部导航，底部红色「立即停止萃取」键无需二次确认。锅炉高温有烫伤风险，请在场看护。", systemImage: "exclamationmark.triangle.fill")
                Label("第三方协议依据公开开源社区整理，尚未在你的 DATA-S 真机全面验证。首次使用建议开启「演示模式」或空载小水量测试。", systemImage: "checkmark.shield")
            }
            .font(.caption).foregroundStyle(Theme.ink).padding(16).background(Theme.softCard).clipShape(RoundedRectangle(cornerRadius: 16))

            Toggle("我已了解安全边界与开源协议（GPL-2.0）说明", isOn: $acknowledged)
                .font(.subheadline.bold()).tint(Theme.accent("classic"))

            Button(action: onDone) {
                Text("进入 App").font(.headline.bold()).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(acknowledged ? Theme.accent("classic") : Color.gray).clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(!acknowledged)
            Spacer()
        }
        .padding(24)
        .background(Theme.pageBg(for: .light))
    }
}
