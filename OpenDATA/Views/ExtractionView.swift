// Extraction Studio portrait layout adapted from OpenHOYI ExtractionFragment.kt (STUDIO branch),
// StudioLiveTelemetryPanel.kt, actionDock & ExtractionNavigationLock (GPL-2.0-only),
// bound to DATA-S MachineManager profile upload / start / stop and shot history.
import SwiftUI
import OpenDATACore

struct BrewPreparationSheet: View {
    var profile: BrewProfile

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @EnvironmentObject private var scale: DirectScaleManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var autoSetTemp = true
    @State private var isStarting = false
    @State private var errorText: String? = nil
    @State private var stageText = ""

    private var hasFreshScale: Bool {
        (scale.isConnected && scale.sampleAgeSeconds < 4) ||
        (machine.isConnected && ((machine.integrationFlags & 0x04) != 0) && machine.telemetry.volumeMl >= 0)
    }

    private var weightNow: Double {
        (scale.isConnected && scale.sampleAgeSeconds < 4) ? scale.weightG : machine.telemetry.weightG
    }

    private var checks: [SafetyCheck] {
        SafetyGate.evaluate(
            snapshot: SafetySnapshot(
                isConnected: machine.isConnected, isReady: machine.isReady, status: machine.runStatus,
                errorCode: machine.telemetry.errorCode, brewTempC: machine.telemetry.brewTempC,
                targetBrewTempC: machine.config.brewTempTarget, brewBoilerEnabled: machine.config.brewBoilerEnabled,
                pressureBar: machine.telemetry.pressureBar, telemetryAgeS: machine.telemetryAgeSeconds,
                hasFreshScale: hasFreshScale, scaleAgeS: scale.sampleAgeSeconds,
                scaleWeightG: weightNow, profileUploaded: true, readbackVerified: true
            ),
            profile: profile,
            autonomy: .l2SemiAuto,
            requireReadback: false,
            maxPressureCap: model.settings.maxAutoPressure,
            brewTempToleranceC: model.settings.brewTempTolerance
        )
    }

    private var blockingErrors: [SafetyCheck] {
        checks.filter { c in
            if c.passed || !c.blocking { return false }
            if autoSetTemp && (c.title.contains("锅炉") || c.title.contains("温度") || c.title.contains("水温")) { return false }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(profile.name).font(.title2.bold()).foregroundColor(Theme.studioInk(scheme))
                        Text(profile.notes.isEmpty ? profile.roastTag : profile.notes).font(.subheadline).foregroundColor(Theme.studioMuted(scheme))
                        HStack(spacing: 14) {
                            metricPill("温度", "\(profile.brewTempC)°C")
                            metricPill(profile.finishKind == .weight ? "目标液重" : "目标水量", "\(Int(profile.finishValue))\(profile.finishKind == .weight ? "g" : "mL")")
                            metricPill("阶段", "\(profile.stages.count)")
                        }
                        StageTargetChart(profile: profile, accent: Theme.studioPrimary(scheme), height: 150)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .studioCardStyle(scheme: scheme)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("萃取前检查").font(.headline).foregroundColor(Theme.studioInk(scheme))
                        ForEach(checks) { c in
                            HStack(spacing: 8) {
                                Image(systemName: c.passed ? "checkmark.circle.fill" : (c.blocking ? "xmark.octagon.fill" : "info.circle.fill"))
                                    .foregroundColor(c.passed ? Theme.readyGreen : (c.blocking ? Theme.stopRed : Color.orange))
                                Text(c.title).font(.subheadline.bold()).foregroundColor(Theme.studioInk(scheme))
                                Spacer()
                                Text(c.detail).font(.caption).foregroundColor(Theme.studioMuted(scheme)).multilineTextAlignment(.trailing).lineLimit(2)
                            }
                        }
                    }
                    .studioCardStyle(scheme: scheme)

                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("启动前将冲泡锅炉设为 \(profile.brewTempC)°C（当前 \(machine.config.brewTempTarget)°C）", isOn: $autoSetTemp)
                            .tint(Theme.studioPrimary(scheme)).font(.subheadline)
                        Text(hasFreshScale ? "液重来源：直连秤或机身秤桥已连接，终点保护可用。" : "提示：未检测到可用电子秤读数，按液重结束将依赖机身设定或分段时长保护。")
                            .font(.caption2).foregroundColor(Theme.studioMuted(scheme))
                    }
                    .studioCardStyle(scheme: scheme)

