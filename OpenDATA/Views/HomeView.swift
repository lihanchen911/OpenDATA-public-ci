// Home screen structure adapted from OpenHOYI HomeFragment.kt, HomeDirectPresetSlots.kt,
// HomePresetGrid.kt, HomeConnectBanner.kt (GPL-2.0), bound to Wendougee DATA-S.
import SwiftUI
import OpenDATACore

struct HomeView: View {
    var onSelectTab: (OHDest) -> Void

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @EnvironmentObject private var scale: DirectScaleManager
    @Environment(\.colorScheme) private var scheme

    @State private var showManualSheet = false
    @State private var showSlotManager = false
    @State private var showClosedLoopSheet = false
    @State private var boilerBusy = false
    @State private var recoveryDismissed = false

    private var accentKey: OHThemeKey { OHThemeKey.fromStored(model.settings.accentName) }

    private var todayCount: Int {
        let cal = Calendar.current
        return model.shots.filter { cal.isDateInToday($0.startedAt) }.count
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                headerRow
                quickStatusStrip

                if machine.telemetry.hasAlarm { alarmBanner }
                if showRecoveryCard { recoveryCard }
                if !machine.isConnected { connectBanner }
                else { connectedStrip }

                boilerDialsRow
                machineModeRow
                presetGridSection
                recentRow
                currentCurveBrewCard

                HStack(spacing: 10) {
                    Button { showManualSheet = true } label: {
                        Label("手动与自由控制", systemImage: "dial.high")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered)
                    Button { showClosedLoopSheet = true } label: {
                        Label("自动闭环调参", systemImage: "arrow.triangle.2.circlepath")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 10)
                    }
                    .buttonStyle(.bordered).tint(accentKey.accent)
                }

