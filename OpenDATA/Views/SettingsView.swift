// Settings categories & Open MCP Scope model adapted from OpenHOYI (GPL-2.0).
import SwiftUI
import OpenDATACore
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @EnvironmentObject private var scale: DirectScaleManager
    @EnvironmentObject private var mcp: LocalMCPServer

    @State private var apiKeyInput = ""
    @State private var testingAI = false
    @State private var aiTestResult = ""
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
                    Toggle("底部导航显示「秤」", isOn: $model.settings.showScaleInNav)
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
                    Toggle("机身桥接磨豆机", isOn: Binding(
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
                    SecureField("输入 DeepSeek API Key（sk-...）", text: $apiKeyInput)
                    HStack {
                        Button("保存 Key") {
                            model.ai.saveAPIKey(apiKeyInput)
                            apiKeyInput = ""
                            model.showToast("DeepSeek API Key 已保存到钥匙串")
                        }.buttonStyle(.bordered).tint(Theme.accent(model.settings.accentName))
                        Button(model.ai.hasAPIKey ? "清除 Key" : "未设置 Key") {
                            if model.ai.hasAPIKey { model.ai.saveAPIKey(""); model.showToast("已清除 API Key") }
                        }.buttonStyle(.bordered)
                    }
                    HStack {
                        Button(testingAI ? "测试中…" : "测试连接") {
                            if !apiKeyInput.isEmpty { model.ai.saveAPIKey(apiKeyInput); apiKeyInput = "" }
                            testingAI = true; aiTestResult = ""
                            Task { await model.testAIConnection(); testingAI = false }
                        }.disabled(testingAI)
                        if model.toastText != nil && !testingAI { Text(model.toastText ?? "").font(.caption2).foregroundStyle(Theme.muted).lineLimit(1) }
                    }
                    Picker("模型", selection: $model.settings.deepseekModel) {
                        Text("deepseek-chat（V3/V4 对话）").tag("deepseek-chat")
                        Text("deepseek-reasoner").tag("deepseek-reasoner")
                    }
                    TextField("API Base URL", text: $model.settings.deepseekBaseURL).keyboardType(.URL).autocapitalization(.none)
                    Toggle("萃取完成后自动请求 AI 复盘（需已配置 Key）", isOn: $model.settings.autoReviewAfterShot)
                    Text("隐私说明：开启 AI 后，你的提问、相关曲线文档、所选历史采样摘要会发送至 DeepSeek 服务器；不会自动把聊天记录写入机器。DeepSeek Key 保存在本机 iOS 钥匙串中。")
                        .font(.caption2).foregroundStyle(Theme.muted)
                } header: {
                    Label("AI 助手（HOYI.AI）", systemImage: "sparkles").font(.subheadline.bold())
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
                    HStack {
                        Text("版本").font(.subheadline)
                        Spacer()
                        Text("0.3.0 (OpenHOYI Studio UI 适配) · GPL-2.0").font(.caption).foregroundStyle(Theme.muted)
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
            }
        }
    }
}
