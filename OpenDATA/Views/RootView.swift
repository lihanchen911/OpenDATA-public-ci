import SwiftUI
import OpenDATACore

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @AppStorage("onboardingDone") private var onboardingDone = false
    @State private var selectedTab = 0
    @State private var showOnboarding = false

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                BrewHomeView(openTab: { selectedTab = $0 })
                    .tag(0)
                    .tabItem { Label("冲煮", systemImage: "cup.and.saucer.fill") }
                ProfilesView()
                    .tag(1)
                    .tabItem { Label("曲线", systemImage: "waveform.path.ecg") }
                AITabView()
                    .tag(2)
                    .tabItem { Label("DATA.AI", systemImage: "sparkles") }
                HistoryView()
                    .tag(3)
                    .tabItem { Label("记录", systemImage: "clock.arrow.circlepath") }
                DeviceSettingsView()
                    .tag(4)
                    .tabItem { Label("设备", systemImage: "gearshape.2") }
            }
            .tint(Theme.accent(model.settings.accentName))

            if let toast = model.toastText {
                Text(toast)
                    .font(.subheadline.weight(.medium))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .foregroundStyle(.white)
                    .background(Color.black.opacity(0.82))
                    .clipShape(Capsule())
                    .padding(.top, 8)
                    .padding(.horizontal, 22)
                    .shadow(radius: 10, y: 4)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.toastText)
        .onAppear {
            model.bootstrapOnAppear()
            if !onboardingDone { showOnboarding = true }
            UIApplication.shared.isIdleTimerDisabled = machine.isBrewingLikeState
        }
        .onChange(of: machine.isBrewingLikeState) { brewing in
            UIApplication.shared.isIdleTimerDisabled = brewing
        }
        .sheet(isPresented: $showOnboarding, onDismiss: { onboardingDone = true }) {
            OnboardingView {
                onboardingDone = true
                showOnboarding = false
            }
        }
    }
}

struct OnboardingView: View {
    var onDone: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label("OpenDATA for 温豆季 DATA-S", systemImage: "cup.and.saucer.fill")
                        .font(.title2.bold())
                        .foregroundStyle(Theme.accent("teal"))
                    Text("像 OpenHOYI 控制 HOYI 一样，用 iPhone / iPad 原生蓝牙连接并控制温豆季 DATA-S。")
                        .font(.body)

                    infoCard("直连与曲线", "连接 WDG_Data_* 蓝牙设备，编辑压力优先 / 流量优先阶段、浸泡等待、水温与目标液重，支持下发回读、启动与停止。", "waveform.path.ecg")
                    infoCard("电子秤自动停萃", "支持机身绑定电子秤，也可让黑镜 ESP / BOOKOO 直接连 iPhone，由本地安全回路按秤重精确停萃。", "scalemass")
                    infoCard("DATA.AI 与自动闭环", "DeepSeek 工具调用助手 + 跨杯闭环调参：自动改曲线、下发回读、去皮/基准、停萃与复盘。LLM 不进入实时安全回路。", "sparkles")
                    infoCard("安全边界", "L2 默认需要人换粉后一键启动；L3 监督式连杯在倒计时结束且全部门禁通过时才启动。蓝牙断开或异常时请立即使用咖啡机机身的物理停止按键。", "exclamationmark.shield")

                    VStack(alignment: .leading, spacing: 6) {
                        Text("第一次使用建议").font(.headline)
                        Text("1. 真机不在身边时，到「设备」打开【演示模式】，可完整体验曲线编辑、AI 提案、闭环调参、停萃与历史记录。\n2. 连接真机首次使用，先确认当前固件版本与曲线格式，L2 半自动闭环跑通后再考虑 L3。")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding().background(Theme.cardBackground).clipShape(RoundedRectangle(cornerRadius: 16))

                    Button(action: onDone) {
                        Text("开始体验 OpenDATA").frame(maxWidth: .infinity).padding().font(.headline)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(20)
            }
            .background(Theme.pageBackground)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("跳过", action: onDone) } }
        }
    }

    private func infoCard(_ title: String, _ body: String, _ icon: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon).font(.title2).frame(width: 32).foregroundStyle(Theme.accent("teal"))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(body).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