                if machine.isBrewingLikeState {
                    Button {
                        model.runAsyncAction("停止萃取") { try await machine.stopBrewing() }
                    } label: {
                        HStack {
                            Image(systemName: "stop.fill")
                            Text("立即停止萃取").font(.headline.bold())
                        }
                        .foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(Theme.stopRed).clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    Button("查看实时萃取曲线") { model.isExtractionVisible = true }
                        .font(.caption).foregroundStyle(accentKey.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .background(Theme.pageBg(for: scheme))
        .sheet(isPresented: $showManualSheet) { ManualControlSheet() }
        .sheet(isPresented: $showSlotManager) { SlotManagerSheet() }
        .sheet(isPresented: $showClosedLoopSheet) {
            NavigationStack { ClosedLoopView() }
        }
    }

    private var showRecoveryCard: Bool {
        guard !recoveryDismissed else { return false }
        return !machine.isMockMode && machine.lastUploadSummary != "尚未下发曲线" && !machine.lastUploadVerified
    }

    private var headerRow: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text("DATA-S").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(Theme.textInk(for: scheme))
                HStack(spacing: 6) {
                    Circle().fill(machine.isConnected ? Theme.readyGreen : Color(hex: 0xB8C1C8)).frame(width: 8, height: 8)
                    Text(machine.isConnected ? (machine.isMockMode ? "演示机已就绪" : "咖啡机已连接") : machine.centralStateText)
                        .font(.caption).foregroundStyle(Theme.mutedInk(for: scheme))
                }
            }
            Spacer()
            Button { model.presentAIChat() } label: {
                ZStack {
                    Circle().fill(accentKey.selectedBg).frame(width: 44, height: 44)
                    OHVectorIcon(name: "settings_category_ai", color: accentKey.accent).frame(width: 22, height: 22)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("打开 AI 助手")
            Button { onSelectTab(.settings) } label: {
                ZStack {
                    Circle().fill(Theme.surface(for: scheme)).frame(width: 40, height: 40)
                    Image(systemName: "gearshape").font(.system(size: 19)).foregroundStyle(Theme.mutedInk(for: scheme))
                }
            }
            .buttonStyle(.plain)
        }
    }

    private var quickStatusStrip: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "cup.and.saucer").foregroundStyle(accentKey.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("今日萃取").font(.caption2).foregroundStyle(Theme.mutedInk(for: scheme))
                    Text("\(todayCount) 杯").font(.subheadline.bold()).foregroundStyle(Theme.textInk(for: scheme))
                }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface(for: scheme)).clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.borderColor(for: scheme), lineWidth: 1))

            Button { onSelectTab(.beans) } label: {
                HStack(spacing: 8) {
                    OHVectorIcon(name: "nav_beans", color: accentKey.accent).frame(width: 20, height: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("当前豆子").font(.caption2).foregroundStyle(Theme.mutedInk(for: scheme))
                        Text(model.preparedBean?.name ?? "未准备豆子").font(.subheadline.bold()).lineLimit(1)
                            .foregroundStyle(Theme.textInk(for: scheme))
                    }
                    Spacer(minLength: 2)
                    Image(systemName: "chevron.right").font(.caption2).foregroundStyle(Theme.muted)
                }
                .padding(10).frame(maxWidth: .infinity)
                .background(Theme.surface(for: scheme)).clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.borderColor(for: scheme), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    private var alarmBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: 0xD97706))
            VStack(alignment: .leading, spacing: 3) {
                Text("机器报警：\(machine.telemetry.errorText ?? "请检查机器")").font(.subheadline.bold())
                Text("请先排除缺水或故障并确认报警消除后再启动萃取。").font(.caption).foregroundStyle(Theme.mutedInk(for: scheme))
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warningBg).overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.warningBorder, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var recoveryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("上次曲线写入未完成回读确认").font(.subheadline.bold())
                Spacer()
                Button("忽略") { recoveryDismissed = true }.font(.caption)
            }
            Text(machine.lastUploadSummary).font(.caption).foregroundStyle(Theme.mutedInk(for: scheme))
            HStack(spacing: 10) {
                Button("重新下发并回读校验") {
                    let p = model.selectedProfile
                    model.runAsyncAction("回读重试") { _ = try await machine.uploadProfile(p) }
                }
                .buttonStyle(.borderedProminent).tint(accentKey.accent).font(.caption)
                Text("写入后必须收到机器回执才允许自动启动").font(.caption2).foregroundStyle(Theme.muted)
            }
        }
        .cardStyle()
    }

    private var connectBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                OHVectorIcon(name: "ic_device_espresso_machine", color: accentKey.accent).frame(width: 26, height: 26)
                Text("连接温豆季 DATA-S").font(.headline).foregroundStyle(Theme.textInk(for: scheme))
                Spacer()
                if machine.isScanning { ProgressView().scaleEffect(0.8) }
            }
            Text("请确保咖啡机已开机，并退出温豆季官方 App 的蓝牙连接。").font(.caption).foregroundStyle(Theme.mutedInk(for: scheme))
            HStack(spacing: 10) {
                Button {
                    if machine.isScanning { machine.stopScan() } else { machine.startScan() }
                } label: {
                    Text(machine.isScanning ? "停止扫描" : "扫描咖啡机").font(.subheadline.bold()).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent).tint(accentKey.accent)
                Toggle("演示模式", isOn: Binding(
                    get: { model.settings.isMockMode },
                    set: { v in model.settings.isMockMode = v; machine.setMockMode(v) }
                ))
                .tint(accentKey.accent).font(.caption).frame(width: 112)
            }
            ForEach(machine.discovered.prefix(4)) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textInk(for: scheme))
                        Text("信号 \(item.rssi) dBm · \(item.isLikelyData ? "疑似 DATA 系列" : "通用设备")").font(.caption2).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Button("连接") { machine.connect(peripheralID: item.id) }
                        .buttonStyle(.bordered).tint(accentKey.accent).font(.caption)
                }
                .padding(8).background(Theme.softCard.opacity(0.6)).clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .cardStyle()
    }

    private var connectedStrip: some View {
        VStack(spacing: 8) {
            HStack {
                Text(machine.isMockMode ? "演示 DATA-S" : machine.connectedDeviceName).font(.subheadline.bold()).foregroundStyle(Theme.textInk(for: scheme))
                Spacer()
                Text("固件 \(machine.firmwareVersion.map(String.init) ?? "—") · \(machine.effectiveFormat.rawValue == "packed" ? "压缩格式" : "经典格式")")
                    .font(.caption2).foregroundStyle(Theme.mutedInk(for: scheme))
                Button("断开") { machine.disconnect() }.font(.caption)
            }
            HStack(spacing: 16) {
                HStack {
                    Text("缺水保护").font(.caption).foregroundStyle(Theme.mutedInk(for: scheme))
                    OHCompactSwitch(isOn: machine.config.waterAlarmEnabled, onTint: accentKey.switchOn, width: 32, height: 19) {
                        model.runAsyncAction("缺水保护设置") { try await machine.setWaterAlarmEnabled(!machine.config.waterAlarmEnabled) }
                    }
                }
                HStack {
                    Text("全速加热").font(.caption).foregroundStyle(Theme.mutedInk(for: scheme))
                    OHCompactSwitch(isOn: machine.config.heatingModeFullSpeed, onTint: accentKey.switchOn, width: 32, height: 19) {
                        model.runAsyncAction("加热模式设置") { try await machine.setHeatingFullSpeed(!machine.config.heatingModeFullSpeed) }
                    }
                }
                Spacer()
                Text("秤：\(machine.connectedScaleName != nil ? "机身桥" : (scale.isConnected ? "直连秤" : "未连接"))")
                    .font(.caption2).foregroundStyle(Theme.muted)
            }
        }
        .cardStyle()
    }

    private var boilerDialsRow: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 4) {
                BoilerTemperatureDial(
                    heading: "冲泡锅炉",
                    current: machine.telemetry.brewTempC > 1 ? machine.telemetry.brewTempC : nil,
                    target: Double(machine.config.brewTempTarget),
                    bottomLine: machine.config.brewBoilerEnabled ? String(format: "压力 %.1f bar", machine.telemetry.pressureBar) : "加热已关闭",
                    isOn: machine.config.brewBoilerEnabled,
                    steam: false,
                    accent: accentKey,
                    busy: boilerBusy,
                    onToggle: { on in
                        runBoilerWrite { try await machine.setBoiler(brewEnabled: on) }
                    },
                    onStep: { delta in
                        let next = min(100, max(85, machine.config.brewTempTarget + delta))
                        runBoilerWrite { try await machine.setBrewTemperature(next) }
                    }
                )
            }
            .cardStyle()

            VStack(spacing: 4) {
                BoilerTemperatureDial(
                    heading: "蒸汽锅炉",
                    current: (machine.config.steamBoilerEnabled || machine.telemetry.steamTempC > 45) ? machine.telemetry.steamTempC : nil,
                    target: Double(machine.config.steamTempTarget),
                    bottomLine: machine.config.steamBoilerEnabled ? "蒸汽锅炉已开启" : "蒸汽锅炉关闭",
                    isOn: machine.config.steamBoilerEnabled,
                    steam: true,
                    accent: accentKey,
                    busy: boilerBusy,
                    onToggle: { on in
                        runBoilerWrite { try await machine.setBoiler(steamEnabled: on) }
                    },
                    onStep: { delta in
                        let next = min(135, max(105, machine.config.steamTempTarget + delta))
                        runBoilerWrite { try await machine.setSteamTemperature(next) }
                    }
                )
            }
            .cardStyle()
        }
    }

    private func runBoilerWrite(_ work: @escaping () async throws -> Void) {
        guard !boilerBusy else { return }
        boilerBusy = true
        Task { @MainActor in
            defer { boilerBusy = false }
            do { try await work() }
            catch { model.showToast("温度/锅炉设置失败：\(error.localizedDescription)") }
        }
    }

    private var machineModeRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("机器模式").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mutedInk(for: scheme))
            HStack(spacing: 8) {
                modeChip(title: "手动定压", icon: "gauge.medium") { showManualSheet = true }
                modeChip(title: "自由变压/流", icon: "waveform.path") { showManualSheet = true }
                modeChip(title: "冲洗", icon: "drop") { runCleaning() }
            }
            if !machine.isConnected {
                Text("连接咖啡机（或开启演示模式）后可调整锅炉目标并启动萃取").font(.caption2).foregroundStyle(Theme.muted)
            }
        }
        .cardStyle()
    }

    private func modeChip(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 17)).foregroundStyle(accentKey.accent)
                Text(title).font(.caption.weight(.medium)).foregroundStyle(Theme.textInk(for: scheme))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .background(Theme.softCard).clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .disabled(!machine.isConnected)
        .opacity(!machine.isConnected ? 0.5 : 1)
    }

    private func runCleaning() {
        guard machine.isConnected else { model.showToast("请先连接咖啡机"); return }
        model.runAsyncAction("冲洗/清洁") { try await machine.startCleaning() }
    }

    private var presetGridSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("快捷预设").font(.headline).foregroundStyle(Theme.textInk(for: scheme))
                Text("A–D").font(.caption.bold()).foregroundStyle(accentKey.accent)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(accentKey.selectedBg).clipShape(Capsule())
                Spacer()
                Button("管理槽位") { showSlotManager = true }.font(.caption)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(1...4, id: \.self) { slot in
                    let prof = model.profileForSlot(slot)
                    PresetSlotCard(
                        letter: model.slotLabel(slot),
                        profile: prof,
                        isSelected: prof != nil && model.selectedProfileID == prof?.id,
                        accent: accentKey,
                        onSelect: {
                            guard let p = prof else { showSlotManager = true; return }
                            model.selectedProfileID = p.id
                        },
                        onBrew: {
                            guard let p = prof else { showSlotManager = true; return }
                            model.selectedProfileID = p.id
                            model.brewPrepProfile = p
                        }
                    )
                }
            }
        }
    }

    private var recentRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("最近使用").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mutedInk(for: scheme))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(model.recentProfiles.prefix(4)) { p in
                        Button { model.selectedProfileID = p.id } label: {
                            HStack(spacing: 6) {
                                Text(p.name).font(.caption.weight(.medium)).lineLimit(1)
                                if model.selectedProfileID == p.id { Image(systemName: "checkmark.circle.fill").font(.caption) }
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(model.selectedProfileID == p.id ? accentKey.selectedBg : Theme.softCard)
                            .foregroundStyle(model.selectedProfileID == p.id ? accentKey.accent : Theme.ink)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var currentCurveBrewCard: some View {
        let p = model.selectedProfile
        return VStack(spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("已选曲线").font(.caption).foregroundStyle(Theme.mutedInk(for: scheme))
                    Text(p.name).font(.title3.bold()).foregroundStyle(Theme.textInk(for: scheme))
                    Text("\(p.brewTempC)°C · 目标 \(Int(p.finishValue))\(p.finishKind == .weight ? "g" : "mL") · \(p.stages.count) 阶段 · 约 \(Int(p.totalDuration))s")
                        .font(.caption).foregroundStyle(Theme.mutedInk(for: scheme))
                }
                Spacer()
                Button { onSelectTab(.curves) } label: { Image(systemName: "chevron.right").foregroundStyle(Theme.muted) }
                    .buttonStyle(.plain)
            }
            StageSparkline(profile: p, color: accentKey.accent, height: 38)
            Button { model.brewPrepProfile = p } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                    Text("开始萃取").font(.headline.bold())
                    Image(systemName: "arrow.right")
                }
                .foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(machine.isConnected ? accentKey.accent : Color(hex: 0xB9C2C0))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(!machine.isConnected)
            if !machine.isConnected {
                Text("连接机器后即可下发并启动；可先开启上方「演示模式」体验完整流程").font(.caption2).foregroundStyle(Theme.muted)
            }
        }
        .cardStyle()
    }
}

