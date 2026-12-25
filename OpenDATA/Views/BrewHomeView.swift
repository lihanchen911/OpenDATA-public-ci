import SwiftUI
import OpenDATACore

struct BrewHomeView: View {
    var openTab: (Int) -> Void
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @EnvironmentObject private var scale: DirectScaleManager
    @EnvironmentObject private var closedLoop: ClosedLoopController

    @State private var showStartConfirm = false
    @State private var showManualSheet = false
    @State private var liveShowWeight = true
    @State private var liveShowTemp = false

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    topConnectionBar

                    if machine.telemetry.hasAlarm {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.white)
                            VStack(alignment: .leading) {
                                Text(machine.telemetry.errorText ?? "机器报警").font(.headline).foregroundStyle(.white)
                                Text("AI 自动启动与萃取已被门禁锁定，请处理报警后再继续。").font(.caption).foregroundStyle(.white.opacity(0.9))
                            }
                            Spacer()
                        }
                        .padding(12)
                        .background(Theme.dangerRed)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }

                    if machine.isBrewingLikeState || closedLoop.phase == .extracting {
                        liveExtractionCard
                    }

                    boilerCards

                    selectedRecipePanel

                    quickRecipeSection

                    toolButtons

                    Text("曲线格式：\(machine.effectiveFormat.label) · 秤源：\(machine.weightSource.label)")
                        .font(.caption2).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
            }
            .background(Theme.pageBackground)
            .navigationTitle("OpenDATA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { openTab(2) } label: { Image(systemName: "sparkles") }
                        .accessibilityLabel("打开 DATA.AI")
                }
            }
            .sheet(isPresented: $showManualSheet) { ManualControlSheet() }
            .confirmationDialog("确认开始萃取？", isPresented: $showStartConfirm, titleVisibility: .visible) {
                Button("已放好手柄与杯子，下发并萃取", role: .destructive) { startSelectedProfile() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("请先完成布粉、压粉并确认手柄锁紧、杯子放置平稳。萃取中随时可点红色停止键或机身物理按键停机。")
            }
        }
    }

    private var topConnectionBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(machine.isMockMode ? "演示模式（仿真 DATA-S）" : machine.connectedDeviceName)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text("\(machine.runStatus.label) · 冲泡 \(String(format: "%.1f", machine.telemetry.brewTempC))°C / 蒸汽 \(String(format: "%.1f", machine.telemetry.steamTempC))°C")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            StatusBadge(text: machine.isConnected ? (machine.isReady ? "已连接" : "初始化中") : "未连接", ok: machine.isConnected && machine.isReady)
            if !machine.isConnected {
                Button("连接") { openTab(4) }.buttonStyle(.bordered).controlSize(.small)
            }
        }
        .padding(12)
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var liveExtractionCard: some View {
        let t = machine.telemetry
        let currentYield: Double = {
            if closedLoop.phase == .extracting { return closedLoop.liveYieldG }
            if !model.liveCurveSamples.isEmpty { return model.liveCurveSamples.last?.weight ?? 0 }
            return max(0, t.weightG)
        }()
        let elapsed = model.liveCurveSamples.last?.time ?? t.elapsedSeconds
        let activeProfile = closedLoop.phase == .extracting ? (closedLoop.candidate ?? model.selectedProfile) : model.selectedProfile

        return VStack(spacing: 10) {
            HStack {
                Text("正在萃取").font(.title3.bold()).foregroundStyle(Theme.pressureBlue)
                Spacer()
                Text(String(format: "%.1fs", elapsed)).font(.title3.monospacedDigit()).bold()
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                MetricBox(title: "压力", value: String(format: "%.1f", t.pressureBar), unit: "bar", color: Theme.pressureBlue, compact: true)
                MetricBox(title: "流量", value: String(format: "%.1f", t.flowMlS), unit: "ml/s", color: Theme.flowTeal, compact: true)
                MetricBox(title: "液重", value: String(format: "%.1f", currentYield), unit: "g", color: Theme.weightGreen, compact: true)
                MetricBox(title: "水温", value: String(format: "%.1f", t.brewTempC), unit: "°C", color: Theme.tempAmber, compact: true)
            }
            CurveChartView(profile: activeProfile, samples: model.liveCurveSamples, showTargets: true,
                           showWeight: liveShowWeight, showTemp: liveShowTemp, height: 225)
            HStack {
                Toggle("液重", isOn: $liveShowWeight).font(.caption)
                Toggle("水温", isOn: $liveShowTemp).font(.caption)
            }
            .padding(.horizontal, 6)
            HStack(spacing: 10) {
                Button("曲线库", action: { openTab(1) }).buttonStyle(.bordered)
                Button(role: .destructive) {
                    Task { try? await machine.stopBrewing() }
                } label: {
                    Label("停止萃取", systemImage: "stop.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.dangerRed)
            }
        }
        .cardStyle()
    }

    private var boilerCards: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            boilerCard(title: "冲泡锅炉", current: machine.telemetry.brewTempC, target: machine.config.brewTempTarget,
                       enabled: machine.config.brewBoilerEnabled, accent: Theme.tempAmber,
                       onToggle: { on in model.runAsyncAction("切换冲泡锅炉") { try await self.machine.setBoiler(brewEnabled: on) } },
                       onTarget: { t in model.runAsyncAction("设置冲泡温度") { try await self.machine.setBrewTemperature(t) } },
                       range: 85...100)

            boilerCard(title: "蒸汽锅炉", current: machine.telemetry.steamTempC, target: machine.config.steamTempTarget,
                       enabled: machine.config.steamBoilerEnabled, accent: .orange,
                       onToggle: { on in model.runAsyncAction("切换蒸汽锅炉") { try await self.machine.setBoiler(steamEnabled: on) } },
                       onTarget: { t in model.runAsyncAction("设置蒸汽温度") { try await self.machine.setSteamTemperature(t) } },
                       range: 105...135)
        }
    }

    private func boilerCard(title: String, current: Double, target: Int, enabled: Bool, accent: Color,
                            onToggle: @escaping (Bool) -> Void, onTarget: @escaping (Int) -> Void,
                            range: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle().fill(enabled ? Color.green : Color.gray.opacity(0.4)).frame(width: 9, height: 9)
                Text(title).font(.subheadline.bold())
                Spacer()
            }
            Toggle("", isOn: Binding(get: { enabled }, set: onToggle)).labelsHidden()
                .tint(Theme.accent(model.settings.accentName))
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(String(format: "%.1f", current)).font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(accent)
                Text("/ \(target)°C").font(.caption).foregroundStyle(.secondary)
            }
            Stepper("目标 \(target)°C", value: Binding(get: { target }, set: { onTarget($0) }), in: range)
                .font(.caption)
        }
        .cardStyle()
        .disabled(!machine.isReady && !machine.isMockMode)
    }

    private var selectedRecipePanel: some View {
        let p = model.selectedProfile
        let canStart = (machine.isConnected && machine.isReady) || machine.isMockMode
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("已选择").font(.caption).foregroundStyle(.secondary)
                    Text(p.name).font(.title3.bold())
                }
                Spacer()
                Button { openTab(1) } label: { Label("编辑", systemImage: "slider.horizontal.3").font(.caption.weight(.semibold)) }
                    .buttonStyle(.bordered).controlSize(.small)
            }

            HStack(spacing: 12) {
                Label(p.roastTag, systemImage: "leaf").font(.caption).foregroundStyle(.secondary)
                Label("\(p.brewTempC)°C", systemImage: "thermometer.medium").font(.caption)
                Label("\(Int(p.finishValue))\(p.finishKind == .weight ? "g" : "mL")", systemImage: "scalemass").font(.caption)
                Label("\(p.stages.count) 段", systemImage: "rectangle.stack").font(.caption)
            }

            CurveChartView(profile: p, samples: [], showTargets: true, height: 135)

            VStack(spacing: 6) {
                ForEach(Array(p.stages.enumerated()), id: \.element.id) { idx, s in
                    HStack(spacing: 8) {
                        Text("\(idx + 1)").font(.caption2.bold()).frame(width: 20, height: 20).background(Color.primary.opacity(0.08)).clipShape(Circle())
                        Text(s.label).font(.subheadline).bold()
                        Spacer()
                        Text(s.priority == .pressure ? String(format: "%.1f bar", s.pressure) : String(format: "%.1f ml/s", s.flow))
                            .font(.caption.monospacedDigit()).foregroundStyle(s.priority == .pressure ? Theme.pressureBlue : Theme.flowTeal)
                        Text("\(s.duration)s" + (s.waitAfter > 0 ? " + 停\(s.waitAfter)s" : ""))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }

            Button { showStartConfirm = true } label: {
                Label(canStart ? "下发并启动萃取" : "连接咖啡机后开始", systemImage: canStart ? "play.fill" : "bluetooth")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent(model.settings.accentName))
            .disabled(!canStart)

            Button {
                model.runAsyncAction("下发曲线") { _ = try await machine.uploadProfile(p); model.showToast(machine.lastUploadSummary) }
            } label: {
                Label("仅下发到机器工作槽（不启动）", systemImage: "arrow.up.to.line").font(.subheadline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(!canStart || machine.isBrewingLikeState)

            Text(machine.lastUploadSummary).font(.caption2).foregroundStyle(machine.lastUploadVerified ? .green : .secondary).lineLimit(2)
        }
        .cardStyle()
    }

    private var quickRecipeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("快速选择曲线").font(.headline)
                Spacer()
                Button("全部 \(model.allProfiles.count)") { openTab(1) }.font(.caption)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(model.allProfiles.prefix(8)) { p in
                        Button {
                            model.selectedProfileID = p.id
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(p.roastTag).font(.caption2).foregroundStyle(.secondary)
                                    Spacer()
                                    if model.selectedProfileID == p.id {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent(model.settings.accentName))
                                    }
                                }
                                Text(p.name).font(.subheadline.bold()).lineLimit(1)
                                CurveChartView(profile: p, samples: [], showWeight: false, compact: true, height: 55)
                                Text("\(p.brewTempC)°C · \(Int(p.finishValue))\(p.finishKind == .weight ? "g" : "mL")")
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            .padding(11)
                            .frame(width: 178)
                            .background(Theme.cardBackground)
                            .overlay(RoundedRectangle(cornerRadius: 18).stroke(model.selectedProfileID == p.id ? Theme.accent(model.settings.accentName) : Color.clear, lineWidth: 2))
                            .clipShape(RoundedRectangle(cornerRadius: 18))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var toolButtons: some View {
        HStack(spacing: 10) {
            Button { showManualSheet = true } label: {
                Label("手动与自由变压", systemImage: "dial.high").font(.subheadline.bold()).frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(.bordered)

            Button { openTab(2) } label: {
                Label("AI 闭环调参", systemImage: "sparkles").font(.subheadline.bold()).frame(maxWidth: .infinity).padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent(model.settings.accentName).opacity(0.88))
        }
    }

    private func startSelectedProfile() {
        let p = model.selectedProfile
        model.runAsyncAction("启动萃取", successText: "已发送曲线并下发启动") {
            try await self.machine.startProfileBrew(p)
        }
    }
}

struct ManualControlSheet: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @Environment(\.dismiss) private var dismiss

    @State private var tab = 0
    @State private var manualTime: Double = 30
    @State private var manualPressure: Double = 8.5
    @State private var freePriority: StagePriority = .pressure
    @State private var freeTarget: Double = 6.0
    @State private var showGrindCleanConfirm = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Picker("模式", selection: $tab) {
                        Text("手动定压").tag(0)
                        Text("自由变压/变流").tag(1)
                        Text("冲洗/清洁").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 4)

                    if tab == 0 { manualTab }
                    else if tab == 1 { freeTab }
                    else { cleanTab }
                }
                .padding()
            }
            .background(Theme.pageBackground)
            .navigationTitle("手动控制工具")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } } }
            .confirmationDialog("确认执行冲洗/清洁循环？", isPresented: $showGrindCleanConfirm) {
                Button("确认开始", role: .destructive) { model.runAsyncAction("启动冲洗") { try await machine.startCleaning() } }
                Button("取消", role: .cancel) {}
            } message: {
                Text(" DATA-S 原生清洗流程会持续进出水。使用反向冲洗药粉时请确认使用盲碗并按官方维护规范操作。")
            }
        }
    }

    private var manualTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("通过机身手动萃取线圈（154）启动，参数写入寄存器 17（时间×10）与 19（压力×10）。到设定时间或压力条件由机身原生逻辑结束，也可随时手动停止。")
                .font(.caption).foregroundStyle(.secondary)
            VStack(alignment: .leading) {
                Text("目标压力：\(String(format: "%.1f", manualPressure)) bar").font(.headline)
                Slider(value: $manualPressure, in: 1...12, step: 0.1).tint(Theme.pressureBlue)
            }
            VStack(alignment: .leading) {
                Text("萃取时间：\(Int(manualTime)) 秒").font(.headline)
                Slider(value: $manualTime, in: 3...90, step: 1).tint(Theme.accent(model.settings.accentName))
            }
            HStack(spacing: 12) {
                Button {
                    model.runAsyncAction("启动手动萃取") { try await machine.startManualBrew(timeS: manualTime, pressureBar: manualPressure) }
                } label: { Label("开始手动萃取", systemImage: "play.fill").frame(maxWidth: .infinity).padding(.vertical, 6) }
                .buttonStyle(.borderedProminent)
                .disabled(!machine.isReady || machine.isBrewingLikeState)

                Button(role: .destructive) {
                    model.runAsyncAction("停止手动萃取") { try await machine.stopBrewing() }
                } label: { Text("停止").frame(maxWidth: .infinity).padding(.vertical, 6) }
                .buttonStyle(.borderedProminent)
            }
            Text("机器当前状态：\(machine.runStatus.label)").font(.caption).foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    private var freeTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("自由模式在启动前选定「压力优先」或「流量优先」，运行中不支持直接切换轴。启动后目标值写入寄存器 1419 对（压力×10 或 流量×10）。")
                .font(.caption).foregroundStyle(.secondary)
            Picker("控制轴", selection: $freePriority) {
                Text("压力优先").tag(StagePriority.pressure)
                Text("流量优先").tag(StagePriority.flow)
            }
            .pickerStyle(.segmented)
            .disabled(machine.runStatus == .freeVariable)

            if freePriority == .pressure {
                VStack(alignment: .leading) {
                    Text("目标压力：\(String(format: "%.1f", freeTarget)) bar").font(.headline)
                    Slider(value: $freeTarget, in: 0...12, step: 0.1).tint(Theme.pressureBlue)
                }
            } else {
                VStack(alignment: .leading) {
                    Text("目标流量：\(String(format: "%.1f", freeTarget)) ml/s").font(.headline)
                    Slider(value: $freeTarget, in: 0...10, step: 0.1).tint(Theme.flowTeal)
                }
            }

            if machine.runStatus == .freeVariable {
                HStack(spacing: 10) {
                    Button("应用新目标") {
                        model.runAsyncAction("更新自由目标") { try await machine.updateFreeVariableTarget(mode: freePriority, target: freeTarget) }
                    }.buttonStyle(.borderedProminent)
                    Button("停止自由萃取", role: .destructive) {
                        model.runAsyncAction("停止自由萃取") { try await machine.stopBrewing() }
                    }.buttonStyle(.borderedProminent).tint(.red)
                }
            } else {
                Button("启动自由模式") {
                    model.runAsyncAction("启动自由模式") { try await machine.startFreeVariable(mode: freePriority, target: freeTarget) }
                }.buttonStyle(.borderedProminent).disabled(!machine.isReady || machine.isBrewingLikeState)
            }
            Text("机器状态：\(machine.runStatus.label) · 当前压力 \(String(format: "%.2f", machine.telemetry.pressureBar)) bar · 流量 \(String(format: "%.1f", machine.telemetry.flowMlS)) ml/s")
                .font(.caption).foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    private var cleanTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("当前状态：\(machine.runStatus.label)", systemImage: "drop.fill").font(.headline)
            Text("点动冲洗线圈（155）启动或切换机身原生清洁流程。机身参数区当前清洗时间 \(String(format: "%.1f", machine.config.cleaningTimeS))s、间隔 \(String(format: "%.1f", machine.config.cleaningStandbyS))s、次数 \(machine.config.cleaningCount)。")
                .font(.subheadline).foregroundStyle(.secondary)
            HStack {
                Button("启动冲洗/清洁") { showGrindCleanConfirm = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(!machine.isReady || machine.runStatus != .idle)
                Button("停止冲洗") { model.runAsyncAction("停止清洁") { try await machine.stopBrewing() } }
                    .buttonStyle(.bordered).disabled(machine.runStatus != .cleaning)
            }
        }
        .cardStyle()
    }
}
