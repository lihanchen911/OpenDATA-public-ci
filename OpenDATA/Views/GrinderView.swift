import SwiftUI
import OpenDATACore

struct GrinderView: View {
    var pushedInNavigation: Bool = false

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var grinder: DirectGrinderManager
    @Environment(\.colorScheme) private var scheme

    @State private var rpmDraft: Double = 700
    @State private var feedingDraft: Double = 45
    @State private var editingRPM = false
    @State private var editingFeeding = false
    @State private var showAddPreset = false
    @State private var showRecycleBin = false
    @State private var presetToEdit: Moto80Preset?
    @State private var presetToDelete: Moto80Preset?
    @State private var lastUUIDString = ""

    private var isLive: Bool { grinder.isConnected || grinder.isDemoMode }

    var body: some View {
            GeometryReader { geo in
                let wide = geo.size.width >= 680
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if !pushedInNavigation { header }
                        if wide {
                            HStack(alignment: .top, spacing: 16) {
                                VStack(spacing: 14) {
                                    liveCard
                                    controlCard
                                    sectionsCard
                                }
                                .frame(maxWidth: .infinity, alignment: .top)
                                VStack(spacing: 14) {
                                    connectionCard
                                    presetCard
                                    notesCard
                                }
                                .frame(maxWidth: .infinity, alignment: .top)
                            }
                        } else {
                            VStack(spacing: 14) {
                                liveCard
                                if !isLive { connectionCard }
                                controlCard
                                presetCard
                                if isLive { connectionCard }
                                sectionsCard
                                notesCard
                            }
                        }
                    }
                    .padding(EdgeInsets(top: wide ? 10 : 8, leading: wide ? 18 : 14, bottom: 28, trailing: wide ? 18 : 14))
                    .frame(maxWidth: 1100, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .background(Theme.studioPage(scheme).ignoresSafeArea())
            }
            .background(Theme.studioPage(scheme))
            .navigationBarHidden(!pushedInNavigation)
            .navigationTitle(pushedInNavigation ? "磨豆机" : "")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $showRecycleBin) {
                GrinderRecycleBinSheet()
                    .environmentObject(grinder)
            }
            .sheet(isPresented: $showAddPreset) {
                GrinderPresetFormSheet(mode: .add) { name, gap, feeding, rpm in
                    Task {
                        try? await grinder.addPreset(name: name, bladeGap: gap, feedingRpm: feeding, grindRpm: rpm)
                    }
                }
                .environmentObject(grinder)
            }
            .sheet(item: $presetToEdit) { p in
                GrinderPresetFormSheet(mode: .edit(p)) { name, gap, feeding, rpm in
                    Task {
                        try? await grinder.editPreset(p, name: name, bladeGap: gap, feedingRpm: feeding, grindRpm: rpm)
                    }
                }
                .environmentObject(grinder)
            }
            .confirmationDialog(
                presetToDelete.map { "删除预设「\($0.name)」？" } ?? "删除预设？",
                isPresented: Binding(get: { presetToDelete != nil }, set: { if !$0 { presetToDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button("删除（移入磨豆机回收站）", role: .destructive) {
                    if let p = presetToDelete {
                        presetToDelete = nil
                        Task { try? await grinder.deletePreset(p) }
                    }
                }
                Button("取消", role: .cancel) { presetToDelete = nil }
            } message: {
                Text("删除后磨豆机会自动重排后续预设编号；误删可点预设卡右上角「回收站」恢复到列表末尾。")
            }
            .onAppear {
                lastUUIDString = grinder.lastConnectedUUIDString
                rpmDraft = Double(grinder.settings.grindRpm)
                feedingDraft = Double(grinder.settings.feedingRpm)
                if !isLive { grinder.startScan() }
            }
            .onDisappear {
                if grinder.isScanning { grinder.stopScan() }
            }
            .onChange(of: grinder.settings.grindRpm) { v in
                if !editingRPM { rpmDraft = Double(v) }
            }
            .onChange(of: grinder.settings.feedingRpm) { v in
                if !editingFeeding { feedingDraft = Double(v) }
            }
    }

    // MARK: 顶部标题

    private var header: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("磨豆机")
                    .font(.system(size: 28, weight: .bold))
                    .foregroundColor(Theme.studioInk(scheme))
                Text("BOOKOO Motto80 · 官方开放 BLE 协议直连")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.studioMuted(scheme))
            }
            Spacer(minLength: 8)
            if grinder.isDemoMode {
                pillLabel(text: "演示中", on: true)
            } else if grinder.isConnected {
                pillLabel(text: "已连接", on: true)
            } else if grinder.isConnecting {
                pillLabel(text: "连接中", on: false)
            }
        }
        .padding(.horizontal, 2)
    }

    private func pillLabel(text: String, on: Bool) -> some View {
        HStack(spacing: 5) {
            Circle().fill(on ? Theme.readyGreen : Theme.studioMuted(scheme)).frame(width: 6, height: 6)
            Text(text).font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.studioInk(scheme))
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(Theme.actionIdleBg(scheme))
        .clipShape(Capsule())
    }

    // MARK: 实时状态大字卡

    private var liveCard: some View {
        let p = grinder.periodInfo
        let gap = p?.bladeGap ?? 0
        let isFresh = grinder.lastSampleAt.map { Date().timeIntervalSince($0) < 3.0 } ?? false
        let devLabel = p.map { Moto80Protocol.stateLabel($0.devState) } ?? "未连接"
        let presetLabel: String = {
            let sel = p?.selectPreset ?? settingsSelect
            return sel < 0 ? "N 档（手动）" : "预设档位 \(sel)"
        }()

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("实时刀盘间距")
                    .font(.system(size: 14))
                    .foregroundColor(Theme.studioMuted(scheme))
                Spacer(minLength: 0)
                if isLive {
                    Text("· 传感器实测")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Theme.studioMuted(scheme))
                }
            }

            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(isLive ? "\(gap)" : "--")
                    .font(.system(size: 68, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(Theme.studioInk(scheme))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("µm")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(Theme.studioMuted(scheme))
                Spacer(minLength: 0)
            }

            // STUDIO 极简线性刻度条（0–999 µm 实时位置）
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.actionIdleBg(scheme)).frame(height: 4)
                    Capsule().fill(isLive ? Theme.studioPrimary(scheme) : Color.clear)
                        .frame(width: max(0, min(1, CGFloat(gap) / 999.0)) * g.size.width, height: 4)
                }
            }
            .frame(height: 4)

            HStack(spacing: 10) {
                metricTile(title: "研磨转速", value: isLive ? "\(p?.grindRpm ?? 0)" : "--", unit: "RPM")
                metricTile(title: "下豆速度", value: isLive ? "\(p?.feedingRpm ?? 0)" : "--", unit: "rpm")
                metricTile(title: "刀仓湿度", value: isLive ? "\(p?.humidity ?? 0)" : "--", unit: "%")
            }

            Divider().background(Theme.studioBorder(scheme))

            HStack {
                Circle().fill(isLive ? (p?.devState.uppercased() == "WARNING" ? Theme.dangerRed : Theme.readyGreen) : Theme.studioMuted(scheme)).frame(width: 7, height: 7)
                Text("状态：\(devLabel)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Theme.studioInk(scheme))
                Spacer(minLength: 4)
                Text(presetLabel)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.studioMuted(scheme))
            }

            if isLive {
                HStack(spacing: 6) {
                    Text("累计研磨 \(p?.totalGrinds ?? 0) 次")
                        .font(.system(size: 11))
                        .foregroundColor(Theme.studioMuted(scheme))
                    Spacer(minLength: 0)
                    Circle().fill(isFresh ? Theme.readyGreen : Theme.weightOrange).frame(width: 5, height: 5)
                    Text(isFresh ? "数据实时刷新中" : "读数超过 3 秒未更新")
                        .font(.system(size: 11))
                        .foregroundColor(isFresh ? Theme.readyGreen : Theme.weightOrange)
                }
                if let b = grinder.baseInfo {
                    HStack(spacing: 8) {
                        Text("固件 v\(b.firmwareText)")
                            .font(.system(size: 11, weight: b.meetsMinimumFirmware ? .regular : .semibold))
                            .foregroundColor(b.meetsMinimumFirmware ? Theme.studioMuted(scheme) : Theme.weightOrange)
                        if let w = b.wifiName, !w.isEmpty {
                            Text("· Wi-Fi \(w)")
                                .font(.system(size: 11))
                                .foregroundColor(Theme.studioMuted(scheme))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    if !b.meetsMinimumFirmware {
                        Text("当前固件低于开放协议最低版本 v1.2.19.0820，建议在 BOOKOO N App 中升级固件。")
                            .font(.system(size: 11))
                            .foregroundColor(Theme.weightOrange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text(grinder.statusText)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.studioMuted(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(grinder.statusText)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.studioMuted(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if grinder.isDemoMode {
                secondaryButton(title: "退出演示模式") { grinder.disconnect() }
            } else if grinder.isConnected {
                secondaryButton(title: "断开磨豆机连接") { grinder.disconnect() }
            }
        }
        .padding(16)
        .studioCardStyle(scheme: scheme, radius: 18)
    }

    private var settingsSelect: Int { grinder.settings.selectPreset }

    private func metricTile(title: String, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 11)).foregroundColor(Theme.studioMuted(scheme))
            HStack(alignment: .lastTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundColor(Theme.studioInk(scheme))
                    .minimumScaleFactor(0.7).lineLimit(1)
                Text(unit).font(.system(size: 10, weight: .medium)).foregroundColor(Theme.studioMuted(scheme))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.actionIdleBg(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: 远程参数控制

    private var controlCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("研磨参数与常规设置")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.studioInk(scheme))
                Spacer(minLength: 0)
                if let busy = grinder.busyAction {
                    HStack(spacing: 4) {
                        ProgressView().scaleEffect(0.65)
                        Text(busy).font(.system(size: 10)).foregroundColor(Theme.studioMuted(scheme))
                    }
                }
            }

            if !isLive {
                Text("连接 Motto80 后可远程调整研磨转速、下豆速度和预设档位。")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.studioMuted(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                // 研磨转速 500–1500（步进 10）
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("研磨转速").font(.system(size: 13, weight: .medium)).foregroundColor(Theme.studioInk(scheme))
                        Spacer(minLength: 0)
                        miniStepButton("−") {
                            let v = max(500, min(1500, grinder.settings.grindRpm - 10))
                            Task { try? await grinder.updateSettings(["grindRpm": v], label: "转速") }
                        }
                        Text("\(Int(rpmDraft)) RPM")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundColor(Theme.studioInk(scheme))
                            .frame(minWidth: 76, alignment: .center)
                        miniStepButton("+") {
                            let v = max(500, min(1500, grinder.settings.grindRpm + 10))
                            Task { try? await grinder.updateSettings(["grindRpm": v], label: "转速") }
                        }
                    }
                    Slider(value: $rpmDraft, in: 500...1500, step: 10, onEditingChanged: { editing in
                        editingRPM = editing
                        if !editing {
                            let v = Int(rpmDraft)
                            Task { try? await grinder.updateSettings(["grindRpm": v], label: "转速") }
                        }
                    })
                    .tint(Theme.studioPrimary(scheme))
                    .disabled(grinder.busyAction != nil)
                    Text("官方范围 500–1500 RPM").font(.system(size: 10)).foregroundColor(Theme.studioMuted(scheme))
                }

                // 下豆速度 10–65
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("下豆速度").font(.system(size: 13, weight: .medium)).foregroundColor(Theme.studioInk(scheme))
                        Spacer(minLength: 0)
                        miniStepButton("−") {
                            let v = max(10, min(65, grinder.settings.feedingRpm - 1))
                            Task { try? await grinder.updateSettings(["feedingRpm": v], label: "下豆") }
                        }
                        Text("\(Int(feedingDraft)) rpm")
                            .font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundColor(Theme.studioInk(scheme))
                            .frame(minWidth: 64, alignment: .center)
                        miniStepButton("+") {
                            let v = max(10, min(65, grinder.settings.feedingRpm + 1))
                            Task { try? await grinder.updateSettings(["feedingRpm": v], label: "下豆") }
                        }
                    }
                    Slider(value: $feedingDraft, in: 10...65, step: 1, onEditingChanged: { editing in
                        editingFeeding = editing
                        if !editing {
                            let v = Int(feedingDraft)
                            Task { try? await grinder.updateSettings(["feedingRpm": v], label: "下豆") }
                        }
                    })
                    .tint(Theme.studioPrimary(scheme))
                    .disabled(grinder.busyAction != nil)
                    Text("下豆电机速度官方范围 10–65 RPM").font(.system(size: 10)).foregroundColor(Theme.studioMuted(scheme))
                }

                // 预设档位快捷切换
                VStack(alignment: .leading, spacing: 8) {
                    Text("当前模式").font(.system(size: 13, weight: .medium)).foregroundColor(Theme.studioInk(scheme))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            modeChip(title: "N 档手动", selected: grinder.settings.selectPreset < 0) {
                                Task { try? await grinder.selectPresetSlot(-1) }
                            }
                            ForEach(grinder.presets) { p in
                                modeChip(title: p.name, selected: grinder.settings.selectPreset == p.index) {
                                    Task { try? await grinder.selectPresetSlot(p.index) }
                                }
                            }
                        }
                    }
                }

                Divider().background(Theme.studioBorder(scheme))

                Toggle("自动停止研磨", isOn: boolSettingBinding(\.autoStop, key: "autoStop", label: "自动停止"))
                    .font(.system(size: 13)).tint(Theme.studioPrimary(scheme))
                Toggle("放杯检测自启（杯检）", isOn: boolSettingBinding(\.cupDetect, key: "cupDetect", label: "杯检"))
                    .font(.system(size: 13)).tint(Theme.studioPrimary(scheme))
                Toggle("加速清粉", isOn: boolSettingBinding(\.fastClean, key: "fastClean", label: "清粉"))
                    .font(.system(size: 13)).tint(Theme.studioPrimary(scheme))

                HStack {
                    Text("背光亮度").font(.system(size: 13)).foregroundColor(Theme.studioInk(scheme))
                    Spacer(minLength: 0)
                    Text("\(grinder.settings.brightness) / 5")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundColor(Theme.studioInk(scheme))
                    HStack(spacing: 8) {
                        miniStepButton("−") {
                            let v = max(1, grinder.settings.brightness - 1)
                            Task { try? await grinder.updateSettings(["brightness": v], label: "亮度") }
                        }
                        miniStepButton("+") {
                            let v = min(5, grinder.settings.brightness + 1)
                            Task { try? await grinder.updateSettings(["brightness": v], label: "亮度") }
                        }
                    }
                }
                .padding(.top, 4)

                HStack {
                    Text("自动休眠时间").font(.system(size: 13)).foregroundColor(Theme.studioInk(scheme))
                    Spacer(minLength: 0)
                    Text(grinder.settings.standbySec % 60 == 0 ? "\(grinder.settings.standbySec / 60) 分钟" : "\(grinder.settings.standbySec) 秒")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundColor(Theme.studioInk(scheme))
                    HStack(spacing: 8) {
                        miniStepButton("−") {
                            let v = max(60, grinder.settings.standbySec - 60)
                            Task { try? await grinder.updateSettings(["standbySec": v], label: "休眠") }
                        }
                        miniStepButton("+") {
                            let v = min(900, grinder.settings.standbySec + 60)
                            Task { try? await grinder.updateSettings(["standbySec": v], label: "休眠") }
                        }
                    }
                }
            }
        }
        .padding(16)
        .studioCardStyle(scheme: scheme, radius: 18)
    }

    private func boolSettingBinding(_ keyPath: KeyPath<Moto80GeneSettings, Bool>, key: String, label: String) -> Binding<Bool> {
        Binding(
            get: { grinder.settings[keyPath: keyPath] },
            set: { newValue in
                Task { try? await grinder.updateSettings([key: newValue], label: label) }
            }
        )
    }

    private func miniStepButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Theme.studioInk(scheme))
                .frame(width: 32, height: 28)
                .background(Theme.actionIdleBg(scheme))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func modeChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                .foregroundColor(selected ? Theme.studioOnPrimary(scheme) : Theme.studioInk(scheme))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(selected ? Theme.studioPrimary(scheme) : Theme.actionIdleBg(scheme))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: 蓝牙连接卡

    private var connectionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("蓝牙连接（Motto80）")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.studioInk(scheme))
                Spacer(minLength: 0)
                if !isLive {
                    Button {
                        if grinder.isScanning { grinder.stopScan() } else { grinder.startScan() }
                    } label: {
                        Text(grinder.isScanning ? "停止" : "扫描")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(grinder.isScanning ? Theme.studioOnPrimary(scheme) : Theme.studioInk(scheme))
                            .padding(.horizontal, 16).frame(height: 32)
                            .background(grinder.isScanning ? Theme.studioPrimary(scheme) : Theme.actionIdleBg(scheme))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    Button { grinder.disconnect() } label: {
                        Text("断开")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Theme.dangerRed)
                            .padding(.horizontal, 16).frame(height: 32)
                            .background(Theme.actionIdleBg(scheme))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Text("识别广播名 BOOKOO MT80 xxxxxxxx（广播包不含 Custom Service UUID 属正常）。连接前请退出 BOOKOO N 官方 App，蓝牙为一对一占用。")
                .font(.system(size: 11))
                .foregroundColor(Theme.studioMuted(scheme))
                .fixedSize(horizontal: false, vertical: true)

            if !isLive {
                if !lastUUIDString.isEmpty {
                    Button {
                        grinder.reconnectLast(peripheralUUIDString: lastUUIDString)
                    } label: {
                        HStack {
                            Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold))
                            Text("重连上次磨豆机").font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(Theme.studioInk(scheme))
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .background(Theme.actionIdleBg(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if grinder.candidates.isEmpty {
                    HStack(spacing: 8) {
                        if grinder.isScanning { ProgressView().scaleEffect(0.8) }
                        Text(grinder.isScanning ? "正在扫描附近的 Motto80…" : "尚未发现磨豆机，请给 Motto80 开机后点「扫描」")
                            .font(.system(size: 12))
                            .foregroundColor(Theme.studioMuted(scheme))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                }

                ForEach(grinder.candidates) { c in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(c.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(Theme.studioInk(scheme))
                                .lineLimit(1)
                            Text("Motto80 磨豆机 · 信号 \(c.rssi) dBm\(c.rssi <= -85 ? "（信号偏弱，建议靠近）" : "")")
                                .font(.system(size: 11))
                                .foregroundColor(Theme.studioMuted(scheme))
                        }
                        Spacer(minLength: 4)
                        if grinder.isConnecting && grinder.connectingID == c.id {
                            Button { grinder.disconnect() } label: {
                                Text("取消")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Theme.studioInk(scheme))
                                    .padding(.horizontal, 12).frame(height: 32)
                                    .background(Theme.actionIdleBg(scheme))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                grinder.connect(candidate: c)
                                lastUUIDString = c.id.uuidString
                            } label: {
                                Text("连接")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Theme.studioOnPrimary(scheme))
                                    .padding(.horizontal, 14).frame(height: 32)
                                    .background(Theme.studioPrimary(scheme))
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(10)
                    .background(Theme.actionIdleBg(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                Button {
                    grinder.connectDemoGrinder()
                } label: {
                    Text("无磨豆机时体验演示界面 →")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Theme.studioMuted(scheme))
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 6) {
                    Circle().fill(Theme.readyGreen).frame(width: 6, height: 6)
                    Text(grinder.isDemoMode ? "当前为演示磨豆机数据" : "已连接 \(grinder.connectedName)")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.studioMuted(scheme))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Button {
                        Task { await grinder.refreshAll() }
                    } label: {
                        Text("刷新状态")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Theme.studioInk(scheme))
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(Theme.actionIdleBg(scheme))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .studioCardStyle(scheme: scheme, radius: 18)
    }

    // MARK: 用户预设卡

    private var presetCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("磨豆机预设 \(grinder.presets.count)/10")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.studioInk(scheme))
                Spacer(minLength: 0)
                if isLive {
                    Button {
                        showRecycleBin = true
                    } label: {
                        Text(grinder.tombstones.isEmpty ? "回收站" : "回收站 \(grinder.tombstones.count)")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(Theme.studioInk(scheme))
                            .padding(.horizontal, 11).frame(height: 30)
                            .background(Theme.actionIdleBg(scheme))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(grinder.busyAction != nil)

                    Button {
                        showAddPreset = true
                    } label: {
                        Text("新增")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(grinder.presets.count >= 10 ? Theme.studioMuted(scheme) : Theme.studioOnPrimary(scheme))
                            .padding(.horizontal, 12).frame(height: 30)
                            .background(grinder.presets.count >= 10 ? Theme.actionIdleBg(scheme) : Theme.studioPrimary(scheme))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(grinder.presets.count >= 10 || grinder.busyAction != nil)
                }
            }

            Text("读取/写入磨豆机本机存储的 0–9 号预设。点「切换」会把磨豆机切到对应预设档位（转速和下豆速度随之生效）。")
                .font(.system(size: 11))
                .foregroundColor(Theme.studioMuted(scheme))
                .fixedSize(horizontal: false, vertical: true)

            if !isLive {
                Text("连接磨豆机后可管理机器上的预设（支持新增、编辑、删除与切换档位）。")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.studioMuted(scheme))
            } else if grinder.presets.isEmpty {
                HStack {
                    Text("机器上暂无用户预设，可点右上角「新增」创建，或点「刷新」重新读取。")
                        .font(.system(size: 12))
                        .foregroundColor(Theme.studioMuted(scheme))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                Button("从磨豆机重新读取预设") {
                    Task { await grinder.refreshPresets() }
                }
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.studioInk(scheme))
            } else {
                ForEach(grinder.presets) { p in
                    let active = grinder.settings.selectPreset == p.index
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("#\(p.index)")
                                .font(.system(size: 11, weight: .bold).monospacedDigit())
                                .foregroundColor(Theme.studioMuted(scheme))
                            Text(p.name)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(Theme.studioInk(scheme))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            if active {
                                Text("当前使用")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(Theme.studioOnPrimary(scheme))
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Theme.studioPrimary(scheme))
                                    .clipShape(Capsule())
                            }
                        }
                        Text("参考间距 \(p.bladeGap) µm · 转速 \(p.grindRpm) RPM · 下豆 \(p.feedingRpm) · 已磨 \(p.totalGrinds) 次")
                            .font(.system(size: 11))
                            .foregroundColor(Theme.studioMuted(scheme))
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            presetActionButton(title: active ? "已切换" : "切换", prominent: true) {
                                Task { try? await grinder.selectPresetSlot(p.index) }
                            }
                            presetActionButton(title: "编辑", prominent: false) {
                                presetToEdit = p
                            }
                            presetActionButton(title: "删除", prominent: false, danger: true) {
                                presetToDelete = p
                            }
                        }
                    }
                    .padding(12)
                    .background(Theme.actionIdleBg(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(active ? Theme.studioPrimary(scheme) : Color.clear, lineWidth: 1.5)
                    )
                }
            }
        }
        .padding(16)
        .studioCardStyle(scheme: scheme, radius: 18)
    }

    private func presetActionButton(title: String, prominent: Bool, danger: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(danger ? Theme.dangerRed : (prominent ? Theme.studioOnPrimary(scheme) : Theme.studioInk(scheme)))
                .frame(maxWidth: .infinity)
                .frame(height: 30)
                .background(prominent ? Theme.studioPrimary(scheme) : Theme.studioCard(scheme))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: 研磨区间展示

    @ViewBuilder
    private var sectionsCard: some View {
        if isLive, !grinder.sections.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("研磨区间参考")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(Theme.studioInk(scheme))
                FlowHStack(spacing: 8) {
                    ForEach(grinder.sections) { s in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.name).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.studioInk(scheme))
                            Text("\(s.lower)–\(s.upper) µm").font(.system(size: 11)).monospacedDigit().foregroundColor(Theme.studioMuted(scheme))
                        }
                        .padding(10)
                        .background(Theme.actionIdleBg(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                Text("区间定义来自磨豆机 grindSection（仅展示参考；物理调磨仍需手动旋转刀盘）。")
                    .font(.system(size: 10))
                    .foregroundColor(Theme.studioMuted(scheme))
            }
            .padding(16)
            .studioCardStyle(scheme: scheme, radius: 18)
        }
    }

    // MARK: 官方能力边界说明（必须诚实清晰）

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("能力边界与安全说明")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Theme.studioInk(scheme))
            Text("1. 远程启停：按 BOOKOO 官方开放协议说明，当前固件出于安全评估暂未开放 BLE 远程启动/停止研磨接口，本 App 不伪造启停按钮；研磨请按机身按键或使用放杯自启。")
            Text("2. 物理调磨：Motto80 仅支持手动调磨物理刀盘间距；远程设置 bladeGap 只更新常规设定数值。页面大字「实时刀盘间距」读取的是设备传感器实测 µm 值。")
            Text("3. 双连接共存：本功能使用手机直连磨豆机（DATA-S 机身桥接磨豆机仅识别 BGM_ / Milo 前缀型号），与 BOOKOO 电子秤、DATA-S 咖啡机可同时连接使用。")
            Link("查看 BOOKOO 官方开源协议仓库", destination: URL(string: "https://github.com/BooKooCode/OpenSource")!)
                .font(.system(size: 11, weight: .medium))
        }
        .font(.system(size: 11))
        .foregroundColor(Theme.studioMuted(scheme))
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .studioCardStyle(scheme: scheme, radius: 18)
    }

    private func secondaryButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Theme.dangerRed)
                .frame(maxWidth: .infinity).frame(height: 40)
                .background(Theme.actionIdleBg(scheme))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// 简单的自适应流式布局（iOS 16 兼容）
