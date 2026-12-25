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

// MARK: - ExtractionFragment STUDIO Curve Workbench (HOYI 1:1 workbench + DATA official multi-curve features)
struct ExtractionRunningView: View {
    var embeddedInHome: Bool = false
    var onExitEmbedded: (() -> Void)? = nil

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
    @State private var lastFinishedDuration: Double = 0
    @State private var startStageText = ""
    @State private var startError: String? = nil
    @State private var autoSetTemp = true
    @State private var showBeanSheet = false
    @State private var showManualSheet = false
    @State private var showToolsMenu = false
    @State private var showSeriesSheet = false
    @State private var showDoseSheet = false
    @State private var editSlotNumber: Int? = nil
    @State private var overrideProfile: BrewProfile? = nil
    @State private var focusMetric: CurveMetric = .pressure
    @State private var showReferenceOverlay = false

    @AppStorage("opendata.extraction.visibleMetrics") private var visibleRaw = "pressure,water,flow,temperature"
    @AppStorage("opendata.extraction.fixedAxes") private var fixedAxes = false
    @AppStorage("opendata.extraction.showTargets") private var showTargets = true
    @AppStorage("opendata.extraction.showStageLabels") private var showStageLabels = true
    @AppStorage("opendata.extraction.initialTime") private var initialTime: Double = 40

    private var profile: BrewProfile { overrideProfile ?? model.selectedProfile }
    private var hasMachine: Bool { machine.isConnected || machine.isMockMode }
    private var visibleSet: Set<CurveMetric> {
        let parts = visibleRaw.split(separator: ",").compactMap { CurveMetric(rawValue: String($0)) }
        return parts.isEmpty ? CurveMetric.defaultVisible : Set(parts)
    }
    private func setVisibleSet(_ s: Set<CurveMetric>) {
        let kept = s.isEmpty ? CurveMetric.defaultVisible : s
        visibleRaw = CurveMetric.ordered.filter { kept.contains($0) }.map { $0.rawValue }.joined(separator: ",")
        if !kept.contains(focusMetric), let first = CurveMetric.ordered.first(where: { kept.contains($0) }) {
            focusMetric = first
        }
    }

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

