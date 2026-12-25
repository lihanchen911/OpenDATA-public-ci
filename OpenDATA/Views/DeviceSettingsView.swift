import SwiftUI
import UIKit
import OpenDATACore

private struct DiagExportItem: Identifiable { let id = UUID(); let url: URL }

struct DeviceSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @EnvironmentObject private var scale: DirectScaleManager
    @EnvironmentObject private var ai: AIAssistant
    @EnvironmentObject private var mcp: LocalMCPServer

    @State private var apiKeyDraft = ""
    @State private var showGrindConfirm = false
    @State private var grindSize: Double = 320
    @State private var grindRPM: Double = 650
    @State private var mcpEnabled = UserDefaults.standard.bool(forKey: "mcpEnabled")
    @State private var mcpPortDraft: Int = 18765
    @State private var diagItem: DiagExportItem?
    @State private var showRawScaleList = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    machineConnectionCard
                    advancedProtocolCard
                    machineScaleCard
                    grinderCard
                    directScaleCard
                    aiSettingsCard
                    mcpCard
                    appearanceAndSafetyCard
                    diagnosticsCard
                }
                .padding(14)
            }
            .background(Theme.pageBackground)
            .navigationTitle("设备与设置")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                mcpPortDraft = model.settings.mcpPort
                apiKeyDraft = ""
            }
            .sheet(item: $diagItem) { item in ActivityShareView(items: [item.url]) }
        }
    }

    private var machineConnectionCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label("温豆季 DATA-S 连接", systemImage: "bluetooth").font(.headline)
                Spacer()
                StatusBadge(text: machine.isMockMode ? "演示模式" : (machine.isConnected ? "已连接" : "未连接"), ok: machine.isConnected)
            }
            Text(machine.centralStateText).font(.caption).foregroundStyle(machine.centralStateText == "蓝牙已开启" ? Color.secondary : Color.orange)

            Toggle(isOn: Binding(
                get: { machine.isMockMode },
                set: { on in model.settings.isMockMode = on; machine.setMockMode(on) }
            )) {
                VStack(alignment: .leading) {
                    Text("内置演示模式（无需机器）").font(.subheadline.bold())
                    Text("用仿真 DATA-S 与仿真秤测试全部界面、AI 和闭环逻辑").font(.caption).foregroundStyle(.secondary)
                }
            }
            .tint(Theme.accent(model.settings.accentName))

            if machine.isMockMode {
                HStack(spacing: 8) {
                    TextField("演示机固件号", value: Binding(get: { machine.firmwareVersion ?? 18713 }, set: { machine.firmwareVersion = $0 }), format: .number)
                        .keyboardType(.numberPad).textFieldStyle(.roundedBorder).frame(width: 120)
                    Button("应用固件格式") { machine.formatOverride = "auto"; model.showToast("演示固件 \(machine.firmwareVersion ?? 0)：\(machine.effectiveFormat.label)") }
                        .font(.caption).buttonStyle(.bordered)
                }
            } else {
                HStack(spacing: 8) {
                    Button {
                        machine.startScan()
                    } label: { Label("扫描 DATA", systemImage: "magnifyingglass").font(.subheadline.bold()).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).tint(Theme.accent(model.settings.accentName))

                    Button {
                        machine.startScan(expanded: true)
                    } label: { Text("全部 WDG").font(.caption) }
                    .buttonStyle(.bordered)

                    if machine.isConnected {
                        Button("断开", role: .destructive) { machine.disconnect() }.buttonStyle(.bordered).font(.caption)
                    }
                }

                if machine.isConnected && !machine.isReady {
                    Button("重试初始化通讯") { Task { await machine.retryInitialization() } }.font(.caption).buttonStyle(.bordered)
                }

                Toggle("自动重连上次机器", isOn: Binding(get: { model.settings.autoReconnect }, set: { model.settings.autoReconnect = $0; machine.autoReconnect = $0 })).font(.subheadline)

                if !machine.discovered.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(machine.discovered.prefix(12)) { d in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        Text(d.name).font(.subheadline.bold()).lineLimit(1)
                                        if d.isLikelyData { Text("DATA").font(.caption2).padding(.horizontal, 4).background(Color.green.opacity(0.15)).foregroundStyle(.green).clipShape(Capsule()) }
                                    }
                                    Text("RSSI \(d.rssi) dBm · \(d.shortID)").font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button(machine.peripheralUUID == d.id && machine.isConnected ? "已连接" : "连接") {
                                    model.settings.lastPeripheralID = d.id.uuidString
                                    machine.connect(peripheralID: d.id)
                                }
                                .buttonStyle(.borderedProminent).controlSize(.small)
                            }
                            .padding(8)
                            .background(Color.primary.opacity(0.035))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                } else {
                    Text("请确保已退出温豆季官方 App 或关闭其后台占用，并让咖啡机处于蓝牙可连接状态。机器广播名一般为 WDG_Data_*。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }

            if let banner = machine.errorBanner {
                Text(banner).font(.caption).foregroundStyle(.red).textSelection(.enabled)
            }
            Text("设备名：\(machine.connectedDeviceName) · 状态：\(machine.runStatus.label)").font(.caption2).foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    private var advancedProtocolCard: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                LabeledContent("固件版本（寄存器 1441）", value: machine.firmwareVersion.map(String.init) ?? "未知")
                Picker("曲线编码格式", selection: Binding(get: { machine.formatOverride }, set: {
                    machine.formatOverride = $0; model.settings.profileFormatOverride = $0
                })) {
                    Text("自动按固件分界").tag("auto")
                    Text("强制经典格式").tag("legacy")
                    Text("强制新版压缩").tag("packed")
                }
                Text("当前生效：\(machine.effectiveFormat.label)。分界点为固件 18706：≥18706 使用 packed 9 字步长与压缩标志头，低于或未读出时使用 legacy 7 字头 + 6 字载荷（步长 9）。")
                    .font(.caption2).foregroundStyle(.secondary)

                Picker("秤重寄存器来源", selection: Binding(get: { machine.weightSource }, set: {
                    machine.weightSource = $0; model.settings.weightSource = $0
                })) {
                    ForEach(WeightRegisterSource.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                LabeledContent("1415 读数", value: String(format: "%.1f g", machine.telemetry.weight1415G))
                LabeledContent("1412 读数", value: String(format: "%.1f g", machine.telemetry.weight1412G))
                LabeledContent("最近遥测更新", value: machine.lastPollAt.map { $0.formatted(date: .omitted, time: .standard) } ?? "—")

                HStack {
                    Button("重读机身参数区") { model.runAsyncAction("重读参数") { _ = try await machine.refreshConfig() } }
                        .font(.caption).buttonStyle(.bordered)
                    Toggle("缺水报警使能", isOn: Binding(get: { machine.config.waterAlarmEnabled }, set: { on in model.runAsyncAction("缺水报警设置") { try await machine.setWaterAlarmEnabled(on) } }))
                        .font(.caption)
                }

                Text("原始遥测寄存器 1404–\(1404 + machine.telemetry.rawWords.count - 1)").font(.caption.bold())
                Text(machine.telemetry.rawWords.enumerated().map { "\(1404 + $0.offset):\($0.element)" }.joined(separator: "  "))
                    .font(.caption2.monospaced()).textSelection(.enabled)
            }
            .padding(.top, 8)
        } label: {
            Label("协议与寄存器诊断", systemImage: "stethoscope").font(.headline)
        }
        .cardStyle()
    }

    private var machineScaleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("机身关联电子秤（FF55 桥）", systemImage: "scalemass").font(.headline)
                Spacer()
            }
            Text("让电子秤连接到咖啡机本体：机器可直接按重量目标停萃，并将秤重通过遥测转发给 App。APP 不支持通过机身 FF55 给关联秤硬件去皮（未公开命令），所以闭环会自动采用稳定基准法。")
                .font(.caption).foregroundStyle(.secondary)

            Toggle("启用机身电子秤桥（集成标志位 0x04）", isOn: Binding(
                get: { machine.integrationFlags & 0x04 != 0 },
                set: { on in model.runAsyncAction("电子秤桥开关") { try await machine.setScaleBridgeEnabled(on) } }
            )).font(.subheadline).disabled(!machine.isConnected)

            HStack(spacing: 10) {
                Button { model.runAsyncAction("扫描电子秤") { try await machine.scanMachineScales() } } label: {
                    Label("扫描/刷新附件", systemImage: "arrow.clockwise")
                }.buttonStyle(.bordered).font(.caption).disabled(!machine.isConnected)
                if let name = machine.connectedScaleName {
                    Button("断开 \(name)", role: .destructive) { model.runAsyncAction("断开电子秤") { try await machine.disconnectMachineScale() } }
                        .font(.caption2).buttonStyle(.bordered)
                }
            }

            Text("当前机身秤连接：\(machine.connectedScaleName ?? "无") · 遥测重量 \(String(format: "%.1f", machine.telemetry.weightG))g").font(.caption.bold())

            if !machine.foundScaleNames.isEmpty {
                ForEach(machine.foundScaleNames, id: \.self) { name in
                    HStack {
                        Text(name).font(.subheadline)
                        Spacer()
                        Button(machine.connectedScaleName == name ? "已连接" : "连到机身") {
                            model.runAsyncAction("连接机身电子秤") { try await machine.connectMachineScale(named: name) }
                        }
                        .font(.caption).buttonStyle(.bordered).disabled(machine.connectedScaleName == name)
                    }
                    .padding(8).background(Color.primary.opacity(0.03)).clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .cardStyle()
    }

    private var grinderCard: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                Text("适配 DATA-S 单剂量蓝牙研磨配件（如 BGM_ / Milo 前缀），通过机身 FF55 通道发现并下发。普通手磨无需连接。")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("启用单剂量磨豆机桥（集成标志位 0x01）", isOn: Binding(
                    get: { machine.integrationFlags & 0x01 != 0 },
                    set: { on in model.runAsyncAction("磨豆机桥开关") { try await machine.setGrinderBridgeEnabled(on) } }
                )).font(.caption)
                Button("刷新附件列表") { model.runAsyncAction("扫描磨豆机") { try await machine.scanMachineGrinders() } }.font(.caption).buttonStyle(.bordered)
                ForEach(machine.foundGrinderNames, id: \.self) { name in
                    HStack {
                        Text(name).font(.subheadline)
                        Spacer()
                        if machine.connectedGrinderName == name {
                            Button("断开", role: .destructive) { model.runAsyncAction("断开磨豆机") { try await machine.disconnectMachineGrinder() } }
                                .font(.caption).buttonStyle(.bordered)
                        } else {
                            Button("连接") {
                                model.runAsyncAction("连接磨豆机") { try await machine.connectMachineScale(named: name) }
                            }.font(.caption).buttonStyle(.bordered)
                        }
                    }
                }
                Text("当前磨豆机：\(machine.connectedGrinderName ?? "无") · 状态码：\(machine.grinderOperationStatus.map(String.init) ?? "—")（0/空=待机空闲，非 0 视为忙碌）")
                    .font(.caption2)
                VStack(alignment: .leading) {
                    Text("研磨刻度参数：\(Int(grindSize))（0–600 机器刻度）").font(.caption)
                    Slider(value: $grindSize, in: 0...600, step: 1)
                    Text("转速：\(Int(grindRPM)) RPM").font(.caption)
                    Slider(value: $grindRPM, in: 200...1000, step: 10)
                }
                Button("发送磨豆指令") { showGrindConfirm = true }
                    .font(.caption.bold()).buttonStyle(.borderedProminent)
                    .disabled(machine.connectedGrinderName == nil)
            }
            .padding(.top, 8)
        } label: {
            Label("蓝牙单剂量磨豆机控制", systemImage: "gearshape.2").font(.headline)
        }
        .cardStyle()
        .confirmationDialog("确认驱动磨豆机运转？", isPresented: $showGrindConfirm) {
            Button("确认研磨", role: .destructive) {
                model.runAsyncAction("驱动磨豆机") { try await machine.runSingleDoseGrinder(size: Int(grindSize), rpm: Int(grindRPM)) }
            }
            Button("取消", role: .cancel) {}
        } message: { Text("请确认豆仓已装豆、出粉口下方已放接粉杯、磨豆机内部无卡阻。参数：size=\(Int(grindSize))，\(Int(grindRPM)) RPM。") }
    }

    private var directScaleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("直连 iPhone 电子秤", systemImage: "iphone.radiowaves.left.and.right").font(.headline)
                Spacer()
                if scale.isConnected { StatusBadge(text: "已连接", ok: true) }
            }
            Text("支持泰摩黑镜 ESP（FFF0）与 BOOKOO（0FFE）直接连手机。闭环优先使用直连秤：支持程序自动去皮并验证零位、按液重停萃。注意：与手机直连的电子秤通常不能再同时被咖啡机配对，App 会自动把机器结束方式切为流量安全上限 + App 秤重停萃。")
                .font(.caption).foregroundStyle(.secondary)

            if scale.isConnected {
                HStack {
                    MetricBox(title: "实时重量", value: String(format: "%.1f", scale.weightG), unit: "g", color: Theme.weightGreen)
                    MetricBox(title: "流量", value: String(format: "%.2f", scale.flowMlS), unit: "ml/s", color: Theme.flowTeal)
                    MetricBox(title: "电量", value: scale.batteryPercent.map(String.init) ?? "—", unit: "%", color: .orange)
                }
                Text("\(scale.connectedName) · \(scale.statusText)").font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button("去皮归零（Tare）") {
                        Task {
                            let ok = await scale.tare()
                            model.showToast(ok ? "电子秤已去皮归零" : "去皮未确认：请检查秤面或电子秤连接")
                        }
                    }.buttonStyle(.borderedProminent)
                    Button("断开", role: .destructive) { scale.disconnect() }.buttonStyle(.bordered)
                }
            } else {
                HStack {
                    Button("扫描电子秤") { scale.startScan() }.buttonStyle(.borderedProminent).font(.caption.bold())
                    if machine.isMockMode {
                        Button("连接演示 BOOKOO") { scale.connectDemoScale(kind: .bookoo) }.buttonStyle(.bordered).font(.caption)
                    }
                }
                if !scale.candidates.isEmpty {
                    ForEach(scale.candidates.prefix(10)) { c in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(c.name).font(.subheadline.bold())
                                Text("\(c.kind.title) · RSSI \(c.rssi)").font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("连接") { scale.connect(candidate: c) }.buttonStyle(.bordered).font(.caption)
                        }
                        .padding(8).background(Color.primary.opacity(0.03)).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                } else {
                    Text(scale.statusText).font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .cardStyle()
    }

    private var aiSettingsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DATA.AI 接口设置").font(.headline)
            Text("兼容 OpenAI Chat Completions（默认 DeepSeek 官方接口）。Key 只保存在本机钥匙串，不会写入任何日志或云端仓库。")
                .font(.caption).foregroundStyle(.secondary)
            VStack(alignment: .leading) {
                Text("Base URL").font(.caption2).foregroundStyle(.secondary)
                TextField("https://api.deepseek.com", text: Binding(get: { model.settings.deepseekBaseURL }, set: { model.settings.deepseekBaseURL = $0 }))
                    .textFieldStyle(.roundedBorder).font(.caption).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            VStack(alignment: .leading) {
                Text("模型名称").font(.caption2).foregroundStyle(.secondary)
                TextField("deepseek-chat", text: Binding(get: { model.settings.deepseekModel }, set: { model.settings.deepseekModel = $0 }))
                    .textFieldStyle(.roundedBorder).font(.caption).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            HStack(spacing: 8) {
                ForEach(["deepseek-chat", "deepseek-reasoner"], id: \.self) { m in
                    Button(m) { model.settings.deepseekModel = m }.font(.caption2).buttonStyle(.bordered)
                }
            }
            SecureField(ai.hasAPIKey ? "已保存 Key（输入新 Key 可覆盖）" : "输入 DeepSeek API Key", text: $apiKeyDraft)
                .textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
            HStack(spacing: 10) {
                Button("保存 Key") {
                    ai.saveAPIKey(apiKeyDraft)
                    apiKeyDraft = ""
                    model.showToast(ai.hasAPIKey ? "已保存 API Key" : "Key 为空，已清除")
                }.buttonStyle(.borderedProminent).font(.caption.bold())
                Button("测试连接") { Task { await model.testAIConnection() } }.buttonStyle(.bordered).font(.caption)
                    .disabled(model.isActionBusy)
            }
            Toggle("萃取完成后自动请求 AI 复盘（会消耗 token）", isOn: Binding(get: { model.settings.autoReviewAfterShot }, set: { model.settings.autoReviewAfterShot = $0 }))
                .font(.caption)
        }
        .cardStyle()
    }

    private var mcpCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Open MCP（外部 AI 接入）").font(.headline)
                Spacer()
                Text(mcp.isRunning ? "运行中" : "已关闭").font(.caption).foregroundStyle(mcp.isRunning ? .green : .secondary)
            }
            Text("开启后手机在局域网开放类似 OpenHOYI Open MCP 的接口，Claude、Cursor 等可读取机器/曲线/历史并提交待确认提案。只开放读取与提案，绝不开放远程启停、加热或改锅炉开关；所有提案须在原生 App 确认。")
                .font(.caption).foregroundStyle(.secondary)

            Toggle("开启局域网 MCP 服务（仅在家庭 Wi-Fi 使用）", isOn: $mcpEnabled)
                .font(.subheadline)
                .onChange(of: mcpEnabled) { on in
                    UserDefaults.standard.set(on, forKey: "mcpEnabled")
                    if on { model.settings.mcpPort = mcpPortDraft; mcp.start(port: mcpPortDraft) }
                    else { mcp.stop() }
                }

            if mcpEnabled {
                Stepper("监听端口：\(mcpPortDraft)", value: $mcpPortDraft, in: 1024...65535)
                    .font(.caption)
                    .onChange(of: mcpPortDraft) { _ in
                        if mcpEnabled { model.settings.mcpPort = mcpPortDraft; mcp.start(port: mcpPortDraft) }
                    }
            }
            if mcp.isRunning {
                Text(mcp.endpointText).font(.caption.monospaced()).textSelection(.enabled)
                HStack {
                    Text("Token: \(mcp.token.prefix(8))••••••").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Button("复制 Token") { UIPasteboard.general.string = mcp.token; model.showToast("已复制 MCP Token") }.font(.caption2)
                    Button("重生成") { mcp.regenerateToken() }.font(.caption2)
                }
            }
            Text(mcp.statusText + " · 已处理请求 \(mcp.requestsServed) 次").font(.caption2).foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    private var appearanceAndSafetyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("外观与安全边界").font(.headline)
            Picker("主题色", selection: Binding(get: { model.settings.accentName }, set: { model.settings.accentName = $0 })) {
                Text("经典绿").tag("teal")
                Text("咖啡棕").tag("espresso")
                Text("深海蓝").tag("ocean")
                Text("琥珀金").tag("amber")
            }.pickerStyle(.segmented)

            Picker("外观模式", selection: Binding(get: { model.settings.appearanceMode }, set: { model.settings.appearanceMode = $0 })) {
                Text("跟随系统").tag("system")
                Text("浅色").tag("light")
                Text("深色").tag("dark")
            }.pickerStyle(.segmented)

            VStack(alignment: .leading) {
                Text("自动闭环峰值压力硬上限：\(String(format: "%.1f", model.settings.maxAutoPressure)) bar").font(.caption)
                Slider(value: Binding(get: { model.settings.maxAutoPressure }, set: { model.settings.maxAutoPressure = $0 }), in: 7.5...12, step: 0.5)
            }
            VStack(alignment: .leading) {
                Text("预滴流停萃提前量：\(String(format: "%.1f", model.settings.preDripCompensation)) g").font(.caption)
                Slider(value: Binding(get: { model.settings.preDripCompensation }, set: { model.settings.preDripCompensation = $0 }), in: 0...2.0, step: 0.1)
            }
            Stepper("非机身秤时的泵水量安全上限：\(Int(model.settings.volumeCeilingMl)) mL", value: Binding(get: { model.settings.volumeCeilingMl }, set: { model.settings.volumeCeilingMl = $0 }), in: 80...250, step: 10).font(.caption)
        }
        .cardStyle()
    }

    private var diagnosticsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("运行日志与导出").font(.headline)
                Spacer()
                Button("导出诊断日志") {
                    if let url = try? machine.exportDiagnostics() { diagItem = DiagExportItem(url: url) }
                }.font(.caption).buttonStyle(.bordered)
            }
            Text("OpenDATA 0.1.0 · 参考 OpenHOYI 架构理念构建，开源 GPLv3。协议事实参考 GeeFlow(GPLv3)、LitaLite PROTOCOL、wendougee-data-ha(MIT)、TIMEMORE 官方开放协议与温豆季官方开放秤仓。DATA-S 机身协议主要来自社区实机研究，非官方完整保证。")
                .font(.caption2).foregroundStyle(.secondary)
            ForEach(machine.logs.prefix(20), id: \.self) { line in
                Text(line).font(.caption2.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .cardStyle()
    }
}
