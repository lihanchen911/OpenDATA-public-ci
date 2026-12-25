// Outer shell ported 1:1 from OpenHOYI TaskPageFrame.kt, TaskShellStatusView.kt,
// TaskNavigationView.kt, TaskNavigationModel.kt in STUDIO mode (GPL-2.0-only).
import SwiftUI
import OpenDATACore

enum OHDest: String, CaseIterable {
    case home, curves, history, beans, scale, grinder, settings

    var label: String {
        switch self {
        case .home: return "首页"
        case .curves: return "曲线"
        case .history: return "历史"
        case .beans: return "豆子"
        case .scale: return "秤" // task_scale_bottom_tab in BOTTOM mode
        case .grinder: return "磨豆机"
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
        case .grinder: return "nav_grinder"
        case .settings: return "nav_settings"
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @EnvironmentObject private var scale: DirectScaleManager
    @EnvironmentObject private var grinder: DirectGrinderManager
    @Environment(\.colorScheme) private var scheme

    @State private var destination: OHDest = .home
    @State private var showOnboarding = false
    @State private var showMachineConnect = false
    @State private var showQuickDeviceSheet = false

    private var visibleDests: [OHDest] {
        var list: [OHDest] = [.home, .curves, .history]
        if model.settings.showBeansInNav { list.append(.beans) }
        if model.settings.showScaleInNav { list.append(.scale) }
        if model.settings.showGrinderInNav { list.append(.grinder) }
        list.append(.settings)
        return list
    }

    var body: some View {
        GeometryReader { geo in
            let useRail = StudioLayoutPolicy.useRail(size: geo.size)
            if useRail {
                // TaskPageFrame RAIL branch: HStack [left rail (nav top + shellStatus bottom), pageContent]
                HStack(spacing: 0) {
                    railBar(size: geo.size)
                    pageContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.studioPage(scheme))
                }
                .background(Theme.shellBg(scheme))
            } else {
                // TaskPageFrame BOTTOM branch: shellStatusBar + pageContent + bottomBar
                VStack(spacing: 0) {
                    shellStatusBar
                    pageContent
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.studioPage(scheme))
                    bottomBar
                }
                .background(Theme.shellBg(scheme))
            }
        }
        .background(Theme.shellBg(scheme))
        .overlay(alignment: .top) {
            if let toast = model.toastText, !toast.isEmpty {
                Text(toast)
                    .font(.caption.weight(.medium)).foregroundColor(.white).multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Color.black.opacity(0.86)).clipShape(Capsule())
                    .padding(.top, 52)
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
        .sheet(isPresented: $showMachineConnect) { MachineConnectSheet() }
        .sheet(isPresented: $showQuickDeviceSheet) { quickDeviceSheet }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView {
                UserDefaults.standard.set(true, forKey: "opendata.oh.onboarded")
                showOnboarding = false
            }
        }
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-uiTestSkipOnboarding") {
                UserDefaults.standard.set(true, forKey: "opendata.oh.onboarded")
            }
            if ProcessInfo.processInfo.arguments.contains("-uiTestEnableMock") {
                UserDefaults.standard.set(true, forKey: "opendata.oh.onboarded")
                model.settings.isMockMode = true
                machine.setMockMode(true)
            }
            model.bootstrapOnAppear()
            showOnboarding = !UserDefaults.standard.bool(forKey: "opendata.oh.onboarded")
        }
        .onChange(of: model.settings.showBeansInNav) { v in if !v && destination == .beans { destination = .home } }
        .onChange(of: model.settings.showScaleInNav) { v in if !v && destination == .scale { destination = .home } }
        .onChange(of: model.settings.showGrinderInNav) { v in if !v && destination == .grinder { destination = .home } }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("opendata.openAISettings"))) { _ in
            model.isAIChatPresented = false
            if !model.isExtractionVisible {
                destination = .settings
            }
        }
    }

    @ViewBuilder
    private var pageContent: some View {
        if model.isExtractionVisible {
            ExtractionRunningView()
                .id(model.extractionSessionID)
        } else {
            switch destination {
            case .home: HomeView(onSelectTab: { destination = $0 })
            case .curves: CurvesView()
            case .history: HistoryView()
            case .beans: BeansView()
            case .scale: ScaleView()
            case .grinder: GrinderView()
            case .settings: SettingsView()
            }
        }
    }

    // MARK: TaskNavigationMode.RAIL (TaskPageFrame.kt + TaskNavigationView STUDIO rail)
    private func railBar(size: CGSize) -> some View {
        let compact = StudioLayoutPolicy.isPhoneLandscapeHeight(size: size)
        let w = StudioLayoutPolicy.railWidth(size: size)
        let count = visibleDests.count
        // TaskLayoutPolicy.phoneLandscapeRailNavGapDp: decorative gutters yield first, min touch height preserved
        let itemH: CGFloat = compact ? 48 : 50
        let statusReserve: CGFloat = compact ? 75 : 232
        let maxGap: CGFloat = compact ? 8 : 6
        let navGap: CGFloat = {
            guard count > 0 else { return 0 }
            let navBudget = max(0, size.height - statusReserve)
            let g = (navBudget - CGFloat(count) * itemH) / CGFloat(count + 1)
            return min(maxGap, max(0, g))
        }()

        return VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: navGap) {
                    ForEach(visibleDests, id: \.self) { item in
                        let activeDest: OHDest = model.isExtractionVisible ? .home : destination
                        let isActive = activeDest == item
                        let tint = isActive ? Theme.studioOnPrimary(scheme) : Theme.studioMuted(scheme)
                        Button {
                            if model.isExtractionVisible {
                                model.showToast("萃取进行中，暂不可切换页面")
                                return
                            }
                            destination = item
                        } label: {
                            HStack(spacing: compact ? 6 : 8) {
                                StudioNavIcon(dest: item, color: tint)
                                    .frame(width: compact ? 18 : 22, height: compact ? 18 : 22)
                                Text(item.label)
                                    .font(.system(size: compact ? 14 : 16, weight: isActive ? .bold : .medium))
                                    .foregroundColor(tint)
                                    .lineLimit(1)
                                    .frame(minWidth: compact ? 28 : 32, alignment: .center)
                            }
                            .padding(.horizontal, compact ? 12 : 14)
                            .frame(height: itemH)
                            .background(
                                Capsule().fill(isActive ? Theme.studioPrimary(scheme) : Color.clear)
                            )
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(EdgeInsets(top: compact ? 6 : 8, leading: 4, bottom: compact ? 6 : 8, trailing: 4))
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.never)
            .frame(maxHeight: .infinity)

            if compact {
                // TaskShellStatusView compactRailMode: single compactSummaryCard, tap opens quick device dialog
                compactSummaryCard
                    .padding(EdgeInsets(top: 2, leading: 6, bottom: 6, trailing: 6))
            } else {
                VStack(spacing: 6) {
                    railMachineCard(compact: false)
                    railScaleCard(compact: false)
                    railGrinderCard(compact: false)
                }
                .padding(EdgeInsets(top: 4, leading: 8, bottom: 6, trailing: 8))
            }
        }
        .frame(width: w)
        .frame(maxHeight: .infinity)
        .background(Theme.shellBg(scheme))
        .overlay(alignment: .trailing) {
            Rectangle().fill(Theme.studioBorder(scheme)).frame(width: 1)
        }
    }

    private var compactSummaryCard: some View {
        let brewOn = machine.config.brewBoilerEnabled
        let mStatus: String = !machine.isConnected ? "未连接" : (machine.isReady ? (brewOn ? "待机" : "已休眠") : "连接中")
        let scaleBridgeOn = (machine.integrationFlags & 0x04) != 0
        let scaleOn = scale.isConnected || scaleBridgeOn || scale.isDemoScale
        let sStatus: String = {
            if scale.isDemoScale { return "演示秤" }
            if scale.isConnected {
                if let b = scale.batteryPercent { return "电量 \(b)%" }
                return "已连接"
            }
            if scaleBridgeOn { return "机身桥接" }
            return "未连接"
        }()

        return Button {
            showQuickDeviceSheet = true
        } label: {
            VStack(spacing: 0) {
                Text("咖啡机")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.shellInk(scheme))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 13)
                Text(mStatus)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundColor(Theme.studioMuted(scheme))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 13)
                Rectangle()
                    .fill(Theme.studioBorder(scheme))
                    .frame(height: 1)
                    .padding(.horizontal, 2)
                    .padding(.vertical, 2)
                Text("电子秤")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.shellInk(scheme))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, minHeight: 13)
                Text(sStatus)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundColor(scaleOn ? Theme.readyGreen : Theme.studioMuted(scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, minHeight: 13)
            }
            .padding(EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6))
            .background(Theme.studioCard(scheme))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("设备连接状态")
    }

    private var quickDeviceSheet: some View {
        NavigationStack {
            VStack(spacing: 16) {
                HStack(alignment: .top, spacing: 12) {
                    railMachineCard(compact: false)
                    railScaleCard(compact: false)
                }
                HStack(alignment: .top, spacing: 12) {
                    railGrinderCard(compact: false)
                    railGrinderStatusCard
                }
                Button {
                    showQuickDeviceSheet = false
                    destination = .settings
                } label: {
                    Text("设备设置")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(Theme.studioInk(scheme))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Theme.actionIdleBg(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(Theme.studioPage(scheme).ignoresSafeArea())
            .navigationTitle("设备连接")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showQuickDeviceSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // 左轨底部状态卡：标题行（点+名称）→ 独立状态行 → 整宽操作按钮行，杜绝状态字与按钮挤一行
    private func railDeviceCard(title: String, dotColor: Color, status: String,
                                buttonTitle: String, compact: Bool = false,
                                onTapTitle: @escaping () -> Void,
                                onAction: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: compact ? 2 : 3) {
            Button(action: onTapTitle) {
                HStack(spacing: 5) {
                    Circle().fill(dotColor).frame(width: 6, height: 6)
                    Text(title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Theme.shellInk(scheme))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Text(status)
                .font(.system(size: compact ? 9 : 10))
                .foregroundColor(Theme.studioMuted(scheme))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 11)

            Button(action: onAction) {
                Text(buttonTitle)
                    .font(.system(size: compact ? 10 : 11, weight: .medium))
                    .foregroundColor(Theme.shellInk(scheme))
                    .frame(maxWidth: .infinity)
                    .frame(height: compact ? 22 : 25)
                    .background(Theme.actionIdleBg(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(compact ? 6 : 7)
        .background(Theme.studioCard(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func railMachineCard(compact: Bool = false) -> some View {
        let brewOn = machine.config.brewBoilerEnabled
        let dotColor: Color = machine.isConnected && machine.isReady ? Theme.readyGreen : (machine.isConnected ? Color.orange : Theme.studioMuted(scheme))
        let statusText: String = !machine.isConnected ? "未连接" : (machine.isReady ? (brewOn ? "待机加热" : "已休眠") : "连接中")
        let btnTitle: String = machine.isConnected ? (brewOn ? "休眠" : "唤醒") : "连接"
        return railDeviceCard(title: "咖啡机", dotColor: dotColor, status: statusText, buttonTitle: btnTitle, compact: compact, onTapTitle: {
            destination = .settings
        }, onAction: {
            if machine.isConnected {
                model.runAsyncAction("切换锅炉加热") {
                    try await machine.setBoiler(brewEnabled: !brewOn, steamEnabled: brewOn ? false : nil)
                }
            } else {
                showMachineConnect = true
            }
        })
    }

    private func railScaleCard(compact: Bool = false) -> some View {
        let scaleBridgeOn = (machine.integrationFlags & 0x04) != 0
        let scaleOn = scale.isConnected || scaleBridgeOn || scale.isDemoScale
        let statusText: String = scale.isDemoScale ? "演示秤已连" : (scale.isConnected ? "已连接" : (scaleBridgeOn ? "机身桥接" : "未连接"))
        return railDeviceCard(title: "电子秤", dotColor: scaleOn ? Theme.readyGreen : Theme.studioMuted(scheme), status: statusText,
                              buttonTitle: scaleOn ? "断开" : "连接", compact: compact, onTapTitle: {
            destination = .scale
        }, onAction: {
            if scaleOn {
                if scale.isConnected || scale.isDemoScale { scale.disconnect() }
                if scaleBridgeOn && machine.isConnected {
                    model.runAsyncAction("断开桥接秤") { try await machine.disconnectMachineScale() }
                }
            } else {
                destination = .scale
                scale.startScan()
            }
        })
    }

    private func railGrinderCard(compact: Bool = false) -> some View {
        let on = grinder.isConnected || grinder.isDemoMode
        let statusText: String = grinder.isDemoMode ? "演示磨豆机" : (grinder.isConnected ? (grinder.periodInfo.map { "\($0.bladeGap) µm" } ?? "已连接") : "未连接")
        return railDeviceCard(title: "磨豆机", dotColor: on ? Theme.readyGreen : Theme.studioMuted(scheme), status: statusText,
                              buttonTitle: on ? "断开" : "连接", compact: compact, onTapTitle: {
            showQuickDeviceSheet = false
            destination = .grinder
        }, onAction: {
            if on {
                grinder.disconnect()
            } else {
                showQuickDeviceSheet = false
                destination = .grinder
                grinder.startScan()
            }
        })
    }

    private var railGrinderStatusCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("实时刀盘间距")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.shellInk(scheme))
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text((grinder.isConnected || grinder.isDemoMode) ? "\(grinder.periodInfo?.bladeGap ?? 0)" : "--")
                    .font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundColor(Theme.shellInk(scheme))
                Text("µm").font(.system(size: 11, weight: .medium)).foregroundColor(Theme.studioMuted(scheme))
            }
            Spacer(minLength: 0)
            Button {
                showQuickDeviceSheet = false
                destination = .grinder
            } label: {
                Text("打开控制台")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Theme.studioOnPrimary(scheme))
                    .frame(maxWidth: .infinity).frame(height: 25)
                    .background(Theme.studioPrimary(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(7)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
        .background(Theme.studioCard(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: TaskShellStatusView (BOTTOM mode: two horizontal card groups)
    private var shellStatusBar: some View {
        let brewOn = machine.config.brewBoilerEnabled
        let machineDotColor: Color = machine.isConnected && machine.isReady ? Theme.readyGreen : (machine.isConnected ? Color.orange : Theme.studioMuted(scheme))
        let machineStatus: String = !machine.isConnected ? "未连接" : (machine.isReady ? (brewOn ? "待机" : "已休眠") : "连接中")

        let scaleBridgeOn = (machine.integrationFlags & 0x04) != 0
        let scaleOn = scale.isConnected || scaleBridgeOn || scale.isDemoScale
        let scaleStatus: String = scale.isDemoScale ? "演示秤" : (scale.isConnected ? "已连接" : (scaleBridgeOn ? "机身桥接" : "未连接"))

        return HStack(spacing: 8) {
            // Coffee group
            HStack(spacing: 6) {
                Button { destination = .settings } label: {
                    VStack(spacing: 1) {
                        Text("咖啡机")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(Theme.shellInk(scheme))
                        HStack(spacing: 4) {
                            Circle().fill(machineDotColor).frame(width: 6, height: 6)
                            Text(machineStatus)
                                .font(.system(size: 13))
                                .foregroundColor(Theme.studioMuted(scheme))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if machine.isConnected {
                    shellActionButton(title: brewOn ? "休眠" : "唤醒", icon: brewOn ? "moon" : "spark") {
                        model.runAsyncAction("切换锅炉加热") {
                            try await machine.setBoiler(brewEnabled: !brewOn, steamEnabled: brewOn ? false : nil)
                        }
                    }
                } else {
                    shellActionButton(title: machine.isMockMode ? "连接中" : "连接", icon: "retry") {
                        if machine.isMockMode { return }
                        showMachineConnect = true
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(Theme.studioCard(scheme))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            // Scale group
            HStack(spacing: 6) {
                Button { destination = .scale } label: {
                    VStack(spacing: 1) {
                        Text("电子秤")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(Theme.shellInk(scheme))
                        HStack(spacing: 4) {
                            Circle().fill(scaleOn ? Theme.readyGreen : Theme.studioMuted(scheme)).frame(width: 6, height: 6)
                            Text(scaleStatus)
                                .font(.system(size: 13))
                                .foregroundColor(Theme.studioMuted(scheme))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if scaleOn {
                    shellActionButton(title: "断开", icon: "disconnect") {
                        if scale.isConnected || scale.isDemoScale { scale.disconnect() }
                        if scaleBridgeOn && machine.isConnected {
                            model.runAsyncAction("断开桥接秤") { try await machine.disconnectMachineScale() }
                        }
                    }
                } else {
                    shellActionButton(title: "连接", icon: "retry") {
                        destination = .scale
                        scale.startScan()
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(Theme.studioCard(scheme))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .padding(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
        .background(Theme.shellBg(scheme))
    }

    private func shellActionButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                StudioGlyph(kind: icon, color: Theme.shellInk(scheme)).frame(width: 17, height: 17)
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
            }
            .foregroundColor(Theme.shellInk(scheme))
            .padding(.horizontal, 7)
            .frame(minHeight: 40)
            .background(Theme.actionIdleBg(scheme))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: TaskNavigationView STUDIO BOTTOM (active: #111113 bg radius 14 + #FFFFFF icon/label)
    private var bottomBar: some View {
        HStack(spacing: 0) {
            ForEach(visibleDests, id: \.self) { item in
                let activeDest: OHDest = model.isExtractionVisible ? .home : destination
                let isActive = activeDest == item
                let tint = isActive ? Theme.studioOnPrimary(scheme) : Theme.studioMuted(scheme)
                Button {
                    if model.isExtractionVisible {
                        model.showToast("萃取进行中，暂不可切换页面")
                        return
                    }
                    destination = item
                } label: {
                    VStack(spacing: 2) {
                        StudioNavIcon(dest: item, color: tint).frame(width: 20, height: 20)
                        Text(item.label)
                            .font(.system(size: 11, weight: isActive ? .bold : .medium))
                            .foregroundColor(tint)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 48)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(isActive ? Theme.shellInk(scheme) : Color.clear)
                    )
                    .padding(.horizontal, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6))
        .background(Theme.shellBg(scheme))
    }
}

struct MachineConnectSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if machine.discovered.isEmpty {
                        Text(machine.isMockMode ? "当前处于演示模式（设置里可关闭演示模式以连接真机）" : "正在扫描附近的温豆季 DATA-S…")
                            .font(.subheadline).foregroundColor(Theme.studioMuted(scheme))
                    }
                    ForEach(machine.discovered) { dev in
                        Button {
                            machine.connect(peripheralID: dev.id)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(dev.name.isEmpty ? "DATA-S" : dev.name)
                                        .font(.subheadline.weight(.medium)).foregroundColor(Theme.studioInk(scheme))
                                    Text("RSSI \(dev.rssi) dBm · \(dev.shortID)")
                                        .font(.caption).foregroundColor(Theme.studioMuted(scheme))
                                }
                                Spacer()
                                if dev.isLikelyData {
                                    Text("DATA").font(.caption2.bold())
                                        .padding(.horizontal, 8).padding(.vertical, 3)
                                        .background(Theme.selectedSoft).clipShape(Capsule())
                                }
                            }
                        }
                    }
                } footer: {
                    Text("连接前请确认温豆季官方 App 已退出连接（蓝牙一对一占用）。")
                }
            }
            .navigationTitle("连接咖啡机")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { machine.stopScan(); dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("重新扫描") { machine.startScan(expanded: true) }
                }
            }
            .onAppear { machine.startScan(expanded: true) }
            .onDisappear { machine.stopScan() }
        }
    }
}

struct OnboardingView: View {
    var onDone: () -> Void
    @State private var acknowledged = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ZStack(alignment: .topLeading) {
                    RadialGradient(colors: [Color.white, Color(hex: 0xF2F2EF)], center: .center, startRadius: 8, endRadius: 160)
                    VStack(spacing: 0) {
                        HStack {
                            Text("DATA").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.studioMuted(scheme))
                            Spacer()
                        }
                        Image("data_machine").resizable().scaledToFit().frame(maxHeight: 110)
                    }
                    .padding(12)
                }
                .frame(height: 150)
                .background(Theme.studioCard(scheme))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                Text("OpenDATA").font(.system(size: 32, weight: .bold)).foregroundColor(Theme.studioInk(scheme))
                Text("温豆季 DATA-S · Studio 极简界面").font(.subheadline).foregroundColor(Theme.studioMuted(scheme))

                VStack(alignment: .leading, spacing: 10) {
                    Label("DATA.AI 与 Open MCP 只能读取状态、生成提案，绝不直接启动机器。", systemImage: "sparkles")
                    Label("所有提案只在你打开原生编辑器并手动点「保存」后入库；下发咖啡机需你确认并校验回执。", systemImage: "hand.raised")
                    Label("萃取页底部导航锁定，红色「立即停止」键无需二次确认；离开萃取页后首页底部仍保留停止键。", systemImage: "exclamationmark.triangle")
                    Label("第三方协议依据公开开源社区整理，尚未在你的 DATA-S 真机全面验证，首次建议先跑演示模式或空载小水量测试。", systemImage: "checkmark.shield")
                }
                .font(.caption).foregroundColor(Theme.studioInk(scheme)).padding(14)
                .studioCardStyle(scheme: scheme, radius: 14)

                Toggle("我已了解安全边界与开源协议（GPL-2.0）说明", isOn: $acknowledged)
                    .font(.subheadline.bold()).tint(Theme.studioPrimary(scheme)).foregroundColor(Theme.studioInk(scheme))

                Button(action: onDone) {
                    Text("进入 App").font(.system(size: 18, weight: .bold))
                        .foregroundColor(acknowledged ? Theme.studioOnPrimary(scheme) : Theme.studioMuted(scheme))
                        .frame(maxWidth: .infinity).frame(height: 54)
                        .background(acknowledged ? Theme.studioPrimary(scheme) : Theme.actionIdleBg(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!acknowledged)
            }
            .padding(20)
        }
        .background(Theme.studioPage(scheme))
    }
}
