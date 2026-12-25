// Studio (xBloom-style) Home screen ported 1:1 from OpenHOYI HomeFragment.kt (portrait branch),
// MachineHomeView.kt, HomePresetGrid.kt, HomeDirectPresetSlots.kt (GPL-2.0-only), bound to DATA-S.
import SwiftUI
import OpenDATACore

struct HomeView: View {
    var onSelectTab: (OHDest) -> Void

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @Environment(\.colorScheme) private var scheme

    @State private var showTodayBeanMenu = false
    @State private var slotManageTarget: Int? = nil
    @State private var freeVarMode: StagePriority = .pressure
    @AppStorage("opendata.home.viewMode") private var homeViewMode = "machine"

    private var hasMachine: Bool { machine.isConnected || machine.isMockMode }

    private var lastCurveProfile: BrewProfile? {
        model.shots.first?.profileSnapshot
    }

    private var homeModeSwitchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                Button {
                    homeViewMode = "machine"
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "gauge.medium").font(.system(size: 10, weight: .semibold))
                        Text("机器仪表盘").font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundColor(homeViewMode == "machine" ? Theme.studioOnPrimary(scheme) : Theme.studioMuted(scheme))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(homeViewMode == "machine" ? Theme.studioPrimary(scheme) : Color.clear)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                Button {
                    homeViewMode = "curves"
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "waveform.path.ecg").font(.system(size: 10, weight: .semibold))
                        Text("实时曲线图").font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundColor(homeViewMode == "curves" ? Theme.studioOnPrimary(scheme) : Theme.studioMuted(scheme))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(homeViewMode == "curves" ? Theme.studioPrimary(scheme) : Color.clear)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("homeCurveModeBtn")
            }
            .padding(2)
            .background(Theme.studioCard(scheme))
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Theme.studioBorder(scheme), lineWidth: 1))
            Spacer()
            Text(homeViewMode == "machine" ? "点预设卡进曲线工作台 · 开泵自动出曲线图" : "")
                .font(.system(size: 10)).foregroundColor(Theme.studioMuted(scheme))
        }
        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 2)
    }

    var body: some View {
        VStack(spacing: 0) {
            if homeViewMode == "curves" {
                ExtractionRunningView(embeddedInHome: true, onExitEmbedded: { homeViewMode = "machine" })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                homeModeSwitchBar
                GeometryReader { geo in
                    let isLand = geo.size.width > geo.size.height
                    let vTop: CGFloat = isLand ? 2 : 4
                    let vBot: CGFloat = isLand ? 8 : 16
                    ScrollView {
                        contentBody(size: geo.size)
                            .frame(minHeight: max(0, geo.size.height - vTop - vBot), alignment: .top)
                            .padding(EdgeInsets(top: vTop, leading: isLand ? 12 : 22, bottom: vBot, trailing: isLand ? 12 : 22))
                    }
                    .scrollIndicators(isLand ? .hidden : .visible)
                }
                .background(Theme.studioPage(scheme))
            }

            // HomeFragment emergencyStop: shown while shot active, pinned at bottom of Home
            if machine.isBrewingLikeState {
                Button {
                    Task { @MainActor in try? await machine.stopBrewing() }
                } label: {
                    Text("立即停止萃取")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 56)
                        .background(Theme.stopRed)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(EdgeInsets(top: 4, leading: 24, bottom: 12, trailing: 24))
                .background(Theme.studioPage(scheme))
            }
        }
        .background(Theme.studioPage(scheme))
        .sheet(isPresented: $showTodayBeanMenu) { TodayBeanMenuSheet(onOpenBeansTab: { showTodayBeanMenu = false; onSelectTab(.beans) }) }
        .onChange(of: machine.isBrewingLikeState) { brewing in
            if brewing { homeViewMode = "curves" }
        }
        .sheet(item: Binding(
            get: { slotManageTarget.map { SlotID(id: $0) } },
            set: { slotManageTarget = $0?.id }
        )) { wrapped in
            SlotManagerSheet(initialSlot: wrapped.id)
        }
    }

    // MARK: Portrait / Landscape (MachineHomeView.kt + HomeLandscapeBudget)
    @ViewBuilder
    private func contentBody(size: CGSize) -> some View {
        VStack(spacing: 0) {
            if let err = machine.errorBanner, !err.isEmpty {
                HStack(spacing: 8) {
                    Text(err).font(.caption).foregroundColor(Theme.dangerRed).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(10)
                .background(Theme.warningBg)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.bottom, 6)
            }

            if machine.telemetry.hasAlarm, let alarm = machine.telemetry.errorText {
                Text(alarm)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Theme.dangerRed)
                    .padding(.bottom, 6)
            }

            if size.width > size.height {
                landscapeBody(size: size)
            } else {
                portraitBody(size: size)
            }
        }
    }

    private func portraitBody(size: CGSize) -> some View {
        // MachineHomeView.onMeasure portrait: stackBoilers = contentWidthDp < 520; hero 164 / 204
        let innerW = size.width - 44
        let stackBoilers = innerW < 520
        return VStack(spacing: 0) {
            machineHeroView(compact: false)
                .frame(height: stackBoilers ? 232 : 240)
                .overlay(alignment: .topTrailing) {
                    todayMenuButton.padding(4)
                }
                .padding(.bottom, 10)

            if stackBoilers {
                VStack(spacing: 10) {
                    brewBoilerPanel(compact: false)
                    steamBoilerPanel(compact: false)
                }
            } else {
                HStack(spacing: 12) {
                    brewBoilerPanel(compact: false)
                    steamBoilerPanel(compact: false)
                }
            }

            presetGrid(wide: innerW >= 560)
                .padding(.top, 8)
        }
    }

    private func landscapeBody(size: CGSize) -> some View {
        // MachineHomeView.onMeasure + HomeLandscapeBudget.widths (compact = shortHome: height <= 520)
        let compact = size.height <= 520
        let pageSide: CGFloat = 12
        let vTop: CGFloat = compact ? 1 : 4
        let vBot: CGFloat = compact ? 8 : 16
        let contentW = max(0, size.width - pageSide * 2)

        // HomeLandscapeBudget.widths: outer / cardPadding / cardGap / imageGap
        let minDial = 180.0
        func fit(outer: CGFloat, pad: CGFloat, gap: CGFloat, imageGap: CGFloat, minImage: CGFloat) -> (outer: CGFloat, cardGap: CGFloat, imageGap: CGFloat, image: CGFloat, stacked: Bool) {
            let available = max(0, contentW - 2 * outer - imageGap)
            let boilerMin = 2 * (minDial + 2 * pad + 4) + gap
            let prefImage = available * 0.39
            let img = min(prefImage, max(0, available - boilerMin))
            return (outer, gap, imageGap, max(0, img), img < minImage)
        }
        let b: (outer: CGFloat, cardGap: CGFloat, imageGap: CGFloat, image: CGFloat, stacked: Bool) = {
            if compact { return fit(outer: 0, pad: 8, gap: 8, imageGap: 8, minImage: 128) }
            let roomy = fit(outer: 40, pad: 16, gap: 24, imageGap: 16, minImage: 160)
            if !roomy.stacked { return roomy }
            return fit(outer: 8, pad: 8, gap: 12, imageGap: 12, minImage: 160)
        }()

        let presetH: CGFloat = compact ? 48 : 72
        let presetGap: CGFloat = compact ? 8 : 12

        if b.stacked {
            return AnyView(
                VStack(spacing: compact ? 8 : 10) {
                    machineHeroView(compact: compact)
                        .frame(height: 180)
                        .overlay(alignment: .topTrailing) { todayMenuButton.padding(4) }
                    HStack(spacing: b.cardGap) {
                        brewBoilerPanel(compact: true)
                        steamBoilerPanel(compact: true)
                    }
                    machineModeFooter
                    presetStripLandscape(compact: compact)
                }
            )
        }

        let heroW = b.image
        let naturalRightH: CGFloat = (compact ? 167 : 228) + (compact ? 6 : 12) + (compact ? 36 : 52)
        let minRowH: CGFloat = max(naturalRightH, compact ? 200 : 260)
        let availRowH = size.height - vTop - vBot - presetGap - presetH
        let rowH = max(minRowH, availRowH)
        // Original non-compact hero fills measuredHeight (capped at 380); compact hero keeps Hero filled too so machine illustration is bold.
        let heroH = min(rowH, 380) * 0.99
        let imageGap = b.imageGap
        let cardGap: CGFloat = compact ? 8 : 12

        return AnyView(
            VStack(spacing: 0) {
                // MachineHomeView (boilerRow): HStack [Hero | rightColumn(Gravity.CENTER_VERTICAL)]
                HStack(alignment: .center, spacing: imageGap) {
                    machineHeroView(compact: compact)
                        .frame(width: heroW, height: heroH)
                        .overlay(alignment: .topTrailing) { todayMenuButton.padding(compact ? 2 : 4) }

                    VStack(spacing: 0) {
                        Spacer(minLength: 0)
                        HStack(spacing: cardGap) {
                            brewBoilerPanel(compact: compact)
                            steamBoilerPanel(compact: compact)
                        }
                        machineModeFooter
                            .padding(.top, compact ? 6 : 12)
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity)
                .frame(height: rowH)
                .padding(.horizontal, b.outer)

                // quickRow -> directPresets (HomePresetGrid STUDIO landscape, full width below boilerRow)
                presetStripLandscape(compact: compact)
                    .padding(.top, presetGap)
                    .padding(.horizontal, b.outer)
            }
        )
    }

    // HomeFragment modeGroup (STUDIO shortHome): surface card radius 12, border, 12/3/10/3 padding.
    // Bound to DATA-S real 自由变压/变流 capability (never writes HOYI lever 0x80/0x40 flags).
    private var machineModeFooter: some View {
        let running = machine.runStatus == .freeVariable
        return HStack(spacing: 8) {
            Text("机器模式")
                .font(.system(size: 12, weight: .regular))
                .foregroundColor(Theme.studioMuted(scheme))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)

            // Capsule segmented control (CurveEditorSegments STUDIO compact): 变压 / 变流
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.studioPage(scheme))
                GeometryReader { geo in
                    Capsule()
                        .fill(Theme.studioPrimary(scheme))
                        .frame(width: max(0, geo.size.width / 2 - 2.5), height: max(0, geo.size.height - 5))
                        .offset(x: freeVarMode == .flow ? geo.size.width / 2 + 0.5 : 2, y: 2.5)
                        .animation(.easeOut(duration: 0.17), value: freeVarMode)
                }
                HStack(spacing: 0) {
                    modeOptionButton("变压", value: .pressure)
                    modeOptionButton("变流", value: .flow)
                }
            }
            .frame(width: 116, height: 30)

            Button {
                if running {
                    model.runAsyncAction("停止自由萃取") { try await machine.stopBrewing() }
                } else {
                    let target = freeVarMode == .pressure ? 6.0 : 3.0
                    model.runAsyncAction("自由模式启动") { try await machine.startFreeVariable(mode: freeVarMode, target: target) }
                }
            } label: {
                Text(running ? "停止" : "启动")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(running ? Color.white : Theme.studioOnPrimary(scheme))
                    .frame(width: 56, height: 30)
                    .background(running ? Theme.stopRed : Theme.studioPrimary(scheme))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!hasMachine)
            .opacity(hasMachine ? 1 : 0.45)
        }
        .padding(EdgeInsets(top: 3, leading: 12, bottom: 3, trailing: 10))
        .background(Theme.studioCard(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.studioBorder(scheme), lineWidth: 1))
    }

    private func modeOptionButton(_ title: String, value: StagePriority) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.17)) { freeVarMode = value }
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(freeVarMode == value ? Theme.studioOnPrimary(scheme) : Theme.studioMuted(scheme))
                .frame(maxWidth: .infinity)
                .frame(height: 30)
        }
        .buttonStyle(.plain)
    }

    private func brewBoilerPanel(compact: Bool = false) -> some View {
        StudioBoilerPanel(
            heading: "冲泡锅炉",
            tempC: hasMachine ? machine.telemetry.brewTempC : nil,
            targetC: machine.config.brewTempTarget,
            pressureBar: hasMachine ? machine.telemetry.pressureBar : nil,
            boilerOn: machine.config.brewBoilerEnabled,
            enabled: hasMachine,
            onToggle: { on in
                model.runAsyncAction("冲泡锅炉开关") { try await machine.setBoiler(brewEnabled: on) }
            },
            onStep: { delta in
                let next = min(max(machine.config.brewTempTarget + delta, 85), 100)
                model.runAsyncAction("设定冲泡温度") { try await machine.setBrewTemperature(next) }
            },
            compact: compact
        )
    }

    private func steamBoilerPanel(compact: Bool = false) -> some View {
        StudioBoilerPanel(
            heading: "蒸汽锅炉",
            tempC: hasMachine ? machine.telemetry.steamTempC : nil,
            targetC: machine.config.steamTempTarget,
            pressureBar: nil,
            boilerOn: machine.config.steamBoilerEnabled,
            enabled: hasMachine,
            onToggle: { on in
                model.runAsyncAction("蒸汽锅炉开关") { try await machine.setBoiler(steamEnabled: on) }
            },
            onStep: { delta in
                let next = min(max(machine.config.steamTempTarget + delta, 105), 135)
                model.runAsyncAction("设定蒸汽温度") { try await machine.setSteamTemperature(next) }
            },
            compact: compact
        )
    }

    private func presetGrid(wide: Bool) -> some View {
        if wide {
            return AnyView(
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        presetTile(slot: 1)
                        presetTile(slot: 2)
                        presetTile(slot: 3)
                    }
                    HStack(spacing: 8) {
                        presetTile(slot: 4)
                        if lastCurveProfile != nil { presetLastTile } else { Color.clear.frame(maxWidth: .infinity).frame(height: 1) }
                        Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                    }
                }
            )
        }
        return AnyView(
            VStack(spacing: 5) {
                ForEach([0, 1], id: \.self) { rowIdx in
                    HStack(spacing: 7) {
                        presetTile(slot: rowIdx * 2 + 1)
                        presetTile(slot: rowIdx * 2 + 2)
                    }
                }
                if lastCurveProfile != nil {
                    presetLastTile
                        .padding(.top, 0)
                }
            }
        )
    }

    // HomePresetGrid STUDIO landscape: 4 standalone tiles A–D (showSlots lever=false, showLast=false), spacing 8, two-line label + name
    private func presetStripLandscape(compact: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(1...4, id: \.self) { s in
                landscapePresetTile(slot: s, compact: compact)
            }
        }
    }

    private func landscapePresetTile(slot: Int, compact: Bool) -> some View {
        let profile = model.profileForSlot(slot)
        let name = profile?.name ?? "选择曲线"
        let letter = model.slotLabel(slot)
        let chipColor: Color = {
            switch slot {
            case 1: return Theme.morandiDustyBlue
            case 2: return Theme.morandiSageGreen
            case 3: return Theme.morandiWarmOat
            default: return Theme.morandiSoftBlush
            }
        }()
        return Button {
            if let p = profile { model.openExtraction(profile: p) } else { onSelectTab(.curves) }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 4) {
                    MorandiChip(text: letter, color: chipColor, fontSize: compact ? 10.5 : 12, size: compact ? 20 : 26, radius: compact ? 6 : 7)
                    Spacer(minLength: 2)
                    Text("预设 \(letter)")
                        .font(.system(size: compact ? 11 : 12, weight: .medium))
                        .foregroundColor(Theme.studioMuted(scheme))
                        .lineLimit(1)
                }
                Text(name)
                    .font(.system(size: compact ? 12 : 14, weight: .semibold))
                    .foregroundColor(Theme.studioInk(scheme))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, compact ? 2 : 8)
            }
            .padding(EdgeInsets(top: compact ? 3 : 8, leading: compact ? 6 : 10, bottom: compact ? 3 : 10, trailing: compact ? 6 : 10))
            .frame(maxWidth: .infinity, minHeight: compact ? 48 : 66, alignment: .topLeading)
            .studioCardStyle(scheme: scheme, radius: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("绑定曲线到槽位 \(letter)") { slotManageTarget = slot }
            if profile != nil {
                Button("清除此槽位绑定", role: .destructive) { model.bindSlot(slot, profile: nil) }
            }
        }
    }

    // MARK: - Hero (MachineHomeView.createMachineHero STUDIO: VStack [badge, photo weight=1, hint capsule] + radial backdrop)
    private func machineHeroView(compact: Bool) -> some View {
        Button {
            model.presentAIChat()
        } label: {
            GeometryReader { geo in
                VStack(spacing: 0) {
                    HStack {
                        Text("DATA")
                            .font(.system(size: 11, weight: .bold))
                            .tracking(0.44)
                            .foregroundColor(Theme.studioMuted(scheme))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 16)
                    .padding(.bottom, 4)

                    Image("data_machine")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    Text("DATA.AI ↗")
                        .font(.system(size: compact ? 12 : 14, weight: .medium))
                        .foregroundColor(Theme.studioInk(scheme))
                        .padding(.horizontal, compact ? 10 : 12)
                        .frame(height: compact ? 24 : 30)
                        .background(Theme.studioCard(scheme))
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Theme.studioBorder(scheme), lineWidth: 1))
                        .padding(.top, 4)
                }
                .padding(EdgeInsets(
                    top: compact ? 4 : 10,
                    leading: compact ? 8 : 12,
                    bottom: compact ? 4 : 10,
                    trailing: compact ? 8 : 12
                ))
                .frame(width: geo.size.width, height: geo.size.height)
                .background(
                    RadialGradient(
                        gradient: Gradient(stops: scheme == .dark
                            ? [
                                .init(color: Color.white.opacity(0x20 / 255.0), location: 0.0),
                                .init(color: Color.white.opacity(0x08 / 255.0), location: 0.52),
                                .init(color: Color.clear, location: 1.0),
                            ]
                            : [
                                .init(color: Color.white.opacity(0xE0 / 255.0), location: 0.0),
                                .init(color: Color.white.opacity(0x55 / 255.0), location: 0.52),
                                .init(color: Color.white.opacity(0), location: 1.0),
                            ]),
                        center: UnitPoint(x: 0.48, y: 0.52),
                        startRadius: 0,
                        endRadius: max(geo.size.width, geo.size.height) * 0.56
                    )
                )
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("温豆季 DATA 咖啡机示意图，点击打开 DATA.AI")
    }

    private var todayMenuButton: some View {
        Button { showTodayBeanMenu = true } label: {
            ZStack {
                Circle()
                    .fill(Theme.studioCard(scheme))
                    .frame(width: 40, height: 40)
                    .opacity(0.72)
                    .shadow(color: Color.black.opacity(0.06), radius: 3, y: 1)
                StudioGlyph(kind: "todayMenu", color: Theme.studioMuted(scheme))
                    .frame(width: 22, height: 22)
            }
            .frame(width: 48, height: 48)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("今日豆单")
    }

    // MARK: - HomePresetGrid (Studio standalone tiles)
    private var presetGrid: some View {
        VStack(spacing: 5) {
            ForEach([0, 1], id: \.self) { rowIdx in
                HStack(spacing: 7) {
                    presetTile(slot: rowIdx * 2 + 1)
                    presetTile(slot: rowIdx * 2 + 2)
                }
            }
            if lastCurveProfile != nil {
                presetLastTile
                    .padding(.top, 0)
            }
        }
    }

    private func presetTile(slot: Int) -> some View {
        let profile = model.profileForSlot(slot)
        let name = profile?.name ?? "选择曲线"
        let letter = model.slotLabel(slot)
        let chipColor: Color = {
            switch slot {
            case 1: return Theme.morandiDustyBlue
            case 2: return Theme.morandiSageGreen
            case 3: return Theme.morandiWarmOat
            default: return Theme.morandiSoftBlush
            }
        }()

        return Button {
            if let p = profile {
                model.openExtraction(profile: p)
            } else {
                onSelectTab(.curves)
            }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    MorandiChip(text: letter, color: chipColor, fontSize: 12)
                    Text("预设 \(letter)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Theme.studioMuted(scheme))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .lineLimit(1)
                }
                Text(name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.studioInk(scheme))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.top, 8)
            }
            .padding(EdgeInsets(top: 5, leading: 12, bottom: 8, trailing: 12))
            .frame(maxWidth: .infinity, minHeight: 65, alignment: .topLeading)
            .studioCardStyle(scheme: scheme, radius: 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("绑定曲线到槽位 \(letter)") { slotManageTarget = slot }
            if profile != nil {
                Button("清除此槽位绑定", role: .destructive) { model.bindSlot(slot, profile: nil) }
            }
        }
    }

    private var presetLastTile: some View {
        let p = lastCurveProfile
        return Button {
            if let p { model.openExtraction(profile: p) } else { onSelectTab(.curves) }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    MorandiChip(text: "↺", color: Theme.morandiLastChip, fontSize: 13)
                    Text("复用上一杯")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Theme.studioMuted(scheme))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .lineLimit(1)
                }
                Text(p?.name ?? "未配置")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(Theme.studioInk(scheme))
                    .lineLimit(1)
                    .padding(.top, 8)
            }
            .padding(EdgeInsets(top: 5, leading: 12, bottom: 8, trailing: 12))
            .frame(maxWidth: .infinity, minHeight: 65, alignment: .topLeading)
            .studioCardStyle(scheme: scheme, radius: 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct SlotID: Identifiable {
    let id: Int
}

struct MorandiChip: View {
    let text: String
    let color: Color
    var fontSize: CGFloat = 12
    var size: CGFloat = 26
    var radius: CGFloat = 7

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .bold))
            .foregroundColor(Color(hex: 0x101214, alpha: 0xC8 / 255.0))
            .frame(width: size, height: size)
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct TodayBeanMenuSheet: View {
    var onOpenBeansTab: () -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("今日豆单")
                        .font(.system(size: 24, weight: .medium))
                        .foregroundColor(Theme.studioInk(scheme))

                    if let b = model.preparedBean {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(b.name).font(.headline).foregroundColor(Theme.studioInk(scheme))
                            Text("\(b.roaster.isEmpty ? "豆仓" : b.roaster) · \(b.roastLevel) · 余 \(Int(b.remainingGrams))g")
                                .font(.caption).foregroundColor(Theme.studioMuted(scheme))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .studioCardStyle(scheme: scheme)
                    } else {
                        Text("尚未指定本杯咖啡豆").font(.subheadline).foregroundColor(Theme.studioMuted(scheme))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .studioCardStyle(scheme: scheme)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("选择豆仓批次").font(.subheadline.bold()).foregroundColor(Theme.studioInk(scheme))
                        ForEach(model.beanBatches) { bean in
                            Button {
                                model.prepareBean(bean, doseG: model.settings.preparedDoseG)
                            } label: {
                                HStack {
                                    Text(bean.name).font(.subheadline).foregroundColor(Theme.studioInk(scheme))
                                    Spacer()
                                    if model.preparedBean?.id == bean.id {
                                        Image(systemName: "checkmark.circle.fill").foregroundColor(Theme.studioPrimary(scheme))
                                    }
                                }
                                .padding(.vertical, 8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .studioCardStyle(scheme: scheme)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("本杯粉量：\(String(format: "%.1f", model.settings.preparedDoseG)) g").font(.subheadline.bold())
                        Slider(value: Binding(get: { model.settings.preparedDoseG }, set: { model.settings.preparedDoseG = $0 }), in: 10...30, step: 0.5)
                            .tint(Theme.studioPrimary(scheme))
                    }
                    .studioCardStyle(scheme: scheme)

                    Button("去豆仓台账管理 ›") { onOpenBeansTab() }
                        .font(.subheadline.bold())
                        .foregroundColor(Theme.studioPrimary(scheme))
                }
                .padding(18)
            }
            .background(Theme.studioPage(scheme))
            .navigationTitle("今日豆单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}

struct SlotManagerSheet: View {
    var initialSlot: Int = 1
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("快捷预设 A–D 绑定（保存在本地 App，不写机器）") {
                    ForEach(1...4, id: \.self) { slot in
                        Picker("预设 \(model.slotLabel(slot))", selection: Binding(
                            get: { model.profileForSlot(slot)?.id.uuidString ?? "empty" },
                            set: { newVal in
                                if newVal == "empty" {
                                    model.bindSlot(slot, profile: nil)
                                } else if let p = model.allProfiles.first(where: { $0.id.uuidString == newVal }) {
                                    model.bindSlot(slot, profile: p)
                                }
                            }
                        )) {
                            Text("空槽").tag("empty")
                            ForEach(model.allProfiles) { p in Text(p.name).tag(p.id.uuidString) }
                        }
                    }
                }
            }
            .navigationTitle("槽位绑定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