struct PresetSlotCard: View {
    var letter: String
    var profile: BrewProfile?
    var isSelected: Bool
    var accent: OHThemeKey
    var onSelect: () -> Void
    var onBrew: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(letter).font(.caption.bold()).foregroundStyle(isSelected ? .white : accent.accent)
                    .frame(width: 24, height: 24).background(isSelected ? accent.accent : accent.selectedBg).clipShape(Circle())
                Spacer()
                if let p = profile {
                    Button(action: onBrew) {
                        Image(systemName: "play.circle.fill").font(.title3).foregroundStyle(accent.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("萃取 \(p.name)")
                } else {
                    Text("未绑定").font(.caption2).foregroundStyle(Theme.muted)
                }
            }
            Text(profile?.name ?? "空槽位 · 点击绑定")
                .font(.subheadline.bold()).lineLimit(1).foregroundStyle(Theme.ink)
            if let p = profile {
                StageSparkline(profile: p, color: accent.accent, height: 28)
                Text("\(p.brewTempC)°C · \(Int(p.finishValue))\(p.finishKind == .weight ? "g" : "mL")")
                    .font(.caption2).foregroundStyle(Theme.muted)
            } else {
                RoundedRectangle(cornerRadius: 6).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(Theme.border).frame(height: 34)
                Text("点此选择曲线").font(.caption2).foregroundStyle(accent.accent)
            }
        }
        .padding(12)
        .background(isSelected ? accent.selectedBg : Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(isSelected ? accent.accent : Theme.border, lineWidth: isSelected ? 1.5 : 1))
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }
}

struct SlotManagerSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(1...4, id: \.self) { slot in
                        HStack {
                            Text(model.slotLabel(slot)).font(.headline).foregroundStyle(Theme.accent(model.settings.accentName))
                                .frame(width: 28, height: 28).background(Theme.selectedSoft).clipShape(Circle())
                            Picker("槽位 \(model.slotLabel(slot))", selection: Binding(
                                get: { model.settings.presetSlots.count >= slot ? model.settings.presetSlots[slot - 1] : "empty" },
                                set: { newVal in
                                    guard let p = model.allProfiles.first(where: { $0.id.uuidString == newVal }) else {
                                        model.bindSlot(slot, profile: nil); return
                                    }
                                    model.bindSlot(slot, profile: p)
                                }
                            )) {
                                Text("空槽位").tag("empty")
                                ForEach(model.allProfiles) { p in Text(p.name).tag(p.id.uuidString) }
                            }
                        }
                    }
                } header: { Text("A–D 快捷槽位绑定（仅本机映射，不写机器）") }
                footer: { Text("与 OpenHOYI 一致：A–D 为 App 内直接预设槽；机身实体一键绑定需在曲线详情中单独确认执行。") }
            }
            .navigationTitle("管理快捷预设")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}
