import SwiftUI
import OpenDATACore

struct ClosedLoopView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var closedLoop: ClosedLoopController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ClosedLoopBody(cl: closedLoop)
            .navigationTitle("跨杯自动闭环调参")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } } }
            .onAppear {
                closedLoop.autonomy = AutonomyLevel(rawValue: model.settings.defaultAutonomyRaw) ?? .l2SemiAuto
                closedLoop.refreshChecks()
            }
    }
}

private struct ClosedLoopBody: View {
    @ObservedObject var cl: ClosedLoopController
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager

    private var accent: OHThemeKey { OHThemeKey.fromStored(model.settings.accentName) }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("自主等级").font(.headline)
                    Picker("自主等级", selection: $cl.autonomy) {
                        Text("L1 建议").tag(AutonomyLevel.l1Suggest)
                        Text("L2 半自动").tag(AutonomyLevel.l2SemiAuto)
                        Text("L3 全自动").tag(AutonomyLevel.l3SupervisedBatch)
                    }.pickerStyle(.segmented)
                    Text(cl.autonomy.detail).font(.caption).foregroundStyle(Theme.muted)
                    if cl.autonomy == .l3SupervisedBatch {
                        Text("L3 会在门禁全部通过、秤桥或直连秤在线且回读校验成功时自动进入倒计时开萃；请严格遵守批次上限并在场看护。")
                            .font(.caption2).foregroundStyle(Theme.dangerRed)
                    }
                }.cardStyle()

                VStack(alignment: .leading, spacing: 8) {
                    Text("豆子与目标").font(.headline)
                    TextField("豆子名称", text: $cl.bean.beanName).textFieldStyle(.roundedBorder)
                    Picker("烘焙度", selection: $cl.bean.roastLevel) {
                        ForEach(RoastLevel.allCases, id: \.self) { r in Text(r.label).tag(r) }
                    }
                    Picker("处理法", selection: $cl.bean.process) {
                        ForEach(ProcessMethod.allCases, id: \.self) { p in Text(p.label).tag(p) }
                    }
                    if cl.bean.process == .other { TextField("自定义处理法", text: $cl.bean.customProcess).textFieldStyle(.roundedBorder) }
                    HStack {
                        Stepper("粉量 \(Int(cl.bean.doseG))g", value: $cl.bean.doseG, in: 12...24, step: 0.5)
                    }
                    Stepper("目标液重 \(Int(cl.bean.targetYieldG))g", value: $cl.bean.targetYieldG, in: 20...60, step: 1)
                    TextField("目标口感（如：甜感突出、低酸均衡）", text: $cl.bean.styleGoal).textFieldStyle(.roundedBorder)
                    TextField("当前研磨参考", text: $cl.bean.grindNote).textFieldStyle(.roundedBorder)
                    Stepper("本批最多杯数：\(cl.batchSize)", value: $cl.batchSize, in: 1...10)
                    HStack { Text("杯间倒计时（秒）").font(.subheadline); Spacer(); Stepper("", value: $cl.interShotCountdown, in: 60...600, step: 30).labelsVisibility(.hidden) }
                    Text("安全硬上限：\(Int(cl.hardMaxShotSeconds))s · 秤源：\(cl.scaleSourceDescription)").font(.caption2).foregroundStyle(Theme.muted)
                    Toggle("优先使用 DeepSeek AI 生成调参（无 Key 自动回退本地确定性算法）", isOn: $cl.preferAI).font(.caption).tint(accent.accent)
                }.cardStyle()

                VStack(alignment: .leading, spacing: 6) {
                    HStack { Text("启动门禁检查").font(.headline); Spacer(); Button("刷新") { cl.refreshChecks() }.font(.caption) }
                    ForEach(cl.checks) { c in
                        HStack {
                            Image(systemName: c.passed ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(c.passed ? Theme.readyGreen : (c.blocking ? Theme.dangerRed : .orange))
                            Text(c.title).font(.caption.bold())
                            Text(c.detail).font(.caption2).foregroundStyle(Theme.muted).lineLimit(1)
                        }
                    }
                }.cardStyle()

                if cl.phase != .idle {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Text("闭环状态：\(cl.phase.title)").font(.headline); Spacer(); Text("第 \(cl.currentIteration) 杯").font(.caption) }
                        Text(cl.statusMessage).font(.caption).foregroundStyle(Theme.muted)
                        Text("下发回执：\(cl.lastUploadNote)").font(.caption2).foregroundStyle(Theme.muted)
                        if cl.phase == .extracting {
                            Text(String(format: "实时液重 %.1f g · 采样 %d 点", cl.liveYieldG, cl.liveSamples.count)).font(.subheadline.bold()).foregroundStyle(accent.accent)
                            Button("紧急停止本杯") { Task { await cl.stopBrewEmergency() } }
                                .buttonStyle(.borderedProminent).tint(Theme.stopRed)
                        }
                        if cl.phase == .countdown {
                            Text("倒计时：\(Int(cl.remainingCountdown)) 秒").font(.title3.bold())
                            Button("暂停倒计时") { cl.pauseCountdown() }.buttonStyle(.bordered)
                        }
                        if cl.phase == .paused {
                            Button("复核门禁并恢复") { Task { await cl.resumeFromPause() } }.buttonStyle(.borderedProminent).tint(accent.accent)
                        }
                    }.cardStyle()
                }

                if let adj = cl.lastAdjustment {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("本杯调参方案：\(adj.changeSummary)").font(.headline)
                        Text("原因：\(adj.reason)").font(.caption).foregroundStyle(Theme.muted)
                        Text("研磨建议：\(adj.grindAdvice)").font(.caption).foregroundStyle(Theme.muted)
                        Text("曲线：\(adj.profile.name) · \(adj.profile.brewTempC)°C · \(adj.profile.stages.count) 阶段").font(.caption)
                        Text(adj.usedDeterministicFallback ? "（使用本地确定性调参算法）" : String(format: "（AI 置信度 %.0f%%）", adj.confidence * 100)).font(.caption2).foregroundStyle(Theme.muted)
                        ForEach(adj.warnings, id: \.self) { w in Text("⚠ \(w)").font(.caption2).foregroundStyle(Color.orange) }
                        HStack(spacing: 10) {
                            Button("保存方案到曲线库") { cl.acceptProposalToLibrary() }.buttonStyle(.bordered).tint(accent.accent)
                            Button("上传候选到咖啡机") { Task { await cl.uploadCandidate() } }.buttonStyle(.bordered).tint(accent.accent)
                                .disabled(cl.candidate == nil)
                            Button("下发并开始本杯") { Task { await cl.startBrewFromReady() } }.buttonStyle(.borderedProminent).tint(Theme.readyGreen)
                                .disabled(cl.phase != .readyToBrew && cl.phase != .candidateReady)
                        }
                    }.cardStyle()
                }

                if cl.phase == .awaitingFeedback || (cl.lastCompletedShotID != nil && cl.phase != .extracting && cl.phase != .countdown) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("喝完后告诉我口感（用于生成下一杯调整）").font(.headline)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 78))], spacing: 6) {
                            ForEach(TasteFeedback.quickTags, id: \.self) { tag in
                                Button {
                                    if cl.feedbackTags.contains(tag) { cl.feedbackTags.remove(tag) } else { cl.feedbackTags.insert(tag) }
                                } label: {
                                    Text(tag).font(.caption).padding(6).frame(maxWidth: .infinity)
                                        .background(cl.feedbackTags.contains(tag) ? accent.selectedBg : Theme.softCard)
                                        .foregroundStyle(cl.feedbackTags.contains(tag) ? accent.accent : Theme.ink).clipShape(Capsule())
                                }.buttonStyle(.plain)
                            }
                        }
                        TextField("补充口感备注", text: $cl.feedbackNote).textFieldStyle(.roundedBorder)
                        Button("提交反馈并生成下一杯") { Task { await cl.submitFeedbackAndGenerateNext() } }
                            .buttonStyle(.borderedProminent).tint(accent.accent).disabled(cl.isBusy)
                    }.cardStyle()
                }

                HStack(spacing: 12) {
                    if cl.phase == .idle {
                        Button("启动闭环") { Task { await cl.startClosedLoop() } }
                            .buttonStyle(.borderedProminent).tint(accent.accent).frame(maxWidth: .infinity)
                    } else {
                        Button("结束本轮闭环") { Task { await cl.endClosedLoop() } }
                            .buttonStyle(.bordered).tint(Theme.dangerRed).frame(maxWidth: .infinity)
                    }
                }
            }.padding(14)
        }
        .background(Theme.pageBg(for: .light))
    }
}