                    if let errorText {
                        Text(errorText).font(.caption).foregroundColor(Theme.dangerRed)
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Theme.warningBg).clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    Button(action: startBrew) {
                        HStack(spacing: 8) {
                            if isStarting { ProgressView().tint(.white) }
                            Text(isStarting ? (stageText.isEmpty ? "正在下发曲线…" : stageText) : "下发曲线并启动萃取").font(.headline.bold())
                        }
                        .foregroundColor(.white).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(canStart ? Theme.studioPrimary(scheme) : Theme.actionIdleBg(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canStart)

                    Text("启动前请确认已放好把手与接液杯。萃取过程中底部导航将锁定，随时可按底部红色大键无确认立即停萃。")
                        .font(.caption2).foregroundColor(Theme.studioMuted(scheme)).multilineTextAlignment(.center)
                }
                .padding(16)
            }
            .background(Theme.studioPage(scheme))
            .navigationTitle("萃取准备")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(isStarting) } }
            .interactiveDismissDisabled(isStarting)
        }
    }

    private var canStart: Bool { (machine.isConnected || machine.isMockMode) && !isStarting && blockingErrors.isEmpty }

    private func metricPill(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundColor(Theme.studioMuted(scheme))
            Text(value).font(.subheadline.bold()).foregroundColor(Theme.studioInk(scheme))
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(8).background(Theme.softCard).clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func startBrew() {
        guard canStart else { return }
        isStarting = true
        errorText = nil
        stageText = "准备中"
        Task { @MainActor in
            do {
                if autoSetTemp && machine.config.brewTempTarget != profile.brewTempC {
                    stageText = "设定水温 \(profile.brewTempC)°C"
                    try await machine.setBrewTemperature(profile.brewTempC)
                }
                stageText = "下发曲线并校验回执"
                try await machine.startProfileBrew(profile)
                model.selectedProfileID = profile.id
                model.touchRecentProfile(profile.id)
                model.recordEvent("brew.started", profile.name)
                dismiss()
                model.isExtractionVisible = true
            } catch {
                isStarting = false
                errorText = "启动未完成：\(error.localizedDescription)。曲线未确认回执时机器不会自动开泵；若机器已意外出水请立即点停止。"
            }
        }
    }
}

