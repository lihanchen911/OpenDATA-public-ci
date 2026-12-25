import SwiftUI
import OpenDATACore

struct ScaleView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var scale: DirectScaleManager
    @EnvironmentObject private var machine: MachineManager

    private var accent: OHThemeKey { OHThemeKey.fromStored(model.settings.accentName) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 8) {
                        Text("实时液重").font(.caption).foregroundStyle(Theme.muted)
                        Text(String(format: "%.1f", scale.isConnected ? scale.weightG : machine.telemetry.weightG))
                            .font(.system(size: 64, weight: .heavy, design: .rounded)).foregroundStyle(Theme.ink)
                        Text("g · 流速 \(String(format: "%.2f", scale.isConnected ? scale.flowMlS : machine.telemetry.flowMlS)) g/s")
                            .font(.subheadline).foregroundStyle(Theme.muted)
                        HStack(spacing: 16) {
                            if scale.isConnected {
                                Button("去皮 (Tare)") { Task { let ok = await scale.tare(); model.showToast(ok ? "去皮成功" : "去皮未完成或超时") } }
                                    .buttonStyle(.borderedProminent).tint(accent.accent)
                                Button("断开直连秤") { scale.disconnect() }.buttonStyle(.bordered)
                            }
                            if let b = scale.batteryPercent, scale.isConnected { Text("电量 \(b)%").font(.caption).foregroundStyle(Theme.muted) }
                        }
                        Text(scale.statusText).font(.caption2).foregroundStyle(Theme.muted)
                    }.cardStyle()

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("手机直连电子秤（BLE）").font(.headline)
                            Spacer()
                            Button(scale.isScanning ? "停止" : "扫描") {
                                if scale.isScanning { scale.stopScan() } else { scale.startScan() }
                            }.font(.caption.bold())
                        }
                        Text("支持泰摩黑镜 ESP / 泰摩标准款 / BOOKOO（公开协议）。直连秤在独立页面配对时自动优先本页面；与机身桥二选一或互为补充。")
                            .font(.caption2).foregroundStyle(Theme.muted)
                        ForEach(scale.candidates, id: \.name) { c in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(c.name).font(.subheadline.bold())
                                    Text("\(kindLabel(c.kind)) · 信号 \(c.rssi) dBm").font(.caption2).foregroundStyle(Theme.muted)
                                }
                                Spacer()
                                Button("连接") { scale.connect(candidate: c) }.font(.caption).buttonStyle(.bordered).tint(accent.accent)
                            }.padding(8).background(Theme.softCard).clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        Button("连接演示电子秤（无需硬件测试）") { scale.connectDemoScale(kind: .timemoreESP) }
                            .font(.caption).buttonStyle(.bordered)
                    }.cardStyle()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("咖啡机桥接电子秤（走机器寄存器）").font(.headline)
                        Text("若电子秤已绑在 DATA-S 机身上，可让手机直接读取机器桥接读数：").font(.caption).foregroundStyle(Theme.muted)
                        HStack {
                            Button("扫描机身附近秤") { model.runAsyncAction("扫描秤") { try await machine.scanMachineScales() } }.buttonStyle(.bordered).tint(accent.accent)
                            if !machine.foundScaleNames.isEmpty {
                                Text("找到 \(machine.foundScaleNames.count) 个").font(.caption).foregroundStyle(Theme.muted)
                            }
                        }
                        ForEach(machine.foundScaleNames, id: \.self) { name in
                            HStack {
                                Text(name).font(.subheadline)
                                Spacer()
                                Button("通过咖啡机连接") { model.runAsyncAction("连接秤") { try await machine.connectMachineScale(named: name) } }.font(.caption).buttonStyle(.bordered)
                            }
                        }
                        if machine.connectedScaleName != nil {
                            Button("断开机身桥秤") { model.runAsyncAction("断开秤") { try await machine.disconnectMachineScale() } }.font(.caption).foregroundStyle(Theme.dangerRed)
                        }
                        Picker("液重寄存器来源", selection: $model.settings.weightSource) {
                            ForEach(WeightRegisterSource.allCases, id: \.self) { src in Text(src.label).tag(src) }
                        }
                    }.cardStyle()
                }.padding(14)
            }
            .background(Theme.pageBg(for: .light))
            .navigationTitle("电子秤")
        }
    }

    private func kindLabel(_ k: DirectScaleKind) -> String {
        switch k {
        case .timemoreESP: return "泰摩黑镜 ESP"
        case .timemoreStandard: return "泰摩标准款"
        case .bookoo: return "BOOKOO"
        }
    }
}