private struct FlowHStack: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowH: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > width, x > 0 {
                x = 0
                y += rowH + spacing
                rowH = 0
            }
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
        return CGSize(width: width, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowH: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowH + spacing
                rowH = 0
            }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowH = max(rowH, size.height)
        }
    }
}

// MARK: - 新增 / 编辑预设表单

private struct GrinderPresetFormSheet: View {
    enum Mode {
        case add
        case edit(Moto80Preset)

        var title: String {
            switch self {
            case .add: return "新增磨豆机预设"
            case .edit(let p): return "编辑预设 #\(p.index)"
            }
        }
    }

    let mode: Mode
    var onSave: (String, Int, Int, Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var name: String
    @State private var bladeGap: Int
    @State private var grindRpm: Int
    @State private var feedingRpm: Int

    init(mode: Mode, onSave: @escaping (String, Int, Int, Int) -> Void) {
        self.mode = mode
        self.onSave = onSave
        switch mode {
        case .add:
            _name = State(initialValue: "")
            _bladeGap = State(initialValue: 220)
            _grindRpm = State(initialValue: 900)
            _feedingRpm = State(initialValue: 50)
        case .edit(let p):
            _name = State(initialValue: p.name)
            _bladeGap = State(initialValue: p.bladeGap)
            _grindRpm = State(initialValue: p.grindRpm)
            _feedingRpm = State(initialValue: p.feedingRpm)
        }
    }

    private var cleanName: String { Moto80Protocol.sanitizePresetName(name) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("预设名称（如：浅烘 SOE）", text: $name)
                } footer: {
                    Text("设备屏幕仅支持英文字母、数字、标点与常用汉字（最长 32 字节，当前 \(cleanName.utf8.count)/32）。emoji 会自动过滤。")
                }

                Section {
                    Stepper("参考刀盘间距：\(bladeGap) µm", value: $bladeGap, in: 0...999, step: 5)
                    Stepper("研磨转速：\(grindRpm) RPM", value: $grindRpm, in: 500...1500, step: 10)
                    Stepper("下豆速度：\(feedingRpm) rpm", value: $feedingRpm, in: 10...65, step: 1)
                } header: {
                    Text("预设参数")
                } footer: {
                    Text("保存到磨豆机本机预设（0–999 µm / 500–1500 RPM / 10–65 rpm）。物理刀盘间距仍需在磨豆机上手动调节。")
                }
            }
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存到磨豆机") {
                        onSave(cleanName, bladeGap, feedingRpm, grindRpm)
                        dismiss()
                    }
                    .disabled(cleanName.isEmpty)
                    .bold()
                }
            }
        }
    }
}