                Group {
                    if isLandscape {
                        if StudioLayoutPolicy.compactLandscapeExtraction(size: geo.size) {
                            compactLandscapeBench
                        } else {
                            landscapeBench(elapsed: elapsed)
                        }
                    } else {
                        portraitBench(elapsed: elapsed)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Theme.studioPage(scheme))
            }
        }
        .background(Theme.studioPage(scheme).ignoresSafeArea())
        .onAppear {
            startedAt = Date()
            if machine.isBrewingLikeState { sawRunning = true }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 350_000_000)
                let elapsed = Date().timeIntervalSince(startedAt)
                if machine.isBrewingLikeState || machine.telemetry.pressureBar > 1.2 {
                    if !sawRunning { startedAt = Date() }
                    sawRunning = true
                    launchedAt = nil
                    if finished { finished = false }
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
        .onChange(of: model.selectedProfileID) { _ in
            if overrideProfile == nil { resetPreviewAfterSwitch(clearSamples: false) }
        }
        .sheet(isPresented: $showManualSheet) { ManualControlSheet() }
        .sheet(isPresented: $showToolsMenu) {
            ExtractionToolsMenuSheet(
                fixedAxes: $fixedAxes, showTargets: $showTargets, showStageLabels: $showStageLabels,
                initialTime: $initialTime, showReferenceOverlay: $showReferenceOverlay,
                hasReference: referenceShot != nil, autoSetTemp: $autoSetTemp,
                onOpenManual: { showToolsMenu = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showManualSheet = true } },
                onBindPhysicalButton: { bindToMachineButton() }
            )
        }
        .sheet(isPresented: $showSeriesSheet) {
            CurveSeriesToggleSheet(visibleSet: Binding(get: { visibleSet }, set: { setVisibleSet($0) }), focusMetric: $focusMetric, samples: samples, profile: profile)
        }
        .sheet(isPresented: $showDoseSheet) {
            DoseTuneSheet(baseProfile: profile, overrideProfile: $overrideProfile)
        }
        .sheet(isPresented: Binding(get: { editSlotNumber != nil }, set: { if !$0 { editSlotNumber = nil } })) {
            PresetSlotEditSheet(slot: editSlotNumber ?? 1)
        }
        .sheet(isPresented: $showBeanSheet) {
            TodayBeanMenuSheet(onOpenBeansTab: { showBeanSheet = false })
        }
    }

    private var samples: [BrewSample] { model.liveCurveSamples }

    private func resetPreviewAfterSwitch(clearSamples: Bool) {
        finished = false
        completedShot = nil
        reviewText = ""
        startError = nil
        sawRunning = false
        launchedAt = nil
        lastFinishedDuration = 0
        startedAt = Date()
        if clearSamples { model.clearLivePreviewSamples() }
    }

    // MARK: - 1:1 HOYI header & chart widgets

    private var telemetryBar: some View {
        let info = activeStageInfo(elapsed: isLiveRunning ? max(0, Date().timeIntervalSince(startedAt)) : lastFinishedDuration)
        let shownElapsed: Int? = (isLiveRunning || machine.isBrewingLikeState) ? Int(max(0, Date().timeIntervalSince(startedAt))) : nil
        let tempText = hasMachine ? String(format: "%.1f", machine.telemetry.brewTempC) : "--"
        return StudioLiveTelemetryPanel(
            elapsedSeconds: shownElapsed,
            pressureBar: machine.telemetry.pressureBar,
            weightText: weightDisplay,
            temperatureText: tempText,
            stageCount: max(1, profile.stages.count),
            activeStageIndex: info.index,
            stagePhase: finished ? .completed : (isLiveRunning ? .running : .idle),
            stageProgress: info.progress
        )
    }

    private var weightDisplay: String {
        if scale.isConnected { return String(format: "%.1f", scale.weightG) }
        if machine.telemetry.weightG > 0 { return String(format: "%.1f", machine.telemetry.weightG) }
        return "0.0"
    }

    private func activeStageInfo(elapsed: Double) -> (index: Int, progress: Double) {
        let stages = profile.stages
        guard !stages.isEmpty else { return (0, 0) }
        var t = 0.0
        for (i, st) in stages.enumerated() {
            let d = Double(max(1, st.duration))
            if elapsed <= t + d { return (i, max(0, min(1, (elapsed - t) / d))) }
            t += d
            if i < stages.count - 1 {
                let w = Double(max(0, st.waitAfter))
                if elapsed <= t + w { return (i, 1) }
                t += w
            }
        }
        return (stages.count - 1, 1)
    }

    private var chartControlButtons: some View {
        HStack(spacing: 8) {
            Button { showSeriesSheet = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
                    Text("曲线 \(visibleSet.count)/5").font(.system(size: 13, weight: .semibold))
                }
                .foregroundColor(Theme.studioInk(scheme))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Theme.studioCard(scheme))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Theme.studioBorder(scheme), lineWidth: 1))
            }
            .accessibilityIdentifier("curveSeriesToggleBtn")

            Button { showToolsMenu = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 12, weight: .semibold))
                    Text("工具").font(.system(size: 13, weight: .semibold))
                }
                .foregroundColor(Theme.studioInk(scheme))
                .padding(.horizontal, 13).padding(.vertical, 8)
                .background(Theme.studioCard(scheme))
                .clipShape(Capsule())
                .overlay(Capsule().stroke(Theme.studioBorder(scheme), lineWidth: 1))
            }
            .accessibilityIdentifier("extractionToolsBtn")

            if embeddedInHome {
                Button { onExitEmbedded?() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.left").font(.system(size: 11, weight: .semibold))
                        Text("仪表盘").font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(Theme.studioMuted(scheme))
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(Theme.studioCard(scheme))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Theme.studioBorder(scheme), lineWidth: 1))
                }
            } else {
                Button { model.isExtractionVisible = false } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold))
                        .foregroundColor(Theme.studioMuted(scheme))
                        .frame(width: 32, height: 32)
                        .background(Theme.studioCard(scheme))
                        .clipShape(Circle())
                }
            }
        }
    }

    private var statusCaption: String {
        if isLiveRunning || machine.isBrewingLikeState { return "萃取中" }
        if finished { return "已结束" }
        return "目标曲线预览"
    }

    private var curveTitleBlock: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(profile.name).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.studioInk(scheme)).lineLimit(1)
                Text("· \(beanCaption)").font(.system(size: 11)).foregroundColor(Theme.studioMuted(scheme)).lineLimit(1)
                Text(statusCaption)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(statusCaption == "萃取中" ? Theme.readyGreen : Theme.studioMuted(scheme))
                if overrideProfile != nil {
                    Text("已调豆")
                        .font(.system(size: 10, weight: .semibold)).foregroundColor(Theme.pressureBlue)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Theme.pressureBlue.opacity(0.14)).clipShape(Capsule())
                }
                Spacer(minLength: 0)
            }
            legendRow
        }
    }

    private var beanCaption: String {
        let dose = Int(model.settings.preparedDoseG.rounded())
        if let bean = model.preparedBean { return "\(bean.name) · \(dose)g" }
        return "\(Int(profile.brewTempC))°C · \(dose)g"
    }

    private var legendRow: some View {
        HStack(spacing: 11) {
            ForEach(CurveMetric.ordered.filter { visibleSet.contains($0) }) { m in
                Button { focusMetric = m } label: {
                    HStack(spacing: 4) {
                        Circle().fill(m.color(scheme)).frame(width: 7, height: 7)
                        Text(m.title).font(.system(size: 11, weight: focusMetric == m ? .bold : .regular))
                            .foregroundColor(focusMetric == m ? Theme.studioInk(scheme) : Theme.studioMuted(scheme))
                    }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 4)
            if samples.isEmpty {
                Text("虚线=目标 实线=实测").font(.system(size: 10)).foregroundColor(Theme.studioMuted(scheme))
            } else {
                Text(String(format: "%.1f mL/s", machine.telemetry.flowMlS))
                    .font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundColor(CurveMetric.flow.color(scheme))
            }
        }
    }

    private func liveCurveChart(height: CGFloat?) -> some View {
        LiveCurveChartView(
            profile: profile,
            samples: samples,
            visibleMetrics: visibleSet,
            focusMetric: $focusMetric,
            showTargets: showTargets,
            showStageLabels: showStageLabels,
            showEndpointLabels: true,
            fixedAxes: fixedAxes,
            initialTimeSeconds: initialTime,
            referenceSamples: showReferenceOverlay ? (referenceShot?.samples ?? []) : [],
            height: height ?? 260
        )
        .overlay(alignment: .bottomTrailing) {
            Text("长按左右滑动查看每秒参数").font(.system(size: 9)).foregroundColor(Theme.studioMuted(scheme).opacity(0.75)).padding(6).allowsHitTesting(false)
        }
    }

    private var readoutsRow: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 14) {
                readoutDot(color: CurveMetric.water.color(scheme), label: String(format: "累计注水 %.1f mL", max(0, machine.telemetry.volumeMl - (samples.first?.volume ?? 0))))
                readoutDot(color: CurveMetric.flow.color(scheme), label: String(format: "流速 %.1f mL/s", machine.telemetry.flowMlS))
                readoutDot(color: CurveMetric.temperature.color(scheme), label: String(format: "温度 %.1f °C", machine.telemetry.brewTempC))
            }
            if let startError {
                Text(startError).font(.caption2).foregroundColor(Theme.dangerRed).fixedSize(horizontal: false, vertical: true)
            } else if isStarting, !startStageText.isEmpty {
                Text(startStageText).font(.caption2).foregroundColor(Theme.pressureBlue)
            }
        }
    }

    private func readoutDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(.system(size: 10.5).monospacedDigit()).foregroundColor(Theme.studioMuted(scheme))
        }
    }

    private var actionButtonsRow: some View {
        HStack(spacing: 10) {
            Button { showDoseSheet = true } label: {
                HStack(spacing: 5) {
                    Image(systemName: "info.circle").font(.system(size: 12))
                    Text("调豆 \(Int(model.settings.preparedDoseG.rounded()))g").font(.system(size: 13, weight: .medium))
                }
                .foregroundColor(Theme.studioInk(scheme))
                .frame(maxWidth: .infinity).frame(height: 42)
                .background(Theme.studioCard(scheme))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.studioBorder(scheme), lineWidth: 1))
            }
            .accessibilityIdentifier("doseTuneBtn")

            if isLiveRunning || machine.isBrewingLikeState || stopping {
                Button { stopBrewNow() } label: {
                    HStack(spacing: 6) {
                        if stopping { ProgressView().tint(Color.white).scaleEffect(0.8) }
                        Text(stopping ? "停止中…" : "立即停止").font(.system(size: 14, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 42)
                    .background(Theme.stopRed)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .accessibilityIdentifier("workbenchStopBtn")
            } else if canStartNow {
                Button { startBrew() } label: {
                    HStack(spacing: 6) {
                        if isStarting { ProgressView().tint(Theme.studioOnPrimary(scheme)).scaleEffect(0.8) }
                        Text(isStarting ? (startStageText.isEmpty ? "准备中…" : startStageText) : (finished ? "再来一杯" : "开始萃取")).font(.system(size: 14, weight: .semibold))
                    }
                    .foregroundColor(Theme.studioOnPrimary(scheme))
                    .frame(maxWidth: .infinity).frame(height: 42)
                    .background(Theme.studioPrimary(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .disabled(isStarting)
                .accessibilityIdentifier("workbenchStartBtn")
            } else {
                Button { model.showToast(startBlockerReason) } label: {
                    Text("开始萃取").font(.system(size: 14, weight: .semibold))
                        .foregroundColor(Theme.studioMuted(scheme))
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .background(Theme.actionIdleBg(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .accessibilityIdentifier("workbenchStartBtn")
            }
        }
    }

    private var presetStripHorizontal: some View {
        HStack(spacing: 10) {
            ForEach(1...4, id: \.self) { slot in presetQuickCard(slot: slot, compact: true) }
        }
    }

    private func presetQuickCard(slot: Int, compact: Bool) -> some View {
        let p = model.profileForSlot(slot)
        let selected = p?.id == profile.id
        let colors = [Theme.morandiDustyBlue, Theme.morandiSageGreen, Theme.morandiWarmOat, Theme.morandiSoftBlush]
        let letter = model.slotLabel(slot)
        return Button {
            tapPresetSlot(slot: slot, profile: p)
        } label: {
            HStack(spacing: 8) {
                MorandiChip(text: letter, color: colors[(slot - 1) % 4], fontSize: compact ? 12 : 13, size: compact ? 28 : 32, radius: 8)
                VStack(alignment: .leading, spacing: 2) {
                    Text("预设 \(letter)").font(.system(size: 9.5, weight: .medium)).foregroundColor(Theme.studioMuted(scheme))
                    Text(p?.name ?? "未设置").font(.system(size: compact ? 11.5 : 12.5, weight: .semibold)).foregroundColor(Theme.studioInk(scheme)).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { editSlotNumber = slot } label: {
                    Image(systemName: "ellipsis").font(.system(size: 12)).foregroundColor(Theme.studioMuted(scheme))
                        .padding(.horizontal, 4).padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 9).padding(.vertical, compact ? 7 : 10)
            .background(Theme.studioCard(scheme).opacity(selected ? 1 : 0.72))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(selected ? Color(hex: 0xA9BCE8) : Theme.studioBorder(scheme), lineWidth: selected ? 1.6 : 1))
        }
        .buttonStyle(.plain)
    }

    private func tapPresetSlot(slot: Int, profile p: BrewProfile?) {
        guard let p else { editSlotNumber = slot; return }
        if isLiveRunning || machine.isBrewingLikeState {
            model.showToast("萃取进行中不能切换预设曲线，请先停止")
            return
        }
        model.selectedProfileID = p.id
        model.touchRecentProfile(p.id)
        overrideProfile = nil
        resetPreviewAfterSwitch(clearSamples: true)
    }

    // MARK: - Layouts

    // Compact iPhone landscape: full curve area, zero crowding
    private var compactLandscapeBench: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(statusCaption == "萃取中" ? Theme.readyGreen : Theme.studioMuted(scheme)).frame(width: 7, height: 7)
                Text(profile.name).font(.system(size: 12.5, weight: .semibold)).foregroundColor(Theme.studioInk(scheme)).lineLimit(1)
                Text(statusCaption).font(.system(size: 10)).foregroundColor(Theme.studioMuted(scheme))
                Spacer(minLength: 4)
                Button { showSeriesSheet = true } label: {
                    Text("曲线 \(visibleSet.count)/5").font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.studioInk(scheme))
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(Theme.studioCard(scheme)).clipShape(Capsule())
                        .overlay(Capsule().stroke(Theme.studioBorder(scheme)))
                }
                .accessibilityIdentifier("curveSeriesToggleBtn")
                Button { showToolsMenu = true } label: {
                    Text("工具").font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.studioInk(scheme))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Theme.studioCard(scheme)).clipShape(Capsule())
                        .overlay(Capsule().stroke(Theme.studioBorder(scheme)))
                }
                .accessibilityIdentifier("extractionToolsBtn")
                Button {
                    if embeddedInHome { onExitEmbedded?() } else { model.isExtractionVisible = false }
                } label: {
                    Image(systemName: "arrow.left").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.studioMuted(scheme))
                        .frame(width: 26, height: 26).background(Theme.studioCard(scheme)).clipShape(Circle())
                }
            }

            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    legendRow
                    GeometryReader { g in
                        liveCurveChart(height: g.size.height)
                    }
                    HStack(spacing: 10) {
                        readoutDot(color: CurveMetric.pressure.color(scheme), label: String(format: "%.1fbar", machine.telemetry.pressureBar))
                        readoutDot(color: CurveMetric.water.color(scheme), label: String(format: "%.0fmL", max(0, machine.telemetry.volumeMl - (samples.first?.volume ?? 0))))
                        readoutDot(color: CurveMetric.temperature.color(scheme), label: String(format: "%.1f°C", machine.telemetry.brewTempC))
                        if !canStartNow && !isLiveRunning {
                            Text(startBlockerReason).font(.system(size: 9)).foregroundColor(Theme.studioMuted(scheme)).lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                VStack(spacing: 6) {
                    actionButtonsRowCompact
                    HStack(spacing: 6) {
                        Button { showBeanSheet = true } label: {
                            Text("选豆").font(.system(size: 11, weight: .medium)).foregroundColor(Theme.studioInk(scheme))
                                .frame(maxWidth: .infinity).frame(height: 26)
                                .background(Theme.studioCard(scheme)).clipShape(RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.studioBorder(scheme)))
                        }
                        Button { showManualSheet = true } label: {
                            Text("手动").font(.system(size: 11, weight: .medium)).foregroundColor(Theme.studioInk(scheme))
                                .frame(maxWidth: .infinity).frame(height: 26)
                                .background(Theme.studioCard(scheme)).clipShape(RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Theme.studioBorder(scheme)))
                        }
                    }
                    HStack {
                        Text("\(Int(profile.brewTempC))°C").font(.system(size: 10)).foregroundColor(Theme.studioMuted(scheme))
                        Spacer()
                        Text("目标 \(Int(profile.finishValue))mL").font(.system(size: 10)).foregroundColor(Theme.studioMuted(scheme))
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: 186)
            }
            .frame(maxHeight: .infinity)

            HStack(spacing: 8) {
                ForEach(1...4, id: \.self) { slot in compactSlotPill(slot: slot) }
            }
        }
        .padding(.horizontal, 12).padding(.top, embeddedInHome ? 4 : 8).padding(.bottom, 8)
    }

    private var actionButtonsRowCompact: some View {
        HStack(spacing: 6) {
            Button { showDoseSheet = true } label: {
                Text("调豆\(Int(model.settings.preparedDoseG.rounded()))g").font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Theme.studioInk(scheme))
                    .frame(height: 34).padding(.horizontal, 8)
                    .background(Theme.studioCard(scheme)).clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.studioBorder(scheme)))
            }
            if isLiveRunning || machine.isBrewingLikeState || stopping {
                Button { stopBrewNow() } label: {
                    Text(stopping ? "停止中" : "立即停止").font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white).frame(maxWidth: .infinity, minHeight: 34)
                        .background(Theme.stopRed).clipShape(RoundedRectangle(cornerRadius: 8))
                }
            } else {
                Button { if canStartNow { startBrew() } else { model.showToast(startBlockerReason) } } label: {
                    Text(isStarting ? "下发中" : (finished ? "再来一杯" : "开始萃取")).font(.system(size: 12, weight: .semibold))
                        .foregroundColor(canStartNow ? Theme.studioOnPrimary(scheme) : Theme.studioMuted(scheme))
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(canStartNow ? Theme.studioPrimary(scheme) : Theme.actionIdleBg(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .disabled(isStarting)
            }
        }
    }

    private func compactSlotPill(slot: Int) -> some View {
        let p = model.profileForSlot(slot)
        let selected = p?.id == profile.id
        let colors = [Theme.morandiDustyBlue, Theme.morandiSageGreen, Theme.morandiWarmOat, Theme.morandiSoftBlush]
        let letter = model.slotLabel(slot)
        return Button { tapPresetSlot(slot: slot, profile: p) } label: {
            HStack(spacing: 6) {
                MorandiChip(text: letter, color: colors[(slot - 1) % 4], fontSize: 10, size: 20, radius: 5)
                Text(p?.name ?? "未设置").font(.system(size: 10.5, weight: .medium)).foregroundColor(Theme.studioInk(scheme)).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(height: 30)
            .background(Theme.studioCard(scheme))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(selected ? Color(hex: 0xA9BCE8) : Theme.studioBorder(scheme), lineWidth: selected ? 1.5 : 1))
        }
        .buttonStyle(.plain)
    }

    private func landscapeBench(elapsed: Double) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                telemetryBar.frame(maxWidth: 540, alignment: .leading)
                Spacer(minLength: 4)
                chartControlButtons
            }

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    curveTitleBlock
                    GeometryReader { g in
                        liveCurveChart(height: g.size.height)
                    }
                    readoutsRow
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

                VStack(spacing: 8) {
                    benchSideSummaryCard
                    actionButtonsRow
                    HStack(spacing: 8) {
                        Button { showBeanSheet = true } label: {
                            Text("选豆").font(.system(size: 12, weight: .medium)).foregroundColor(Theme.studioInk(scheme))
                                .frame(maxWidth: .infinity).frame(height: 32)
                                .background(Theme.studioCard(scheme)).clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.studioBorder(scheme)))
                        }
                        Button { showManualSheet = true } label: {
                            Text("手动控制").font(.system(size: 12, weight: .medium)).foregroundColor(Theme.studioInk(scheme))
                                .frame(maxWidth: .infinity).frame(height: 32)
                                .background(Theme.studioCard(scheme)).clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.studioBorder(scheme)))
                        }
                    }
                    if !canStartNow, !isLiveRunning {
                        Text(startBlockerReason).font(.system(size: 10)).foregroundColor(Theme.studioMuted(scheme)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: 232)
            }
            .frame(maxHeight: .infinity)

            presetStripHorizontal
        }
        .padding(.horizontal, 14).padding(.top, embeddedInHome ? 2 : 10).padding(.bottom, 10)
    }

    private var benchSideSummaryCard: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("目标水量").font(.system(size: 10.5)).foregroundColor(Theme.studioMuted(scheme))
                Spacer()
                Text("\(Int(profile.finishValue)) mL").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundColor(Theme.studioInk(scheme))
            }
            HStack {
                Text("水温 / 时长").font(.system(size: 10.5)).foregroundColor(Theme.studioMuted(scheme))
                Spacer()
                Text("\(Int(profile.brewTempC))°C · ~\(profile.plannedWallDuration)s").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundColor(Theme.studioInk(scheme))
            }
            HStack {
                Text("压力安全上限").font(.system(size: 10.5)).foregroundColor(Theme.studioMuted(scheme))
                Spacer()
                Text("\(String(format: "%.1f", model.settings.maxAutoPressure)) bar").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundColor(Theme.pressureBlue)
            }
        }
        .padding(10)
        .background(Theme.studioCard(scheme)).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.studioBorder(scheme), lineWidth: 1))
    }

    private func portraitBench(elapsed: Double) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                telemetryBar
                HStack { Spacer(); chartControlButtons }
                curveTitleBlock
                liveCurveChart(height: 290)
                readoutsRow
                actionButtonsRow
                HStack(spacing: 8) {
                    Button { showBeanSheet = true } label: {
                        Text("选豆").font(.caption.weight(.medium)).foregroundColor(Theme.studioInk(scheme))
                            .frame(maxWidth: .infinity).frame(height: 36)
                            .background(Theme.studioCard(scheme)).clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.studioBorder(scheme)))
                    }
                    Button { showManualSheet = true } label: {
                        Text("手动定压 / 自由变压").font(.caption.weight(.medium)).foregroundColor(Theme.studioInk(scheme))
                            .frame(maxWidth: .infinity).frame(height: 36)
                            .background(Theme.studioCard(scheme)).clipShape(RoundedRectangle(cornerRadius: 9))
                            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.studioBorder(scheme)))
                    }
                }
                if !canStartNow && !isLiveRunning {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.caption2).foregroundColor(Theme.studioMuted(scheme))
                        Text(startBlockerReason).font(.caption2).foregroundColor(Theme.studioMuted(scheme))
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("预设槽位快捷切换").font(.caption.weight(.semibold)).foregroundColor(Theme.studioMuted(scheme))
                    ForEach(1...4, id: \.self) { s in presetQuickCard(slot: s, compact: false) }
                }
                if let shot = completedShot { reviewSection(shot) }
                Color.clear.frame(height: 24)
            }
            .padding(14)
        }
    }

    private func reviewSection(_ shot: ShotRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("本杯回顾").font(.subheadline.bold()).foregroundColor(Theme.studioInk(scheme))
                Spacer()
                Text("\(Int(shot.measuredYieldG.rounded()))g · \(Int(shot.durationS))s").font(.caption.monospacedDigit()).foregroundColor(Theme.studioMuted(scheme))
            }
            Button { Task { await triggerReview(for: shot) } } label: {
                HStack {
                    if isReviewLoading { ProgressView().scaleEffect(0.8) }
                    Text(isReviewLoading ? "AI 正在复盘…" : (reviewText.isEmpty ? "AI 复盘这一杯" : "重新生成复盘")).font(.caption.weight(.semibold))
                }
                .foregroundColor(Theme.pressureBlue)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Theme.pressureBlue.opacity(0.12)).clipShape(Capsule())
            }
            .disabled(isReviewLoading)
            if !reviewText.isEmpty {
                Text(reviewText).font(.caption).foregroundColor(Theme.studioInk(scheme)).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(Theme.studioCard(scheme)).clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.studioBorder(scheme), lineWidth: 1))
    }

    // MARK: - Safety gate & brew control (preserved verbatim semantics)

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
        if !hasMachine { return "请先连接 DATA-S 咖啡机（或开启演示模式预览）" }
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

    private func stopBrewNow() {
        stopping = true
        Task { @MainActor in
            try? await machine.stopBrewing()
            stopping = false
            finishCup(elapsed: Date().timeIntervalSince(startedAt))
        }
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
        lastFinishedDuration = max(1, elapsed)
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

    private func bindToMachineButton() {
        model.runAsyncAction("绑定曲线到机身按键", successText: "已绑定「\(profile.name)」到机身冲煮按键") {
            try await machine.bindProfileToShortcut(profile)
        }
    }

    private var referenceShot: ShotRecord? {
        let currentID = completedShot?.id
        return model.shots.filter { $0.samples.count >= 5 && $0.id != currentID }.sorted { $0.startedAt > $1.startedAt }.first
    }
}

