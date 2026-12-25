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
    @State private var testingAI = false
    @State private var aiTestResult = ""
    @State private var aiConfiguredIDs: Set<String> = []
    @State private var mcpEnabled = UserDefaults.standard.bool(forKey: "mcpEnabled")
    @State private var scaleBridgeOn = false
    @State private var grinderBridgeOn = false
    @State private var diagURL: URL? = nil
    @State private var showClearShotsConfirm = false

    var body: some View {
        NavigationStack {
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
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("AI 服务商", selection: $model.settings.aiProviderID) {
                            ForEach(AIProviderCatalog.presets) { p in
                                Text(p.title).tag(p.id)
                            }
                        }
                        .onChange(of: model.settings.aiProviderID) { _ in
                            apiKeyInput = ""
                            aiTestResult = ""
                            model.ai.refreshKeyState()
                            refreshAIKeyStatus()
                        }
                        Text(model.settings.aiPreset.note)
                            .font(.caption2).foregroundStyle(Theme.muted)
                    }

                    if !aiConfiguredIDs.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("已存 Key 的服务商（点击直接切换）").font(.caption).foregroundStyle(Theme.muted)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(AIProviderCatalog.presets) { p in
                                        if aiConfiguredIDs.contains(p.id) {
                                            let isCur = model.settings.aiProviderID == p.id
                                            Button {
                                                model.settings.aiProviderID = p.id
                                                apiKeyInput = ""
                                                aiTestResult = ""
                                                model.ai.refreshKeyState()
                                            } label: {
                                                HStack(spacing: 4) {
                                                    Image(systemName: isCur ? "checkmark.circle.fill" : "key.fill").font(.caption2)
                                                    Text(p.shortTitle).font(.caption)
                                                }
                                                .padding(.horizontal, 10).padding(.vertical, 6)
                                                .background(isCur ? accentTint.opacity(0.14) : Color.clear)
                                                .foregroundColor(isCur ? accentTint : Color.primary)
                                                .clipShape(Capsule())
                                                .overlay(Capsule().stroke(isCur ? accentTint : Color.gray.opacity(0.3), lineWidth: 1))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Picker("接口协议", selection: $model.settings.aiProtocolKind) {
                            Text("OpenAI 兼容").tag("openai")
                            Text("Anthropic Claude").tag("anthropic")
                        }
                        .pickerStyle(.segmented)
                        SecureField(model.settings.aiPreset.keyPlaceholder, text: $apiKeyInput)
                            .autocapitalization(.none).disableAutocorrection(true)
                        HStack(spacing: 10) {
                            Button("保存 Key") {
                                if apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    model.showToast("请先输入要保存的 API Key")
                                } else {
                                    model.ai.saveAPIKey(apiKeyInput)
                                    apiKeyInput = ""
                                    refreshAIKeyStatus()
                                    model.showToast("\(model.settings.aiProviderShortTitle) API Key 已保存到钥匙串")
                                }
                            }.buttonStyle(.bordered).tint(accentTint)
                            if model.ai.hasAPIKey {
                                Button("清除") {
                                    model.ai.saveAPIKey("")
                                    refreshAIKeyStatus()
                                    model.showToast("已清除当前服务商 Key")
                                }.buttonStyle(.bordered)
                            }
                            Spacer(minLength: 0)
                            Text(model.ai.hasAPIKey ? "当前 Key 已保存" : "当前未存 Key")
                                .font(.caption2)
                                .foregroundColor(model.ai.hasAPIKey ? Theme.readyGreen : Theme.muted)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        TextField("API Base URL（自定义可改）", text: $model.settings.aiBaseURL, prompt: Text("https://api.example.com/v1"))
                            .keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true)
                            .font(.callout.monospaced())
                        TextField("模型名称（可手填模型 ID 或 ep-接入点）", text: $model.settings.aiModel, prompt: Text("例如 deepseek-chat"))
                            .autocapitalization(.none).disableAutocorrection(true)
                            .font(.callout.monospaced())
                        if !model.settings.aiPreset.models.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(model.settings.aiPreset.models, id: \.self) { m in
                                        let selected = model.settings.aiModel == m
                                        Button {
                                            model.settings.aiModel = m
                                        } label: {
                                            Text(m)
                                                .font(.caption2.monospaced())
                                                .padding(.horizontal, 9).padding(.vertical, 6)
                                                .background(selected ? accentTint : Color.gray.opacity(0.12))
                                                .foregroundColor(selected ? Color.white : Color.primary)
                                                .clipShape(Capsule())
                                        }.buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 12) {
                            Button(testingAI ? "测试中…" : "测试连接") {
                                if !apiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    model.ai.saveAPIKey(apiKeyInput)
                                    apiKeyInput = ""
                                    refreshAIKeyStatus()
                                }
                                testingAI = true
                                aiTestResult = ""
                                Task { @MainActor in
                                    let r = await model.testAIConnection()
                                    aiTestResult = r
                                    testingAI = false
                                }
                            }
                            .disabled(testingAI)
                            .buttonStyle(.bordered)
                            if !model.settings.aiPreset.helpURL.isEmpty, let helpURL = URL(string: model.settings.aiPreset.helpURL) {
                                Link("获取 / 管理 Key ↗", destination: helpURL).font(.caption)
                            }
                            Spacer(minLength: 0)
                        }
                        if !aiTestResult.isEmpty {
                            Text(aiTestResult)
                                .font(.caption2)
                                .foregroundColor(aiTestResult.contains("连接成功") ? Theme.readyGreen : Theme.dangerRed)
                        }
                    }

                    Toggle("萃取完成后自动请求 AI 复盘（需已配置 Key）", isOn: $model.settings.autoReviewAfterShot)
                    Text("隐私说明：开启 AI 后，你的提问、相关曲线文档、所选历史采样摘要会发送至你选择的 \(model.settings.aiPreset.title) 服务器；不会自动把聊天记录写入机器。各服务商的 Key 按服务商分开保存在本机 iOS 钥匙串中。")
                        .font(.caption2).foregroundStyle(Theme.muted)
                } header: {
                    Label("AI 助手（DATA.AI）", systemImage: "sparkles").font(.subheadline.bold())
                }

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
                        Text("0.3.5 (温豆季 DATA-S × Studio UI) · GPL-2.0").font(.caption).foregroundStyle(Theme.muted)
                    }
                    Text("本 App 基于 OpenHOYI（GPL-2.0-only）的界面、图标、表盘、提示词与工具/权限架构移植并适配温豆季 DATA-S，非 OpenHOYI 或温豆季官方出品。协议实现参考公开开源社区资料，尚未经你的真机全面回归，请先使用演示模式和小粉量测试。")
                        .font(.caption2).foregroundStyle(Theme.muted)
                } header: {
                    Label("诊断、来源与关于", systemImage: "doc.text.magnifyingglass").font(.subheadline.bold())
                }
            }
            .navigationTitle("设置")
            .tint(Color(hex: 0x111113))
            .onAppear {
                mcpEnabled = UserDefaults.standard.bool(forKey: "mcpEnabled")
                scaleBridgeOn = (machine.integrationFlags & 0x04) != 0
                grinderBridgeOn = (machine.integrationFlags & 0x03) != 0
                model.ai.app = model
                model.ai.refreshKeyState()
                refreshAIKeyStatus()
            }
        }
    }

    private var accentTint: Color { Theme.accent(model.settings.accentName) }

    private func refreshAIKeyStatus() {
        var ids = Set<String>()
        for p in AIProviderCatalog.presets where model.ai.hasAPIKey(for: p.id) {
            ids.insert(p.id)
        }
        aiConfiguredIDs = ids
    }
}