/// 磨豆机回收站（官方 tombstones + restore）：恢复误删预设到列表末尾
private struct GrinderRecycleBinSheet: View {
    @EnvironmentObject private var grinder: DirectGrinderManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if grinder.isRecycleBinLoading && grinder.tombstones.isEmpty {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("正在读取磨豆机回收站…").foregroundColor(.secondary)
                        }
                    } else if grinder.tombstones.isEmpty {
                        Text("回收站暂无已删除的预设")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(grinder.tombstones) { t in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(t.lastName)
                                        .font(.body.weight(.medium))
                                        .lineLimit(1)
                                    HStack(spacing: 8) {
                                        if t.deletedUtcTime > 0 {
                                            Text("删除于 \(Self.timeFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(t.deletedUtcTime))))")
                                        }
                                        Text(t.hasStatSlot ? "保留原统计" : "统计槽已释放")
                                    }
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                }
                                Spacer(minLength: 8)
                                Button(grinder.busyAction == "恢复预设" ? "恢复中…" : "恢复") {
                                    Task { try? await grinder.restorePreset(t) }
                                }
                                .buttonStyle(.bordered)
                                .disabled(grinder.presets.count >= 10 || grinder.busyAction != nil)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } footer: {
                    if grinder.presets.count >= 10 {
                        Text("当前磨豆机预设已满 \(grinder.presets.count)/10：请先删除一个不需要的预设腾出位置，再回到回收站恢复。")
                            .foregroundColor(.orange)
                    } else {
                        Text("磨豆机回收站保留已删除的预设。恢复后会放回当前列表末尾并沿用原研磨统计；下拉可刷新列表。")
                    }
                }
            }
            .navigationTitle("回收站")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("刷新") {
                        Task { await grinder.refreshTombstones(silent: false) }
                    }
                    .disabled(grinder.isRecycleBinLoading)
                }
            }
            .refreshable {
                await grinder.refreshTombstones(silent: false)
            }
            .onAppear {
                Task { await grinder.refreshTombstones(silent: false) }
            }
        }
    }
}
