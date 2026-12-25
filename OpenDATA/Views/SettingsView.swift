// Settings categories & Open MCP Scope model adapted from OpenHOYI (GPL-2.0).
import SwiftUI
import OpenDATACore
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @EnvironmentObject private var scale: DirectScaleManager
    @EnvironmentObject private var grinder: DirectGrinderManager
    @EnvironmentObject private var mcp: LocalMCPServer

    @State private var apiKeyInput = ""
    @State private var showKeyPlaintext = false
    @State private var showAIAdvanced = false
    @State private var showClearKeyConfirm = false
    @FocusState private var aiFieldFocus: AIField?
    @State private var testingAI = false
    @State private var aiTestResult = ""
    @State private var aiConfiguredIDs: Set<String> = []

    private enum AIField: Hashable { case key, model, url }
    @State private var mcpEnabled = UserDefaults.standard.bool(forKey: "mcpEnabled")
    @State private var scaleBridgeOn = false
    @State private var grinderBridgeOn = false
    @State private var diagURL: URL? = nil
    @State private var showClearShotsConfirm = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                Section {
                    Picker("外观模式", selection: $model.settings.appearanceMode) {
                        Text("跟随系统").tag("system")
                        Text("浅色").tag("light")
                        Text("深色").tag("dark")
                    }
                    HStack(spacing: 12) {
                        ForEach(OHThemeKey.allCases, id: \.self) { key in
                            Button { model.settings.accentName = key.rawValue } label: {
                                VStack(spacing: 5) {
                                    Circle().fill(key.accent).frame(width: 30, height: 30)
                                        .overlay(Circle().stroke(model.settings.accentName == key.rawValue ? Color.primary : Color.clear, lineWidth: 2).padding(-4))
                                    Text(key.title).font(.caption2)
                                }.frame(maxWidth: .infinity)
                            }.buttonStyle(.plain)
                        }
                    }.padding(.vertical, 6)
                    Toggle("底部导航显示「豆子」", isOn: $model.settings.showBeansInNav)
                    Toggle("导航显示「秤」", isOn: $model.settings.showScaleInNav)
                    Toggle("导航显示「磨豆机」", isOn: $model.settings.showGrinderInNav)
                } header: {
                    Label("外观与导航", systemImage: "paintpalette").font(.subheadline.bold())
                }

                Section {
                    HStack {
                        Text("咖啡机状态").font(.subheadline)
                        Spacer()
                        Text(machine.isConnected ? (machine.isMockMode ? "演示模式" : "已连接") : "未连接").font(.caption).foregroundStyle(Theme.muted)
                    }
                    Toggle("演示模式（模拟 DATA-S 运行）", isOn: Binding(
                        get: { model.settings.isMockMode },
                        set: { v in model.settings.isMockMode = v; machine.setMockMode(v) }
                    ))
                    Toggle("自动重连上次咖啡机", isOn: $model.settings.autoReconnect)
                    Picker("曲线协议格式覆盖", selection: $model.settings.profileFormatOverride) {
                        Text("自动（按固件判断）").tag("auto")
                        Text("经典格式").tag("legacy")
                        Text("新版压缩格式").tag("packed")
                    }
                    Picker("默认闭环自主等级", selection: $model.settings.defaultAutonomyRaw) {
                        Text("L1 仅建议").tag(1)
                        Text("L2 半自动（默认）").tag(2)
                        Text("L3 全自动（需秤）").tag(3)
                    }
                    VStack(alignment: .leading) {
                        Text("自动压力硬上限：\(String(format: "%.1f", model.settings.maxAutoPressure)) bar").font(.subheadline)
                        Slider(value: $model.settings.maxAutoPressure, in: 5...10.5, step: 0.5)
                    }
                    HStack { Text("水温容差（±°C）"); Spacer(); Stepper("\(String(format: "%.1f", model.settings.brewTempTolerance))", value: $model.settings.brewTempTolerance, in: 0.5...5, step: 0.5) }
                    HStack { Text("无秤液重曲线泵水量上限（mL）"); Spacer(); Stepper("\(Int(model.settings.volumeCeilingMl))", value: $model.settings.volumeCeilingMl, in: 60...200, step: 5) }

                    Toggle("全速加热（关闭为脉冲加热）", isOn: Binding(
                        get: { machine.config.heatingModeFullSpeed },
                        set: { v in model.runAsyncAction("设置加热模式") { try await machine.setHeatingFullSpeed(v) } }
                    ))
                    Toggle("缺水报警保护（官方参数）", isOn: Binding(
                        get: { machine.config.waterAlarmEnabled },
                        set: { v in model.runAsyncAction("设置缺水报警") { try await machine.setWaterAlarmEnabled(v) } }
                    ))

                    Toggle("机身桥接电子秤", isOn: Binding(
                        get: { scaleBridgeOn },
                        set: { v in scaleBridgeOn = v; model.runAsyncAction("桥接开关") { try await machine.setScaleBridgeEnabled(v) } }
                    ))
                    Toggle("机身桥接磨豆机（仅 BGM_/Milo）", isOn: Binding(
                        get: { grinderBridgeOn },
                        set: { v in grinderBridgeOn = v; model.runAsyncAction("桥接开关") { try await machine.setGrinderBridgeEnabled(v) } }
                    ))
                    if !machine.foundGrinderNames.isEmpty {
                        ForEach(machine.foundGrinderNames, id: \.self) { name in
                            HStack { Text(name).font(.caption); Spacer(); Button("连接") { model.runAsyncAction("连接磨豆机") { try await machine.connectMachineScale(named: name) } }.font(.caption).buttonStyle(.bordered) }
                        }
                    } else if grinderBridgeOn {
                        Button("扫描磨豆机") { model.runAsyncAction("扫描磨豆机") { try await machine.scanMachineGrinders() } }.font(.caption)
                    }
                } header: {
                    Label("咖啡机与安全保护", systemImage: "slider.horizontal.3").font(.subheadline.bold())
                } footer: {
                    Text("官方锅炉参数 5.2：全速加热升温快，脉冲加热更平稳；缺水报警开启后，触发缺水仍允许应急出水 150mL 再停泵保护。")
                }

                Section {
                    HStack {
                        Text("Motto80 磨豆机").font(.subheadline)
                        Spacer()
                        Text(grinder.isDemoMode ? "演示中" : (grinder.isConnected ? "已连接" : "未连接"))
                            .font(.caption)
                            .foregroundStyle(grinder.isConnected || grinder.isDemoMode ? Theme.readyGreen : Theme.muted)
                    }
                    if grinder.isConnected || grinder.isDemoMode {
                        HStack {
                            Text(grinder.connectedName).font(.caption).foregroundStyle(Theme.muted)
                            Spacer()
                            Button("断开") { grinder.disconnect() }.font(.caption)
                        }
                    } else if !grinder.candidates.isEmpty {
                        ForEach(grinder.candidates.prefix(3)) { c in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.name).font(.caption.weight(.medium))
                                    Text("信号 \(c.rssi) dBm").font(.caption2).foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                Button("连接") { grinder.connect(candidate: c) }.font(.caption).buttonStyle(.bordered)
                            }
                        }
                    }
                    Button(grinder.isScanning ? "正在扫描附近磨豆机…（点此停止）" : "扫描附近的 BOOKOO Motto80") {
                        if grinder.isScanning { grinder.stopScan() } else { grinder.startScan() }
                    }
                    .font(.caption)
                    NavigationLink {
                        GrinderView(pushedInNavigation: true)
                            .environmentObject(model)
                            .environmentObject(grinder)
                    } label: {
                        Label("打开磨豆机控制台", systemImage: "slider.horizontal.3")
                    }
                    Text("Motto80 用手机蓝牙直连（不在 DATA-S 机身桥接白名单内），可与 BOOKOO 电子秤和咖啡机同时连接。官方当前固件未开放 BLE 远程启停研磨。")
                        .font(.caption2).foregroundStyle(Theme.muted)
                } header: {
                    Label("磨豆机连接（BOOKOO Motto80）", systemImage: "gearshape.2").font(.subheadline.bold())
                }

                Section {
                    // 1. 选择服务商（2 列网格一屏看全，绿点表示已保存 Key）
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("1. 选择服务商")
                                .font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                            Spacer(minLength: 0)
                            Circle().fill(Theme.readyGreen).frame(width: 7, height: 7)
                            Text("已存 Key").font(.caption2).foregroundStyle(Theme.muted)
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(AIProviderCatalog.presets) { p in
                                providerChip(p)
                            }
                        }
                        Text(model.settings.aiPreset.note)
                            .font(.caption2).foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // 2. 填写 API Key（获取链接在旁，粘贴/显隐方便，输入即自动保存不丢字）
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("2. 填写 API Key")
                                .font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                            Spacer(minLength: 0)
                            if !model.settings.aiPreset.helpURL.isEmpty, let helpURL = URL(string: model.settings.aiPreset.helpURL) {
                                Link("去官网获取 Key ↗", destination: helpURL).font(.caption)
                            }
                        }

                        HStack(spacing: 8) {
                            Group {
                                if showKeyPlaintext {
                                    TextField(model.settings.aiPreset.keyPlaceholder, text: $apiKeyInput)
                                        .focused($aiFieldFocus, equals: .key)
                                } else {
                                    SecureField(model.settings.aiPreset.keyPlaceholder, text: $apiKeyInput)
                                        .focused($aiFieldFocus, equals: .key)
                                }
                            }
                            .font(.body.monospaced())
                            .autocapitalization(.none)
                            .disableAutocorrection(true)

                            if !apiKeyInput.isEmpty {
                                Button { showKeyPlaintext.toggle() } label: {
                                    Image(systemName: showKeyPlaintext ? "eye.slash" : "eye")
                                        .font(.subheadline).foregroundStyle(Theme.muted)
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                            }
                            if UIPasteboard.general.hasStrings {
                                Button {
                                    let clip = UIPasteboard.general.string ?? ""
                                    apiKeyInput = clip
                                    applyKeyInputToKeychain()
                                    aiFieldFocus = nil
                                    model.showToast(clip.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "剪贴板为空" : "已粘贴并自动保存 Key")
                                } label: {
                                    Text("粘贴").font(.caption.weight(.medium)).foregroundColor(accentTint)
                                        .padding(.horizontal, 9).padding(.vertical, 5)
                                        .background(accentTint.opacity(0.12)).clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Color.gray.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 10))
                        .onChange(of: apiKeyInput) { _ in
                            applyKeyInputToKeychain()
                        }

                        HStack(spacing: 6) {
                            if model.ai.hasAPIKey {
                                Image(systemName: "checkmark.circle.fill").font(.caption2).foregroundColor(Theme.readyGreen)
                                Text(apiKeyInput.isEmpty ? "原 Key 仍保留在钥匙串（尾号 \(apiKeySuffix)），输入新 Key 即替换" : "已自动保存到钥匙串（尾号 \(apiKeySuffix)）")
                                    .font(.caption2).foregroundColor(Theme.readyGreen)
                                Spacer(minLength: 0)
                                Button("清除 Key") { showClearKeyConfirm = true }
                                    .font(.caption2).buttonStyle(.plain).foregroundStyle(Theme.dangerRed)
                            } else if !apiKeyInput.isEmpty {
                                Text("正在输入…")
                                    .font(.caption2).foregroundStyle(Theme.muted)
                                Spacer(minLength: 0)
                            } else {
                                Text("粘贴或输入后自动保存到本机钥匙串")
                                    .font(.caption2).foregroundStyle(Theme.muted)
                                Spacer(minLength: 0)
                            }
                        }
                    }

                    // 3. 选择模型（胶囊全部平铺换行展示，不藏进横向滚动）
                    VStack(alignment: .leading, spacing: 8) {
                        Text("3. 选择模型")
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                        TextField("", text: $model.settings.aiModel,
                                  prompt: Text(model.settings.aiPreset.model.isEmpty ? "必填：输入模型 ID，如 deepseek-chat / gpt-4o" : "模型名称：可手填，或点下方推荐模型").font(.callout))
                            .focused($aiFieldFocus, equals: .model)
                            .autocapitalization(.none).disableAutocorrection(true)
                            .font(.callout.monospaced())
                            .padding(.horizontal, 12).padding(.vertical, 9)
                            .background(Color.gray.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 10))

                        if !model.settings.aiPreset.models.isEmpty {
                            AIChipFlow(spacing: 6) {
                                ForEach(model.settings.aiPreset.models, id: \.self) { m in
                                    let selected = model.settings.aiModel == m
                                    Button {
                                        model.settings.aiModel = m
                                    } label: {
                                        Text(m)
                                            .font(.caption2.monospaced())
                                            .padding(.horizontal, 10).padding(.vertical, 6)
                                            .background(selected ? accentTint : Color.gray.opacity(0.12))
                                            .foregroundColor(selected ? Color.white : Color.primary)
                                            .clipShape(Capsule())
                                    }.buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // 4. 接口地址与协议（普通服务商默认折叠；自定义接口自动展开）
                    DisclosureGroup(isExpanded: $showAIAdvanced) {
                        VStack(alignment: .leading, spacing: 10) {
                            Picker("接口协议", selection: $model.settings.aiProtocolKind) {
                                Text("OpenAI 兼容").tag("openai")
                                Text("Anthropic Claude").tag("anthropic")
                            }
                            .pickerStyle(.segmented)

                            TextField("API Base URL", text: $model.settings.aiBaseURL,
                                      prompt: Text("https://api.example.com/v1"))
                                .focused($aiFieldFocus, equals: .url)
                                .keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true)
                                .font(.callout.monospaced())
                                .padding(.horizontal, 12).padding(.vertical, 9)
                                .background(Color.gray.opacity(0.08)).clipShape(RoundedRectangle(cornerRadius: 10))

                            Text("支持填根域名、…/v1 或完整 /chat/completions、/v1/messages 地址，App 会自动补全请求路径。")
                                .font(.caption2).foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)

                            if model.settings.aiProviderID != "custom" {
                                HStack {
                                    Spacer(minLength: 0)
                                    Button("恢复官方默认接口与模型") {
                                        let p = model.settings.aiPreset
                                        model.settings.aiBaseURL = p.baseURL
                                        model.settings.aiModel = p.model
                                        model.settings.aiProtocolKind = p.protocolKind.rawValue
                                        model.showToast("已恢复 \(p.shortTitle) 默认接口与模型")
                                    }
                                    .font(.caption).buttonStyle(.bordered)
                                }
                            }
                        }
                        .padding(.top, 8)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.settings.aiProviderID == "custom" ? "接口地址与协议（自定义接口必填）" : "接口地址与协议（高级，默认无需改）")
                                .font(.subheadline)
                            Text(model.settings.aiBaseURL.isEmpty ? "尚未填写 Base URL" : model.settings.aiBaseURL)
                                .font(.caption2.monospaced()).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }

                    // 5. 测试连接主按钮与结果反馈
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            runAITest()
                        } label: {
                            HStack(spacing: 8) {
                                if testingAI {
                                    ProgressView().tint(.white)
                                }
                                Text(testingAI ? "正在测试 \(model.settings.aiProviderShortTitle)…" : "测试连接")
                                    .font(.body.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity).frame(height: 40)
                        }
                        .buttonStyle(.borderedProminent).tint(accentTint)

                        if !aiTestResult.isEmpty {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: aiTestResult.contains("连接成功") ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .font(.caption).foregroundColor(aiTestResult.contains("连接成功") ? Theme.readyGreen : Theme.dangerRed)
                                Text(aiTestResult)
                                    .font(.caption)
                                    .foregroundColor(aiTestResult.contains("连接成功") ? Theme.readyGreen : Theme.dangerRed)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    Toggle("萃取完成后自动请求 AI 复盘（需已配置 Key）", isOn: $model.settings.autoReviewAfterShot)
                    Text("隐私说明：开启 AI 后，你的提问、相关曲线文档、所选历史采样摘要会发送至你选择的 \(model.settings.aiPreset.title) 服务器；不会自动把聊天记录写入机器。各服务商的 Key 按服务商分开保存在本机 iOS 钥匙串中，切换服务商互不影响。")
                        .font(.caption2).foregroundStyle(Theme.muted)
                } header: {
                    Label("AI 助手（DATA.AI）", systemImage: "sparkles").font(.subheadline.bold())
                }
                .id("aiProviderSection")

                Section {
                    Toggle("开启 Open MCP 局域网服务", isOn: Binding(
                        get: { mcpEnabled },
                        set: { v in
                            mcpEnabled = v
                            UserDefaults.standard.set(v, forKey: "mcpEnabled")
                            if v { mcp.start(port: model.settings.mcpPort) } else { mcp.stop() }
                        }
                    ))
                    if mcp.isRunning {
                        HStack { Text("端点"); Spacer(); Text(mcp.endpointText).font(.caption.monospaced()).textSelection(.enabled) }
                        HStack { Text("Token"); Spacer(); Text(String(mcp.token.prefix(10)) + "…").font(.caption.monospaced()) }
                        Button("复制 Token 到剪贴板") { UIPasteboard.general.string = mcp.token; model.showToast("Token 已复制") }
                        Button("重新生成 Token") { mcp.regenerateToken(); model.showToast("已生成新 Token，请同步更新客户端配置") }
                        Text("已服务请求 \(mcp.requestsServed) 次 · \(mcp.statusText)").font(.caption2).foregroundStyle(Theme.muted)
                    }
                    Picker("监听端口", selection: $model.settings.mcpPort) {
                        ForEach([18765, 18766, 19090, 8765], id: \.self) { p in Text(String(p)).tag(p) }
                    }.disabled(mcp.isRunning)
                    Text("客户端 MCP 配置参考：{\"mcpServers\":{\"opendata\":{\"url\":\"\(mcp.endpointText.isEmpty ? "http://手机IP:18765/mcp" : mcp.endpointText)\",\"headers\":{\"Authorization\":\"Bearer <Token>\"}}}}")
                        .font(.caption2.monospaced()).foregroundStyle(Theme.muted)

                    Text("Scope 授权范围").font(.caption.bold()).foregroundStyle(Theme.muted)
                    Toggle("propose：提交曲线/豆子/复盘提案（仅进收件箱）", isOn: $model.settings.mcpAllowPropose)
                    Toggle("write:curves：直接写本地自定义曲线草稿库（不动机器）", isOn: $model.settings.mcpAllowWriteCurves)
                    Toggle("write:notes：直接更新历史复盘备注与评分", isOn: $model.settings.mcpAllowWriteNotes)
                    Toggle("write:beans：修改本地豆仓与准备粉量", isOn: $model.settings.mcpAllowWriteBeans)
                    Toggle("disconnect：允许断开蓝牙链路（不含停萃指令）", isOn: $model.settings.mcpAllowDisconnect)

                    Text("与 OpenHOYI 一致的安全红线：Open MCP 不提供启动萃取、停止萃取或修改锅炉加热开关/温度的工具。提案必须进待确认收件箱，由你在 App 原生界面确认。")
                        .font(.caption2).foregroundStyle(Theme.dangerRed)
                } header: {
                    Label("Open MCP 外部工具接入", systemImage: "network").font(.subheadline.bold())
                }

                Section {
                    if let url = diagURL {
                        ShareLink(item: url) { Label("分享诊断日志文件", systemImage: "square.and.arrow.up") }
                    }
                    Button("生成诊断日志包") {
                        diagURL = try? machine.exportDiagnostics()
                        if diagURL == nil { model.showToast("生成诊断日志失败") }
                    }
                    Link("DATA-S 协议参考：Wendougee SDK", destination: URL(string: "https://github.com/Wendougee/wendougee-sdk")!)
                    Link("OpenHOYI 开源原型（GPL-2.0）", destination: URL(string: "https://github.com/boolean93/openhoyi")!)
                    Link("BOOKOO Motto80 官方 BLE 协议（MIT）", destination: URL(string: "https://github.com/BooKooCode/OpenSource")!)
                    HStack {
                        Text("版本").font(.subheadline)
                        Spacer()
                        Text("0.4.0 (温豆季 DATA-S × Studio UI) · GPL-2.0").font(.caption).foregroundStyle(Theme.muted)
                    }
                    Text("本 App 基于 OpenHOYI（GPL-2.0-only）的界面、图标、表盘、提示词与工具/权限架构移植并适配温豆季 DATA-S，非 OpenHOYI 或温豆季官方出品。协议实现参考公开开源社区资料，尚未经你的真机全面回归，请先使用演示模式和小粉量测试。")
                        .font(.caption2).foregroundStyle(Theme.muted)
                } header: {
                    Label("诊断、来源与关于", systemImage: "doc.text.magnifyingglass").font(.subheadline.bold())
                }
            }
            .navigationTitle("设置")
            .tint(Color(uiColor: UIColor { trait in
                trait.userInterfaceStyle == .dark
                    ? UIColor(red: 0x6E / 255, green: 0xB4 / 255, blue: 1.0, alpha: 1)
                    : UIColor(red: 0x11 / 255, green: 0x11 / 255, blue: 0x13 / 255, alpha: 1)
            }))
            .onAppear {
                mcpEnabled = UserDefaults.standard.bool(forKey: "mcpEnabled")
                scaleBridgeOn = (machine.integrationFlags & 0x04) != 0
                grinderBridgeOn = (machine.integrationFlags & 0x03) != 0
                model.ai.app = model
                model.ai.refreshKeyState()
                refreshAIKeyStatus()
                loadCurrentProviderKey()
                handleAIScrollRequest(proxy: proxy)
            }
            .onReceive(NotificationCenter.default.publisher(for: Notification.Name("opendata.openAISettings"))) { _ in
                loadCurrentProviderKey()
                handleAIScrollRequest(proxy: proxy)
            }
            .confirmationDialog("确定清除 \(model.settings.aiProviderShortTitle) 已保存的 API Key？", isPresented: $showClearKeyConfirm, titleVisibility: .visible) {
                Button("清除 Key", role: .destructive) {
                    model.ai.saveAPIKey("")
                    apiKeyInput = ""
                    aiTestResult = ""
                    refreshAIKeyStatus()
                    model.showToast("已清除当前服务商 Key")
                }
                Button("取消", role: .cancel) {}
            }
            }
        }
    }

    private var accentTint: Color { Theme.accent(model.settings.accentName) }

    private var apiKeySuffix: String {
        let key = model.ai.getAPIKey()
        return key.count <= 4 ? key : String(key.suffix(4))
    }

    private func refreshAIKeyStatus() {
        var ids = Set<String>()
        for p in AIProviderCatalog.presets where model.ai.hasAPIKey(for: p.id) {
            ids.insert(p.id)
        }
        aiConfiguredIDs = ids
    }

    /// 切换服务商：先改 providerID 再回填该家已存 Key（此时 getAPIKey() 已是新家的值，不会误写覆盖）
    private func selectProvider(_ p: AIProviderPreset) {
        if model.settings.aiProviderID != p.id {
            model.settings.aiProviderID = p.id
        }
        loadCurrentProviderKey()
        aiTestResult = ""
        showAIAdvanced = (p.id == "custom")
        model.ai.refreshKeyState()
        refreshAIKeyStatus()
    }

    private func loadCurrentProviderKey() {
        apiKeyInput = model.ai.getAPIKey()
        aiFieldFocus = nil
        if model.settings.aiProviderID == "custom" {
            showAIAdvanced = true
        }
    }

    /// 仅当输入了非空且与当前已存 Key 不同步的文本时写入钥匙串；清空输入框不删除已存 Key（删除走「清除 Key」确认）
    private func applyKeyInputToKeychain() {
        let trimmed = apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != model.ai.getAPIKey() else { return }
        model.ai.saveAPIKey(trimmed)
        refreshAIKeyStatus()
    }

    private func runAITest() {
        applyKeyInputToKeychain()
        aiFieldFocus = nil
        guard model.ai.hasAPIKey else {
            aiTestResult = "请先填写或粘贴 API Key（可点上方「去官网获取 Key」申请）。"
            return
        }
        guard !model.settings.aiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            showAIAdvanced = true
            aiTestResult = "请先填写 API Base URL 接口地址。"
            return
        }
        guard !model.settings.aiModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            aiTestResult = "请先填写或点选一个模型名称后再测试。"
            return
        }
        testingAI = true
        aiTestResult = ""
        Task { @MainActor in
            let r = await model.testAIConnection()
            aiTestResult = r
            testingAI = false
        }
    }

    private func handleAIScrollRequest(proxy: ScrollViewProxy) {
        guard UserDefaults.standard.bool(forKey: "opendata.pendingAISectionScroll") else { return }
        UserDefaults.standard.set(false, forKey: "opendata.pendingAISectionScroll")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            withAnimation {
                proxy.scrollTo("aiProviderSection", anchor: .top)
            }
        }
    }

    @ViewBuilder
    private func providerChip(_ p: AIProviderPreset) -> some View {
        let isCur = model.settings.aiProviderID == p.id
        let configured = aiConfiguredIDs.contains(p.id)
        Button {
            selectProvider(p)
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(configured ? Theme.readyGreen : Color.gray.opacity(0.35))
                    .frame(width: 7, height: 7)
                Text(p.shortTitle)
                    .font(.caption.weight(isCur ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if p.id == "custom" {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 9)).opacity(0.75)
                }
            }
            .frame(maxWidth: .infinity).frame(height: 32)
            .background(isCur ? accentTint : Color.gray.opacity(0.11))
            .foregroundColor(isCur ? Color.white : Color.primary)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// 简单自适应流式布局（iOS 16 兼容）：模型胶囊按宽度自动换行全部展示
private struct AIChipFlow: Layout {
    var spacing: CGFloat = 6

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
