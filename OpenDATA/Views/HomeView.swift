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

    private var hasMachine: Bool { machine.isConnected || machine.isMockMode }

    private var lastCurveProfile: BrewProfile? {
        model.shots.first?.profileSnapshot
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ScrollView {
                    contentBody(size: geo.size)
                        .padding(EdgeInsets(top: 4, leading: geo.size.width > geo.size.height ? 12 : 22, bottom: 16, trailing: geo.size.width > geo.size.height ? 12 : 22))
                }
            }
            .background(Theme.studioPage(scheme))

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
            HStack {
                Spacer(minLength: 0)
                todayMenuButton
            }
            .frame(height: 48)
            .padding(.bottom, 2)

            machineHero
                .frame(height: stackBoilers ? 164 : 204)
                .padding(.bottom, 12)

            if stackBoilers {
                VStack(spacing: 10) {
                    brewBoilerPanel
                    steamBoilerPanel
                }
            } else {
                HStack(spacing: 12) {
                    brewBoilerPanel
                    steamBoilerPanel
                }
            }

            presetGrid(wide: innerW >= 560)
                .padding(.top, 8)
        }
    }

    private func landscapeBody(size: CGSize) -> some View {
        // HomeLandscapeBudget.widths (compact = height <= 520)
        let compact = size.height <= 520
        let hPad: CGFloat = 12
        let contentW = max(0, size.width - hPad * 2)
        let outer: CGFloat = 0
        let cardGap: CGFloat = compact ? 8 : 12
        let imageGap: CGFloat = compact ? 8 : 16
        let available = max(0, contentW - 2 * outer - imageGap)
        let minDial = 180.0
        let cardPad = compact ? 8.0 : 16.0
        let boilerMinimum = 2 * (minDial + 2 * cardPad + 4) + Double(cardGap)
        let prefImage = available * 0.39
        let budgetImage = min(prefImage, max(0, available - boilerMinimum))
        let minImage = compact ? 128.0 : 160.0
        let stacked = budgetImage < minImage

        if stacked {
            return AnyView(
                VStack(spacing: 8) {
                    machineHero.frame(height: 188)
                    HStack(spacing: 8) { brewBoilerPanel; steamBoilerPanel }
                    presetStripCompact
                }
            )
        }

        let heroW = max(128, min(CGFloat(budgetImage), contentW * 0.42))
        let rightW = max(0, contentW - heroW - imageGap)
        let stackCards = (rightW - cardGap) / 2 < 198
        let rightHeight: CGFloat = (compact ? 232 : 232) + (compact ? 62 : 70)

        return AnyView(
            HStack(alignment: .top, spacing: imageGap) {
                machineHero
                    .frame(width: heroW, height: max(232, rightHeight))
                    .overlay(alignment: .topTrailing) {
                        todayMenuButton.padding(2)
                    }
                VStack(spacing: compact ? 6 : 10) {
                    if stackCards {
                        VStack(spacing: 8) { brewBoilerPanel; steamBoilerPanel }
                    } else {
                        HStack(spacing: cardGap) { brewBoilerPanel; steamBoilerPanel }
                    }
                    presetStripCompact
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(.horizontal, outer)
        )
    }

    private var brewBoilerPanel: some View {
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
            }
        )
    }

    private var steamBoilerPanel: some View {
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
            }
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

    // HomeLandscapeBudget.Presets: minimumHeight 48 compact shortcut row
    private var presetStripCompact: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(1...4, id: \.self) { s in
                    compactPresetTile(slot: s)
                }
                if lastCurveProfile != nil {
                    compactLastTile
                }
            }
        }
    }

    private func compactPresetTile(slot: Int) -> some View {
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
            HStack(spacing: 7) {
                MorandiChip(text: letter, color: chipColor, fontSize: 11)
                Text(name)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.studioInk(scheme))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(width: 132, height: 48, alignment: .leading)
            .studioCardStyle(scheme: scheme, radius: 12)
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

    private var compactLastTile: some View {
        Button {
            if let p = lastCurveProfile { model.openExtraction(profile: p) } else { onSelectTab(.curves) }
        } label: {
            HStack(spacing: 7) {
                MorandiChip(text: "↺", color: Theme.morandiLastChip, fontSize: 12)
                Text(lastCurveProfile?.name ?? "未配置")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.studioInk(scheme))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(width: 140, height: 48, alignment: .leading)
            .studioCardStyle(scheme: scheme, radius: 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Hero (MachineHomeView.createMachineHero Studio portrait)
    private var machineHero: some View {
        Button {
            model.presentAIChat()
        } label: {
            VStack(alignment: .center, spacing: 0) {
                HStack {
                    Text("DATA")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.44)
                        .foregroundColor(Theme.studioMuted(scheme))
                    Spacer(minLength: 0)
                }
                .padding(.bottom, 4)

                Image("data_machine")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                Text("DATA.AI ↗")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(Theme.studioInk(scheme))
                    .padding(.horizontal, 15)
                    .frame(height: 30)
                    .background(Theme.studioCard(scheme))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Theme.studioBorder(scheme), lineWidth: 1))
                    .padding(.top, 4)
            }
            .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            .background(
                RadialGradient(
                    colors: scheme == .dark
                        ? [Color.white.opacity(0x20 / 255.0), Color.white.opacity(0x08 / 255.0), Color.clear]
                        : [Color.white.opacity(0xE0 / 255.0), Color.white.opacity(0x55 / 255.0), Color.white.opacity(0)],
                    center: UnitPoint(x: 0.48, y: 0.52),
                    startRadius: 8,
                    endRadius: 185
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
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

    var body: some View {
        Text(text)
            .font(.system(size: fontSize, weight: .bold))
            .foregroundColor(Color(hex: 0x101214, alpha: 0xC8 / 255.0))
            .frame(width: 26, height: 26)
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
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