// MARK: - Sheet: Curve x/5 selector (HOYI ChartSeriesSelector)
struct CurveSeriesToggleSheet: View {
    @Binding var visibleSet: Set<CurveMetric>
    @Binding var focusMetric: CurveMetric
    var samples: [BrewSample]
    var profile: BrewProfile
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationView {
            List {
                Section {
                    ForEach(CurveMetric.ordered) { m in
                        HStack(spacing: 12) {
                            Circle().fill(m.color(scheme)).frame(width: 11, height: 11)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(m.title).font(.subheadline.weight(.medium)).foregroundColor(Theme.studioInk(scheme))
                                Text("单位 \(m.unit)" + (focusMetric == m ? " · 当前左轴" : ""))
                                    .font(.caption2).foregroundColor(Theme.studioMuted(scheme))
                            }
                            Spacer()
                            Text(liveValueText(m)).font(.caption.monospacedDigit()).foregroundColor(m.color(scheme))
                            Button {
                                focusMetric = m
                            } label: {
                                Image(systemName: focusMetric == m ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(focusMetric == m ? m.color(scheme) : Theme.studioMuted(scheme))
                            }
                            .buttonStyle(.plain)
                            Toggle("", isOn: Binding(
                                get: { visibleSet.contains(m) },
                                set: { on in
                                    var next = visibleSet
                                    if on { next.insert(m) } else {
                                        guard next.count > 1 else { return }
                                        next.remove(m)
                                    }
                                    visibleSet = next
                                }
                            ))
                            .labelsHidden()
                            .tint(Theme.readyGreen)
                        }
                        .contentShape(Rectangle())
                    }
                    Text("点击圆圈可把该项设为左侧主刻度轴；至少保留 1 条曲线。官方规则：虚线为目标曲线，实线为实测曲线。")
                        .font(.caption).foregroundColor(Theme.studioMuted(scheme))
                } header: {
                    Text("显示曲线（即时生效）")
                }
                Section {
                    Button("恢复默认 4 条（压力 / 累计注水 / 流量 / 温度）") {
                        visibleSet = CurveMetric.defaultVisible
                        focusMetric = .pressure
                    }
                }
            }
            .navigationTitle("显示曲线")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }

    private func liveValueText(_ m: CurveMetric) -> String {
        guard let s = samples.last else { return "--" }
        switch m {
        case .pressure: return String(format: "%.1f bar", s.pressure)
        case .flow: return String(format: "%.1f mL/s", s.flow)
        case .water: return String(format: "%.0f mL", max(0, s.volume - (samples.first?.volume ?? 0)))
        case .temperature: return String(format: "%.1f °C", s.temp)
        case .yield: return String(format: "%.1f g", s.weight)
        }
    }
}

// MARK: - Sheet: Chart Tools
struct ExtractionToolsMenuSheet: View {
    @Binding var fixedAxes: Bool
    @Binding var showTargets: Bool
    @Binding var showStageLabels: Bool
    @Binding var initialTime: Double
    @Binding var showReferenceOverlay: Bool
    var hasReference: Bool
    @Binding var autoSetTemp: Bool
    var onOpenManual: () -> Void
    var onBindPhysicalButton: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var machine: MachineManager
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationView {
            List {
                Section("坐标轴与曲线显示") {
                    Toggle("固定坐标轴（压力 0-15 / 温度 80-100）", isOn: $fixedAxes)
                    Toggle("显示目标曲线（官方虚线）", isOn: $showTargets)
                    Toggle("显示阶段标签（#流量 mL/s · 水量）", isOn: $showStageLabels)
                    Picker("初始时间轴（秒）", selection: $initialTime) {
                        Text("30s").tag(30.0)
                        Text("40s").tag(40.0)
                        Text("60s").tag(60.0)
                        Text("90s").tag(90.0)
                        Text("120s").tag(120.0)
                    }
                    if hasReference {
                        Toggle("叠加历史上一杯参考曲线（细虚线）", isOn: $showReferenceOverlay)
                    }
                }
                Section("萃取设置") {
                    Toggle("开泵前自动设定目标水温", isOn: $autoSetTemp)
                    Button {
                        dismiss()
                        onOpenManual()
                    } label: {
                        Label("手动定压 / 自由变压 / 磨豆机控制", systemImage: "slider.horizontal.below.square.filled.and.square")
                    }
                    Button {
                        dismiss()
                        onBindPhysicalButton()
                    } label: {
                        Label("绑定当前曲线到机身物理按键", systemImage: "button.programmable")
                    }
                    Text("官方 DATA-S 支持把任意曲线绑定到机身冲煮头按键，绑好后在机器上按一下即可直接运行。")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .navigationTitle("图表与萃取工具")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}

// MARK: - Sheet: Dose & shot tuning (调豆 xxg)
struct DoseTuneSheet: View {
    var baseProfile: BrewProfile
    @Binding var overrideProfile: BrewProfile?
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var doseG: Double = 18
    @State private var waterMl: Double = 60
    @State private var tempC: Double = 92

    var body: some View {
        NavigationView {
            Form {
                Section("粉量（克）") {
                    HStack {
                        Text("当前粉量").foregroundColor(.secondary)
                        Spacer()
                        Text(String(format: "%.1f g", doseG)).font(.title3.bold().monospacedDigit())
                    }
                    Slider(value: $doseG, in: 12...24, step: 0.5)
                    Text("改粉量后会同步更新「今日豆单」默认粉量，并在下方按比例推荐泵水量。")
                        .font(.caption).foregroundColor(.secondary)
                }
                Section("本次萃取目标与水温") {
                    Stepper(value: $waterMl, in: 20...200, step: 2) {
                        HStack { Text("目标泵水量"); Spacer(); Text("\(Int(waterMl)) mL").monospacedDigit() }
                    }
                    Stepper(value: $tempC, in: 85...100, step: 1) {
                        HStack { Text("目标水温"); Spacer(); Text("\(Int(tempC)) °C").monospacedDigit() }
                    }
                    HStack(spacing: 10) {
                        ForEach([1.8, 2.0, 2.2, 2.5], id: \.self) { r in
                            Button("1:\(String(format: "%.1f", r))") {
                                // Out = r*dose; water in approx out + 1.8*dose absorbed
                                waterMl = (doseG * r + doseG * 1.8).rounded()
                            }
                            .font(.caption.weight(.medium))
                            .buttonStyle(.bordered)
                        }
                    }
                    Text("按粉层吸水约 1.8 mL/g 估算透粉所需泵水量，DATA-S 按实际泵水量自动停泵。")
                        .font(.caption).foregroundColor(.secondary)
                }
                Section {
                    Button("应用到本次萃取（不改曲线库）") {
                        model.settings.preparedDoseG = doseG
                        var p = baseProfile
                        p.finishKind = .volume
                        p.finishValue = waterMl
                        p.brewTempC = Int(tempC.rounded())
                        p.name = baseProfile.name
                        overrideProfile = p
                        dismiss()
                    }
                    if overrideProfile != nil {
                        Button("恢复曲线原始参数", role: .destructive) {
                            overrideProfile = nil
                            dismiss()
                        }
                    }
                    Button("另存为我的新曲线到曲线库") {
                        model.settings.preparedDoseG = doseG
                        var p = baseProfile
                        p.id = UUID()
                        p.finishKind = .volume
                        p.finishValue = waterMl
                        p.brewTempC = Int(tempC.rounded())
                        p.name = "\(baseProfile.name) \(Int(doseG))g"
                        model.saveUserProfile(p, select: true)
                        overrideProfile = nil
                        dismiss()
                    }
                } footer: {
                    Text("提示：「应用到本次」只在本次工作台临时生效；「另存为新曲线」会永久加入曲线库并选中。")
                }
            }
            .navigationTitle("调豆与出杯调整")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
        .onAppear {
            doseG = model.settings.preparedDoseG
            waterMl = (overrideProfile ?? baseProfile).finishKind == .volume ? (overrideProfile ?? baseProfile).finishValue : max(25, baseProfile.finishValue * 1.5)
            tempC = Double((overrideProfile ?? baseProfile).brewTempC)
        }
    }
}

// MARK: - Sheet: Rebind A/B/C/D slot
struct PresetSlotEditSheet: View {
    let slot: Int
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                Section("选择绑定到预设 \(model.slotLabel(slot)) 的曲线") {
                    ForEach(model.allProfiles) { p in
                        Button {
                            model.bindSlot(slot, profile: p)
                            dismiss()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(p.name).font(.subheadline.weight(.medium))
                                    Text("\(p.roastTag) · \(Int(p.brewTempC))°C · \(p.stages.count) 段").font(.caption2).foregroundColor(.secondary)
                                }
                                Spacer()
                                if model.profileForSlot(slot)?.id == p.id {
                                    Image(systemName: "checkmark").foregroundColor(.blue)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("更换预设槽 \(model.slotLabel(slot))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
}

private struct FlowTagRow: View {
    let tags: [String]
    let selected: Set<String>
    let onToggle: (String) -> Void
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tags.prefix(8), id: \.self) { tag in
                    let on = selected.contains(tag)
                    Button { onToggle(tag) } label: {
                        Text(tag)
                            .font(.caption2)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(on ? Theme.studioPrimary(scheme) : Theme.studioCard(scheme))
                            .foregroundColor(on ? Theme.studioOnPrimary(scheme) : Theme.studioMuted(scheme))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Theme.studioBorder(scheme), lineWidth: on ? 0 : 1))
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
    @Environment(\.colorScheme) private var scheme

    @State private var tab = 0
    @State private var manualSeconds: Double = 4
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
                Slider(value: $manualSeconds, in: 1...120, step: 1).tint(Theme.studioPrimary(scheme))
            }
            VStack(alignment: .leading) {
                Text("压力：\(String(format: "%.1f", manualBar)) bar").font(.subheadline.bold())
                Slider(value: $manualBar, in: 1...model.settings.maxAutoPressure, step: 0.2).tint(Theme.studioPrimary(scheme))
            }
            Button("开始定压萃取") {
                confirmText = "将在咖啡机上以 \(String(format: "%.1f", manualBar)) bar 运行 \(Int(manualSeconds)) 秒"
            }
            .buttonStyle(.borderedProminent).tint(Theme.studioPrimary(scheme)).frame(maxWidth: .infinity)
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
                }.tint(Theme.studioPrimary(scheme))
            }
            if machine.runStatus == .freeVariable {
                Button("停止自由萃取") { model.runAsyncAction("停止") { try await machine.stopBrewing() } }
                    .buttonStyle(.borderedProminent).tint(Theme.stopRed)
            } else {
                Button("启动自由模式") { model.runAsyncAction("自由模式启动") { try await machine.startFreeVariable(mode: freeMode, target: freeTarget) } }
                    .buttonStyle(.borderedProminent).tint(Theme.studioPrimary(scheme))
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
                    Slider(value: Binding(get: { Double(grindSize) }, set: { grindSize = Int($0) }), in: 0...600, step: 5).tint(Theme.studioPrimary(scheme))
                }
                VStack(alignment: .leading) {
                    Text("转速：\(grindRPM) RPM").font(.subheadline.bold())
                    Slider(value: Binding(get: { Double(grindRPM) }, set: { grindRPM = Int($0) }), in: 200...1000, step: 50).tint(Theme.studioPrimary(scheme))
                }
                Button("研磨单份剂量") {
                    model.runAsyncAction("研磨启动") { try await machine.runSingleDoseGrinder(size: grindSize, rpm: grindRPM) }
                }
                .buttonStyle(.borderedProminent).tint(Theme.studioPrimary(scheme))
                .disabled(!machine.isMockMode && machine.grinderStanding == nil)
                Text("真机要求磨豆机处于待机状态且桥接已连接。连接方法在「设置 → 咖啡机与安全保护」。")
                    .font(.caption2).foregroundStyle(Theme.muted)
            } else {
                Text("尚未连接磨豆机").font(.subheadline).foregroundStyle(Theme.muted)
                Button("去连接磨豆机") { model.runAsyncAction("开启磨豆机桥接") { try await machine.setGrinderBridgeEnabled(true) } }
                    .buttonStyle(.bordered).tint(Theme.studioPrimary(scheme))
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
            .background(Theme.studioPage(scheme))
            .onAppear {
                manualSeconds = machine.config.manualBrewTimeS
                manualBar = machine.config.manualBrewPressureBar
            }
            .navigationTitle("手动与设备控制")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .alert("确认启动手动萃取", isPresented: Binding(get: { confirmText != nil }, set: { if !$0 { confirmText = nil } })) {
                Button("取消", role: .cancel) { confirmText = nil }
                Button("开始", role: .destructive) {
                    confirmText = nil
                    model.runAsyncAction("手动定压启动") { try await machine.startManualBrew(timeS: manualSeconds, pressureBar: manualBar) }
                    dismiss()
                    model.isExtractionVisible = true
                }
            } message: { Text(confirmText ?? "") }
        }
    }
}