// MARK: - ExtractionFragment STUDIO portrait
struct ExtractionRunningView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @EnvironmentObject private var scale: DirectScaleManager
    @Environment(\.colorScheme) private var scheme

    @State private var startedAt = Date()
    @State private var sawRunning = false
    @State private var finished = false
    @State private var completedShot: ShotRecord? = nil
    @State private var reviewText = ""
    @State private var isReviewLoading = false
    @State private var stopping = false
    @State private var isStarting = false
    @State private var launchedAt: Date? = nil
    @State private var startStageText = ""
    @State private var startError: String? = nil
    @State private var autoSetTemp = true
    @State private var showToolsSheet = false
    @State private var showBeanSheet = false

    private var profile: BrewProfile { model.selectedProfile }
    private var hasMachine: Bool { machine.isConnected || machine.isMockMode }
    private var isLiveRunning: Bool {
        if finished { return false }
        if sawRunning || machine.isBrewingLikeState { return true }
        if let launched = launchedAt { return Date().timeIntervalSince(launched) < 15 }
        return false
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { timeline in
            GeometryReader { geo in
                let now = timeline.date
                let elapsed = isLiveRunning ? max(0, now.timeIntervalSince(startedAt)) : (finished ? lastFinishedDuration : 0)
                let isLandscape = geo.size.width > geo.size.height
                let compact = StudioLayoutPolicy.compactLandscapeExtraction(size: geo.size)

                VStack(spacing: 0) {
                    pageHeader(compact: compact, elapsed: elapsed)

                    if isLandscape {
                        landscapeWorkspace(geoSize: geo.size, elapsed: elapsed, compact: compact)
                    } else {
                        portraitWorkspace(elapsed: elapsed)
                    }

                    actionDock(compact: compact)
                }
                .background(Theme.studioPage(scheme))
            }
        }
        .onAppear {
            startedAt = Date()
            if machine.isBrewingLikeState {
                sawRunning = true
            }
        }
        .task {
            while !Task.isCancelled && !finished {
                try? await Task.sleep(nanoseconds: 350_000_000)
                let elapsed = Date().timeIntervalSince(startedAt)
                if machine.isBrewingLikeState || machine.telemetry.pressureBar > 1.2 {
                    if !sawRunning { startedAt = Date() }
                    sawRunning = true
                    launchedAt = nil
                }
                if completedShot == nil, let s = model.shots.first(where: { $0.startedAt.timeIntervalSince(startedAt) > -10 }) {
                    completedShot = s
                    if reviewText.isEmpty { reviewText = s.aiReview }
                }
                if sawRunning && elapsed > 8 && machine.runStatus == .idle && machine.telemetry.pressureBar < 0.6 {
                    finishCup(elapsed: elapsed)
                }
            }
        }
        .sheet(isPresented: $showToolsSheet) { ManualControlSheet() }
        .sheet(isPresented: $showBeanSheet) {
            TodayBeanMenuSheet(onOpenBeansTab: { showBeanSheet = false })
        }
    }

    private func portraitWorkspace(elapsed: Double) -> some View {
        ScrollView {
            VStack(spacing: 10) {
                StudioLiveTelemetryPanel(
                    elapsedSeconds: Int(elapsed),
                    pressureBar: machine.telemetry.pressureBar,
                    weightText: weightDisplay,
                    temperatureText: hasMachine ? String(format: "%.1f", machine.telemetry.brewTempC) : "—",
                    stageCount: max(1, profile.stages.count),
                    activeStageIndex: activeStageInfo(elapsed: elapsed).index,
                    stagePhase: finished ? .completed : (isLiveRunning ? .running : .idle),
                    stageProgress: activeStageInfo(elapsed: elapsed).progress
                )
                chartCard(elapsed: elapsed, height: 240)
                if isLiveRunning { liveStatusLine }
                if finished { reviewCard }
                if let startError { errorBanner(startError) }
            }
            .padding(EdgeInsets(top: 4, leading: 12, bottom: 8, trailing: 12))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // TaskExtractionWorkspace landscape: primary chart left, supporting panel right
    private func landscapeWorkspace(geoSize: CGSize, elapsed: Double, compact: Bool) -> some View {
        let headerH: CGFloat = compact ? 44 : 48
        let dockH: CGFloat = (compact ? 48 : 54) + 16
        let bodyH = max(180, geoSize.height - headerH - dockH)
        let supportW = min(300, max(246, geoSize.width * 0.32))
        let chartH = max(150, bodyH - 100)

        return HStack(alignment: .top, spacing: 12) {
            chartCard(elapsed: elapsed, height: chartH)
                .frame(maxWidth: .infinity)

            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 8) {
                        if compact {
                            compactSideTelemetry
                        } else {
                            StudioLiveTelemetryPanel(
                                elapsedSeconds: Int(elapsed),
                                pressureBar: machine.telemetry.pressureBar,
                                weightText: weightDisplay,
                                temperatureText: hasMachine ? String(format: "%.1f", machine.telemetry.brewTempC) : "—",
                                stageCount: max(1, profile.stages.count),
                                activeStageIndex: activeStageInfo(elapsed: elapsed).index,
                                stagePhase: finished ? .completed : (isLiveRunning ? .running : .idle),
                                stageProgress: activeStageInfo(elapsed: elapsed).progress,
                                containerWidth: supportW
                            )
                        }
                        if isLiveRunning { liveStatusLine }
                        if let startError { errorBanner(startError) }
                        if finished { reviewCard }
                    }
                }
            }
            .frame(width: supportW, height: bodyH, alignment: .top)
        }
        .padding(EdgeInsets(top: 2, leading: 12, bottom: 4, trailing: 12))
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // ExtractionFragment compactElapsed / compactTemperature / readouts in compactLandscape
    private var compactSideTelemetry: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                compactMetricCell("压力", String(format: "%.1f bar", machine.telemetry.pressureBar))
                compactMetricCell("液重", "\(weightDisplay) g")
            }
            HStack(spacing: 8) {
                compactMetricCell("水温", hasMachine ? String(format: "%.1f°C", machine.telemetry.brewTempC) : "—")
                compactMetricCell("蒸汽", hasMachine ? String(format: "%.1f°C", machine.telemetry.steamTempC) : "—")
            }
        }
        .padding(10)
        .studioCardStyle(scheme: scheme, radius: 14)
    }

    private func compactMetricCell(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.system(size: 10)).foregroundColor(Theme.studioMuted(scheme))
            Text(value).font(.system(size: 15, weight: .semibold).monospacedDigit()).foregroundColor(Theme.studioInk(scheme)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Theme.studioPage(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func errorBanner(_ text: String) -> some View {
        Text(text)
            .font(.caption).foregroundColor(Theme.dangerRed)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10).background(Theme.warningBg)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var lastFinishedDuration: Double {
        completedShot?.durationS ?? max(0, Date().timeIntervalSince(startedAt))
    }

    private var weightDisplay: String {
        let hasFresh = (scale.isConnected && scale.sampleAgeSeconds < 4)
        let w = hasFresh ? scale.weightG : machine.telemetry.weightG
        if !hasFresh && w <= 0 && !machine.isMockMode { return "—" }
        return String(format: "%.1f", w)
    }

    private func activeStageInfo(elapsed: Double) -> (index: Int, progress: Double) {
        guard !profile.stages.isEmpty else { return (-1, 0) }
        var cursor: Double = 0
        for (idx, st) in profile.stages.enumerated() {
            let d = Double(max(1, st.duration))
            if elapsed < cursor + d {
                return (idx, (elapsed - cursor) / d)
            }
            cursor += d + Double(st.waitAfter)
        }
        return (profile.stages.count - 1, 1.0)
    }

    // MARK: Header
    private func pageHeader(compact: Bool, elapsed: Double) -> some View {
        HStack(spacing: 10) {
            Button { model.isExtractionVisible = false } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.studioInk(scheme))
                    .frame(width: 38, height: 38)
                    .background(Theme.studioCard(scheme))
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Theme.studioBorder(scheme), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回")

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(isLiveRunning ? "实时萃取" : (finished ? "本杯萃取完成" : profile.name))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(Theme.studioInk(scheme))
                        .lineLimit(1)
                    if machine.isMockMode {
                        Text("Mock").font(.system(size: 13)).foregroundColor(Theme.studioMuted(scheme))
                    }
                }
                Text(headerGuidance)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.studioMuted(scheme))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if compact {
                Text("\(Int(elapsed))s")
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .foregroundColor(Theme.studioInk(scheme))
                Text(hasMachine ? String(format: "%.1f°", machine.telemetry.brewTempC) : "—°")
                    .font(.system(size: 15, weight: .semibold).monospacedDigit())
                    .foregroundColor(Theme.studioInk(scheme))
            }

            Button { showToolsSheet = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(Theme.studioInk(scheme))
                    .frame(width: 38, height: 38)
                    .background(Theme.studioCard(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("工具")
        }
        .padding(EdgeInsets(top: compact ? 2 : 4, leading: 12, bottom: compact ? 2 : 6, trailing: 12))
        .frame(minHeight: compact ? 44 : 48)
    }

    private var headerGuidance: String {
        if isLiveRunning { return "\(profile.name) · 底部导航已锁定" }
        if finished { return "可在下方查看复盘或再来一杯" }
        return !hasMachine ? "咖啡机未连接" : (machine.isReady ? "设备与曲线已就绪 · \(profile.name)" : "等待设备初始化…")
    }

    // MARK: Chart card
    private func chartCard(elapsed: Double, height: CGFloat = 240) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                legendDot("压力", Theme.pressureBlue)
                legendDot("液重", Theme.waterGreen)
                legendDot("流量", Theme.flowTeal)
                Spacer(minLength: 0)
                Text("目标 \(Int(profile.finishValue))\(profile.finishKind == .weight ? "g" : "mL")")
                    .font(.system(size: 11, weight: .medium)).foregroundColor(Theme.studioMuted(scheme))
            }
            .font(.caption2)

            ZStack {
                CurveChartView(
                    profile: profile,
                    samples: model.liveCurveSamples,
                    showTargets: true,
                    showWeight: true,
                    compact: false,
                    height: height,
                    overlayProfile: profile,
                    showFlow: true
                )
                if model.liveCurveSamples.isEmpty && !isLiveRunning {
                    Text("实时曲线将在开泵后绘制\n压力 / 液重 / 流量")
                        .font(.subheadline).foregroundColor(Theme.studioMuted(scheme))
                        .multilineTextAlignment(.center)
                        .allowsHitTesting(false)
                }
            }

            // Compact stage strip (auxiliary styling)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(profile.stages.enumerated()), id: \.offset) { idx, st in
                        let active = isLiveRunning && activeStageInfo(elapsed: elapsed).index == idx
                        Text("\(idx + 1) · \(st.priority == .pressure ? String(format: "%.1fbar", st.pressure) : String(format: "%.1fml/s", st.flow)) · \(Int(st.duration))s")
                            .font(.system(size: 11, weight: active ? .semibold : .regular))
                            .foregroundColor(active ? Theme.studioOnPrimary(scheme) : Theme.studioMuted(scheme))
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(active ? Theme.studioPrimary(scheme) : Theme.studioPage(scheme))
                            .clipShape(Capsule())
                    }
                }
            }
        }
        .padding(12)
        .studioCardStyle(scheme: scheme, radius: 14)
    }

    private func legendDot(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).foregroundColor(Theme.studioMuted(scheme))
        }
    }

    private var liveStatusLine: some View {
        HStack(spacing: 6) {
            Circle().fill(Theme.readyGreen).frame(width: 7, height: 7)
            Text(sawRunning ? "泵运行中 · 已采样 \(model.liveCurveSamples.count) 点" : "正在同步机器泵状态…")
                .font(.caption).foregroundColor(Theme.studioMuted(scheme))
            Spacer()
            if stopping { ProgressView().scaleEffect(0.75) }
        }
        .padding(.horizontal, 4)
    }

    private var reviewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("AI 咖啡师评价").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.studioInk(scheme))
                Spacer()
                if isReviewLoading { ProgressView().scaleEffect(0.8) }
                Button("返回首页") { model.isExtractionVisible = false }
                    .font(.caption.bold()).foregroundColor(Theme.studioPrimary(scheme))
            }
            if reviewText.isEmpty && !isReviewLoading {
                Text(completedShot == nil ? "未关联到完整采样归档（短杯或外部手动启动），可在「历史」查看记录。" : "尚未生成 AI 评价（可在设置填入 AI 服务商 API Key 后自动复盘）。")
                    .font(.caption).foregroundColor(Theme.studioMuted(scheme))
            } else {
                Text(reviewText).font(.subheadline).foregroundColor(Theme.studioInk(scheme)).lineLimit(10)
            }
            if let shot = completedShot {
                FlowTagRow(tags: TasteFeedback.quickTags, selected: Set(shot.tasteTags)) { tag in
                    var next = shot.tasteTags
                    if next.contains(tag) { next.removeAll { $0 == tag } } else { next.append(tag) }
                    model.updateShotFeedback(id: shot.id, tags: next, note: shot.notes)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .studioCardStyle(scheme: scheme, radius: 14)
    }

    // MARK: actionDock (Studio bottom bar: beanQuickAction + primary start/stop 54dp)
    private func actionDock(compact: Bool) -> some View {
        let btnH: CGFloat = compact ? 48 : 54
        return HStack(spacing: 8) {
            // ExtractionBeanQuickActionView compact square bean button (locked during shot)
            Button { showBeanSheet = true } label: {
                VStack(spacing: 2) {
                    Image(systemName: "leaf").font(.system(size: 16, weight: .medium))
                    Text(model.preparedBean.map { String($0.name.prefix(4)) } ?? "选豆")
                        .font(.system(size: 11, weight: .medium)).lineLimit(1)
                }
                .foregroundColor(Theme.studioInk(scheme))
                .frame(width: compact ? 62 : 72, height: btnH)
                .background(Theme.studioCard(scheme))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.studioBorder(scheme), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(isLiveRunning)
            .opacity(isLiveRunning ? 0.45 : 1)

            // primaryButtonParent: start / protected grey start / stop
            if isLiveRunning {
                Button {
                    stopping = true
                    Task { @MainActor in
                        try? await machine.stopBrewing()
                        stopping = false
                        finishCup(elapsed: Date().timeIntervalSince(startedAt))
                    }
                } label: {
                    Text("立即停止")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: btnH)
                        .background(Theme.stopRed)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("立即停止")
            } else if canStartNow {
                Button { startBrew() } label: {
                    HStack(spacing: 8) {
                        if isStarting { ProgressView().tint(Theme.studioOnPrimary(scheme)) }
                        Text(isStarting ? (startStageText.isEmpty ? "准备中…" : startStageText) : (finished ? "再来一杯 · 开始萃取" : "开始萃取"))
                            .font(.system(size: 18, weight: .medium))
                            .foregroundColor(Theme.studioOnPrimary(scheme))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: btnH)
                    .background(Theme.studioPrimary(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isStarting)
            } else {
                // protectedStart: grey button tap never dispatches, shows blocker toast
                Button {
                    model.showToast(startBlockerReason)
                } label: {
                    Text("开始萃取")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(Theme.studioMuted(scheme))
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: btnH)
                        .background(Theme.actionIdleBg(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
        .background(Theme.shellBg(scheme))
    }

    private var safetyChecks: [SafetyCheck] {
        let hasFreshScale = (scale.isConnected && scale.sampleAgeSeconds < 4) ||
            (machine.isConnected && ((machine.integrationFlags & 0x04) != 0))
        let weightNow = (scale.isConnected && scale.sampleAgeSeconds < 4) ? scale.weightG : machine.telemetry.weightG
        return SafetyGate.evaluate(
            snapshot: SafetySnapshot(
                isConnected: machine.isConnected || machine.isMockMode,
                isReady: machine.isReady || machine.isMockMode,
                status: machine.runStatus,
                errorCode: machine.telemetry.errorCode,
                brewTempC: machine.telemetry.brewTempC,
                targetBrewTempC: machine.config.brewTempTarget,
                brewBoilerEnabled: machine.config.brewBoilerEnabled || machine.isMockMode,
                pressureBar: machine.telemetry.pressureBar,
                telemetryAgeS: machine.telemetryAgeSeconds,
                hasFreshScale: hasFreshScale,
                scaleAgeS: scale.sampleAgeSeconds,
                scaleWeightG: weightNow,
                profileUploaded: true,
                readbackVerified: true
            ),
            profile: profile,
            autonomy: .l2SemiAuto,
            requireReadback: false,
            maxPressureCap: model.settings.maxAutoPressure,
            brewTempToleranceC: model.settings.brewTempTolerance
        )
    }

    private var blockingIssues: [SafetyCheck] {
        safetyChecks.filter { c in
            if c.passed || !c.blocking { return false }
            if autoSetTemp && (c.title.contains("锅炉") || c.title.contains("温度") || c.title.contains("水温")) { return false }
            return true
        }
    }

    private var canStartNow: Bool {
        hasMachine && !isStarting && !isLiveRunning && blockingIssues.isEmpty
    }

    private var startBlockerReason: String {
        if !hasMachine { return "请先连接 DATA-S 咖啡机" }
        if let first = blockingIssues.first { return "\(first.title)：\(first.detail)" }
        if isStarting { return "正在下发曲线，请稍候" }
        return "当前状态不可启动萃取"
    }

    private func resetForNextCup() {
        finished = false
        sawRunning = false
        completedShot = nil
        reviewText = ""
        startError = nil
        startedAt = Date()
    }

    private func startBrew() {
        guard hasMachine, !isStarting else { return }
        if finished { resetForNextCup() }
        isStarting = true
        startError = nil
        startStageText = "准备中"
        Task { @MainActor in
            do {
                if autoSetTemp && machine.config.brewTempTarget != profile.brewTempC {
                    startStageText = "设水温 \(profile.brewTempC)°C"
                    try await machine.setBrewTemperature(profile.brewTempC)
                }
                startStageText = "下发曲线校验中"
                try await machine.startProfileBrew(profile)
                model.selectedProfileID = profile.id
                model.touchRecentProfile(profile.id)
                model.recordEvent("brew.started", profile.name)
                startedAt = Date()
                isStarting = false
                startStageText = ""
                launchedAt = Date()
            } catch {
                isStarting = false
                startError = "启动未完成：\(error.localizedDescription)。曲线未确认回执时机器不会自动开泵；若机器已出水请立即点「立即停止」。"
            }
        }
    }

    private func finishCup(elapsed: Double) {
        guard !finished else { return }
        finished = true
        let s = completedShot ?? model.shots.first(where: { $0.startedAt.timeIntervalSince(startedAt) > -10 })
        completedShot = s
        if let s {
            reviewText = s.aiReview
            if reviewText.isEmpty && model.ai.hasAPIKey {
                Task { await triggerReview(for: s) }
            }
        }
    }

    private func triggerReview(for shot: ShotRecord) async {
        guard !isReviewLoading else { return }
        isReviewLoading = true
        defer { isReviewLoading = false }
        if let text = await model.requestAIReview(for: shot) {
            reviewText = text
            model.updateShotReview(id: shot.id, text: text)
        }
    }
}

private struct FlowTagRow: View {
    let tags: [String]
    let selected: Set<String>
    let onToggle: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tags.prefix(8), id: \.self) { tag in
                    let on = selected.contains(tag)
                    Button { onToggle(tag) } label: {
                        Text(tag)
                            .font(.caption2)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(on ? Color(hex: 0x111113) : Color(hex: 0xF2F2EF))
                            .foregroundColor(on ? .white : Color(hex: 0x66666B))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct ManualControlSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @Environment(\.dismiss) private var dismiss

    @State private var tab = 0
    @State private var manualSeconds: Double = 30
    @State private var manualBar: Double = 9.0
    @State private var freeMode: StagePriority = .pressure
    @State private var freeTarget: Double = 6.0
    @State private var grindSize: Int = 240
    @State private var grindRPM: Int = 500
    @State private var confirmText: String? = nil

    private var pressurePanel: some View {
        VStack(spacing: 16) {
            Text("手动定压萃取").font(.headline)
            VStack(alignment: .leading) {
                Text("时长：\(Int(manualSeconds)) 秒").font(.subheadline.bold())
                Slider(value: $manualSeconds, in: 5...120, step: 1).tint(Color(hex: 0x111113))
            }
            VStack(alignment: .leading) {
                Text("压力：\(String(format: "%.1f", manualBar)) bar").font(.subheadline.bold())
                Slider(value: $manualBar, in: 1...model.settings.maxAutoPressure, step: 0.2).tint(Color(hex: 0x111113))
            }
            Button("开始定压萃取") {
                confirmText = "将在咖啡机上以 \(String(format: "%.1f", manualBar)) bar 运行 \(Int(manualSeconds)) 秒"
            }
            .buttonStyle(.borderedProminent).tint(Color(hex: 0x111113)).frame(maxWidth: .infinity)
        }.cardStyle()
    }

    private var freePanel: some View {
        VStack(spacing: 16) {
            Text("自由变压 / 变流").font(.headline)
            Picker("控制维度", selection: $freeMode) {
                Text("压力优先 (bar)").tag(StagePriority.pressure)
                Text("流量优先 (ml/s)").tag(StagePriority.flow)
            }.pickerStyle(.segmented)
            .onChange(of: freeMode) { m in freeTarget = m == .pressure ? 6.0 : 3.0 }
            VStack(alignment: .leading) {
                Text("目标值：\(String(format: "%.2f", freeTarget)) \(freeMode == .pressure ? "bar" : "ml/s")").font(.subheadline.bold())
                Slider(value: $freeTarget, in: freeLower...freeUpper, step: 0.1) { editing in
                    if !editing && machine.runStatus == .freeVariable {
                        model.runAsyncAction("更新自由目标") { try await machine.updateFreeVariableTarget(mode: freeMode, target: freeTarget) }
                    }
                }.tint(Color(hex: 0x111113))
            }
            if machine.runStatus == .freeVariable {
                Button("停止自由萃取") { model.runAsyncAction("停止") { try await machine.stopBrewing() } }
                    .buttonStyle(.borderedProminent).tint(Theme.stopRed)
            } else {
                Button("启动自由模式") { model.runAsyncAction("自由模式启动") { try await machine.startFreeVariable(mode: freeMode, target: freeTarget) } }
                    .buttonStyle(.borderedProminent).tint(Color(hex: 0x111113))
                    .disabled(!machine.isConnected)
            }
        }.cardStyle()
    }

    private var freeLower: Double { 0.5 }
    private var freeUpper: Double { freeMode == .pressure ? model.settings.maxAutoPressure : 7.0 }

    private var grinderPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("研磨联动（磨豆机）").font(.headline)
            if machine.connectedGrinderName != nil || machine.isMockMode {
                Text("已连接磨豆机：\(machine.connectedGrinderName ?? "演示磨豆机")").font(.subheadline).foregroundStyle(Theme.muted)
                VStack(alignment: .leading) {
                    Text("研磨刻度：\(grindSize)（越小越细）").font(.subheadline.bold())
                    Slider(value: Binding(get: { Double(grindSize) }, set: { grindSize = Int($0) }), in: 0...600, step: 5).tint(Color(hex: 0x111113))
                }
                VStack(alignment: .leading) {
                    Text("转速：\(grindRPM) RPM").font(.subheadline.bold())
                    Slider(value: Binding(get: { Double(grindRPM) }, set: { grindRPM = Int($0) }), in: 200...1000, step: 50).tint(Color(hex: 0x111113))
                }
                Button("研磨单份剂量") {
                    model.runAsyncAction("研磨启动") { try await machine.runSingleDoseGrinder(size: grindSize, rpm: grindRPM) }
                }
                .buttonStyle(.borderedProminent).tint(Color(hex: 0x111113))
                .disabled(!machine.isMockMode && machine.grinderStanding == nil)
                Text("真机要求磨豆机处于待机状态且桥接已连接。连接方法在「设置 → 咖啡机与安全保护」。")
                    .font(.caption2).foregroundStyle(Theme.muted)
            } else {
                Text("尚未连接磨豆机").font(.subheadline).foregroundStyle(Theme.muted)
                Button("去连接磨豆机") { model.runAsyncAction("开启磨豆机桥接") { try await machine.setGrinderBridgeEnabled(true) } }
                    .buttonStyle(.bordered).tint(Color(hex: 0x111113))
            }
        }.cardStyle()
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Picker("模式", selection: $tab) {
                    Text("定压萃取").tag(0)
                    Text("自由变压/流").tag(1)
                    Text("磨豆机").tag(2)
                }
                .pickerStyle(.segmented)

                if tab == 0 { pressurePanel }
                else if tab == 1 { freePanel }
                else { grinderPanel }
                Spacer()
            }
            .padding(16)
            .background(Color(hex: 0xF2F2EF))
            .navigationTitle("手动与设备控制")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .alert("确认启动手动萃取", isPresented: Binding(get: { confirmText != nil }, set: { if !$0 { confirmText = nil } })) {
                Button("取消", role: .cancel) { confirmText = nil }
                Button("开始", role: .destructive) {
                    confirmText = nil
                    model.runAsyncAction("手动定压启动") { try await machine.startManualBrew(timeS: manualSeconds, pressureBar: manualBar) }
                    dismiss()
                    model.openExtraction(profile: model.selectedProfile)
                }
            } message: { Text(confirmText ?? "") }
        }
    }
}
