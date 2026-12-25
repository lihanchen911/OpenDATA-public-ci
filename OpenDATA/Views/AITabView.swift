import SwiftUI
import OpenDATACore

struct AITabView: View {
    @EnvironmentObject private var model: AppModel
    @State private var section = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("DATA.AI 模式", selection: $section) {
                    Text("AI 对话助手").tag(0)
                    Text("自动闭环调参").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 6)

                if section == 0 { ChatPanel() } else { ClosedLoopPanel() }
            }
            .background(Theme.pageBackground)
            .navigationTitle("DATA.AI")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct ChatPanel: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var ai: AIAssistant
    @State private var input = ""
    @State private var keyDraft = ""
    @State private var showKeyEditor = false

    private let suggestions = [
        "看看咖啡机现在的状态", "帮我复盘最近 3 杯萃取",
        "给一支浅烘水洗埃塞设计变压曲线", "为深烘拼配设计一条少苦曲线",
        "我想做一杯 18g 粉出 36g 液重的变流方案"
    ]

    var body: some View {
        VStack(spacing: 0) {
            if !ai.hasAPIKey || showKeyEditor { apiKeyCard }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if ai.messages.isEmpty { welcomeCard }

                        ForEach(ai.messages) { msg in
                            messageRow(msg).id(msg.id)
                        }

                        if ai.isSending {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text(ai.statusNote.isEmpty ? "AI 正在思考…" : ai.statusNote).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(.horizontal, 18).padding(.vertical, 8)
                        }
                    }
                    .padding(.vertical, 10)
                }
                .onChange(of: ai.messages.count) { _ in
                    if let last = ai.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(suggestions, id: \.self) { s in
                        Button(s) { Task { await ai.send(s) } }
                            .font(.caption)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Theme.cardBackground)
                            .clipShape(Capsule())
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }
            .padding(.vertical, 6)

            HStack(spacing: 8) {
                Button { showKeyEditor.toggle() } label: { Image(systemName: "key") }
                    .foregroundStyle(ai.hasAPIKey ? Theme.accent(model.settings.accentName) : .orange)
                TextField("问 DATA.AI：曲线、复盘、配方提案…", text: $input, axis: .vertical)
                    .lineLimit(1...3)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(Theme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                Button {
                    let text = input
                    input = ""
                    Task { await ai.send(text) }
                } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.title2).foregroundStyle(Theme.accent(model.settings.accentName))
                }
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || ai.isSending)
            }
            .padding(.horizontal, 12).padding(.bottom, 8)
        }
    }

    private var apiKeyCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("DeepSeek API Key（保存在本机钥匙串）", systemImage: "key.fill").font(.caption.bold())
                Spacer()
                if ai.hasAPIKey { Button("收起") { showKeyEditor = false }.font(.caption) }
            }
            HStack {
                SecureField("sk-...", text: $keyDraft)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("保存") {
                    ai.saveAPIKey(keyDraft)
                    keyDraft = ""
                    showKeyEditor = false
                    model.showToast(ai.hasAPIKey ? "API Key 已保存到钥匙串" : "已清除 API Key")
                }.buttonStyle(.borderedProminent)
            }
            Text("默认接口：https://api.deepseek.com，模型：\(model.settings.deepseekModel)。也可在「设备 → AI 接口设置」更换兼容 OpenAI 的中转地址。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color.orange.opacity(0.1))
    }

    private var welcomeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("像 HOYI.AI 一样懂你的机器，但面向 DATA-S", systemImage: "sparkles")
                .font(.headline)
            Text("通过工具按需读取机器状态、曲线库和历史采样曲线。AI 生成的配方只进入待确认提案，保存和下发都要你在手机上点确认。")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .cardStyle()
        .padding(.horizontal, 12)
    }

    @ViewBuilder
    private func messageRow(_ msg: AIChatEntry) -> some View {
        HStack {
            if msg.role == "user" { Spacer(minLength: 42) }
            VStack(alignment: msg.role == "user" ? .trailing : .leading, spacing: 8) {
                Text(msg.text)
                    .font(.subheadline)
                    .textSelection(.enabled)
                    .padding(.horizontal, 13).padding(.vertical, 10)
                    .background(msg.role == "user" ? Theme.accent(model.settings.accentName).opacity(0.16) : Theme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 18))

                if !msg.toolEvents.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(msg.toolEvents, id: \.self) { ev in
                            Label(ev, systemImage: "wrench.and.screwdriver")
                                .font(.caption2).foregroundStyle(.secondary)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .background(Color.primary.opacity(0.05)).clipShape(Capsule())
                        }
                    }
                }

                if let snapshot = msg.proposalSnapshot {
                    InlineProposalResultCard(profile: snapshot, proposalID: msg.proposalID)
                }
            }
            if msg.role != "user" { Spacer(minLength: 16) }
        }
        .padding(.horizontal, 12)
    }
}

private struct InlineProposalResultCard: View {
    @EnvironmentObject private var model: AppModel
    var profile: BrewProfile
    var proposalID: UUID?

    var body: some View {
        let pending = model.proposals.first { $0.id == proposalID }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(profile.name).font(.headline)
                Spacer()
                Text(pending != nil ? "待你确认" : "已处理").font(.caption2.bold())
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background((pending != nil ? Color.orange : Color.green).opacity(0.15))
                    .foregroundStyle(pending != nil ? Color.orange : Color.green).clipShape(Capsule())
            }
            CurveChartView(profile: profile, samples: [], showTargets: true, height: 90)
            Text("\(profile.brewTempC)°C · \(Int(profile.finishValue))\(profile.finishKind == .weight ? "g" : "mL") · \(profile.stages.count) 段")
                .font(.caption).foregroundStyle(.secondary)

            HStack(spacing: 8) {
                Button {
                    if let pending {
                        model.acceptProposal(pending)
                    } else {
                        var copy = profile
                        copy.id = UUID()
                        model.saveUserProfile(copy, select: false)
                    }
                } label: {
                    Label(pending != nil ? "保存到曲线库" : "再存一份", systemImage: "bookmark.fill").font(.caption.bold()).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    let saved: BrewProfile
                    if let pending { saved = model.acceptProposal(pending) }
                    else {
                        var copy = profile
                        copy.id = UUID()
                        model.saveUserProfile(copy, select: false)
                        saved = copy
                    }
                    model.runAsyncAction("下发曲线") {
                        _ = try await self.model.machine.uploadProfile(saved)
                    }
                } label: {
                    Label("保存并下发到机器", systemImage: "arrow.up.to.line").font(.caption.bold()).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!model.machine.isReady)
            }
        }
        .padding(11)
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ClosedLoopPanel: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @EnvironmentObject private var cl: ClosedLoopController

    private let columns = [GridItem(.adaptive(minimum: 82), spacing: 8)]

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                autonomyCard
                beanCard
                candidateCard
                actionCard
                safetyChecklistCard
            }
            .padding(14)
        }
    }

    private var autonomyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("闭环等级", systemImage: "arrow.triangle.2.circlepath").font(.headline)
                Spacer()
                if cl.phase != .idle {
                    Text(cl.phase.title).font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(AutonomyLevel.allCases, id: \.rawValue) { level in
                Button {
                    cl.autonomy = level
                    model.settings.defaultAutonomyRaw = level.rawValue
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: cl.autonomy == level ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(cl.autonomy == level ? Theme.accent(model.settings.accentName) : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(level.title).font(.subheadline.bold()).foregroundStyle(.primary)
                            Text(level.detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(cl.autonomy == level ? Theme.accent(model.settings.accentName).opacity(0.09) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .disabled(cl.phase == .extracting || cl.phase == .taring)
            }

            DisclosureGroup("连杯参数与安全上限") {
                VStack(alignment: .leading, spacing: 8) {
                    Stepper("计划批次杯数：\(cl.batchSize) 杯", value: $cl.batchSize, in: 1...5)
                    Stepper("L3 备粉倒计时：\(cl.interShotCountdown) 秒", value: $cl.interShotCountdown, in: 45...300, step: 15)
                    VStack(alignment: .leading) {
                        Text("单杯最长萃取保护：\(Int(cl.hardMaxShotSeconds)) 秒").font(.caption)
                        Slider(value: $cl.hardMaxShotSeconds, in: 30...90, step: 5)
                    }
                    Toggle("闭环优先调用 DeepSeek（失败自动回退本地算法）", isOn: $cl.preferAI).font(.caption)
                    Toggle("启动前必须通过曲线回读校验（严格模式）", isOn: Binding(get: { model.settings.strictReadback }, set: { model.settings.strictReadback = $0 })).font(.caption)
                }
                .padding(.top, 6)
            }
            .font(.subheadline)
        }
        .cardStyle()
    }

    private var beanCard: some View {
        let b = Binding<BeanProfileInput>(
            get: { cl.bean },
            set: { cl.bean = $0; model.settings.beanInput = $0 }
        )
        return VStack(alignment: .leading, spacing: 9) {
            Text("咖啡豆与目标").font(.headline)
            TextField("咖啡豆名称", text: b.beanName).textFieldStyle(.roundedBorder)
            HStack {
                Picker("烘焙度", selection: b.roastLevel) {
                    ForEach(RoastLevel.allCases, id: \.self) { r in Text(r.label).tag(r) }
                }.pickerStyle(.menu)
                Spacer()
                Picker("处理法", selection: b.process) {
                    ForEach(ProcessMethod.allCases, id: \.self) { p in Text(p.label).tag(p) }
                }.pickerStyle(.menu)
            }
            if cl.bean.process == .other {
                TextField("填写其他处理法", text: b.customProcess).textFieldStyle(.roundedBorder)
            }
            HStack {
                Stepper("粉量 \(String(format: "%.1f", cl.bean.doseG))g", value: b.doseG, in: 10...24, step: 0.5)
            }
            Stepper("目标液重 \(Int(cl.bean.targetYieldG))g（粉水比 \(String(format: "1:%.2f", cl.bean.ratio))）", value: b.targetYieldG, in: 20...90, step: 1)
            TextField("风味目标（如：均衡甜感 / 明亮果酸）", text: b.styleGoal).textFieldStyle(.roundedBorder)
            TextField("研磨备注（选填，如当前刻度与磨豆机）", text: b.grindNote).textFieldStyle(.roundedBorder)
        }
        .cardStyle()
        .disabled(cl.phase == .extracting || cl.phase == .taring || cl.phase == .uploading)
    }

    private var candidateCard: some View {
        Group {
            if let p = cl.candidate {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("第 \(cl.currentIteration) 杯候选方案").font(.headline)
                        Spacer()
                        Text("目标 \(Int(p.finishValue))g · \(p.brewTempC)°C").font(.caption).foregroundStyle(Theme.accent(model.settings.accentName)).bold()
                    }
                    Text(p.name).font(.title3.bold())
                    CurveChartView(profile: p, samples: model.liveCurveSamples, showTargets: true, height: 130)
                    ForEach(Array(p.stages.enumerated()), id: \.element.id) { i, s in
                        HStack {
                            Text("\(i + 1). \(s.label)").font(.caption.bold())
                            Spacer()
                            Text(s.priority == .pressure ? String(format: "%.1f bar", s.pressure) : String(format: "%.1f ml/s", s.flow))
                                .font(.caption.monospacedDigit())
                            Text("\(s.duration)s" + (s.waitAfter > 0 ? " + 停\(s.waitAfter)s" : "")).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    if let adj = cl.lastAdjustment {
                        Text("调整摘要：" + adj.changeSummary).font(.caption.weight(.semibold))
                        Text(adj.reason).font(.caption).foregroundStyle(.secondary)
                        Text("研磨建议：" + adj.grindAdvice).font(.caption).foregroundStyle(.orange)
                    }
                    Text("下发状态：\(cl.lastUploadNote)").font(.caption2).foregroundStyle(machine.lastUploadVerified ? .green : .secondary)

                    // 紧邻候选曲线提供保存/下发入口
                    HStack(spacing: 8) {
                        Button { cl.acceptProposalToLibrary() } label: {
                            Label("保存到曲线库", systemImage: "bookmark.fill").font(.caption.bold()).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        Button {
                            Task { await cl.uploadCandidate() }
                        } label: {
                            Label("下发到工作槽", systemImage: "arrow.up.to.line").font(.caption.bold()).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(!machine.isReady || cl.isBusy || cl.phase == .extracting)
                    }
                }
                .cardStyle()
            }
        }
    }

    private var actionCard: some View {
        VStack(spacing: 10) {
            HStack {
                Text("闭环状态").font(.headline)
                Spacer()
                Text("秤源：\(cl.scaleSourceDescription)").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(cl.statusMessage).font(.subheadline)

            switch cl.phase {
            case .idle, .completed:
                Button {
                    Task { await cl.startClosedLoop() }
                } label: {
                    Label(cl.autonomy == .l1Suggest ? "生成首杯曲线方案（L1）" : "生成首杯方案并自动下发", systemImage: "play.circle.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent(model.settings.accentName))
                .disabled(cl.isBusy)

            case .candidateReady:
                Button {
                    Task { await cl.uploadCandidate() }
                } label: {
                    Label("下发到机器并准备首杯", systemImage: "arrow.up.to.line").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5)
                }
                .buttonStyle(.borderedProminent)
                .disabled(cl.isBusy || !machine.isReady)

            case .readyToBrew, .paused:
                HStack(spacing: 10) {
                    Button {
                        Task { await cl.startBrewFromReady() }
                    } label: {
                        Label("已备粉，开始萃取", systemImage: "play.fill").font(.subheadline.bold()).frame(maxWidth: .infinity).padding(.vertical, 5)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(cl.isBusy || !SafetyGate.canStart(cl.checks))

                    if cl.phase == .paused {
                        Button("重试下发") { Task { await cl.uploadCandidate() } }.buttonStyle(.bordered)
                    }
                }

            case .countdown:
                VStack(spacing: 6) {
                    Text(String(format: "%.0f", cl.remainingCountdown)).font(.system(size: 46, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("秒后开始自动检查门禁并启动").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("暂停倒计时") { cl.pauseCountdown() }.buttonStyle(.bordered)
                        Button("立即开始") { Task { await cl.startBrewFromReady() } }.buttonStyle(.borderedProminent)
                    }
                }

            case .uploading, .taring:
                ProgressView(cl.phase == .uploading ? "正在写入曲线并回读校验…" : "正在去皮并复核启动门禁…")

            case .extracting:
                VStack(spacing: 8) {
                    HStack {
                        Text("当前净液重").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%.1f g", cl.liveYieldG)).font(.title2.bold()).foregroundStyle(Theme.weightGreen)
                    }
                    Button(role: .destructive) {
                        Task { await cl.stopBrewEmergency() }
                    } label: {
                        Label("紧急停萃并结束闭环", systemImage: "stop.fill").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 5)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.dangerRed)
                }

            case .awaitingFeedback:
                VStack(alignment: .leading, spacing: 10) {
                    Text("这一杯喝起来怎么样？点标签后自动生成下一杯").font(.subheadline.bold())
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(TasteFeedback.quickTags, id: \.self) { tag in
                            Button {
                                if cl.feedbackTags.contains(tag) { cl.feedbackTags.remove(tag) } else { cl.feedbackTags.insert(tag) }
                            } label: {
                                Text(tag).font(.caption.bold())
                                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                                    .background(cl.feedbackTags.contains(tag) ? Theme.accent(model.settings.accentName) : Color.primary.opacity(0.06))
                                    .foregroundStyle(cl.feedbackTags.contains(tag) ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    TextField("补充一句感受（选填，如：前段酸、后段微涩）", text: $cl.feedbackNote).textFieldStyle(.roundedBorder).font(.caption)
                    Button {
                        Task { await cl.submitFeedbackAndGenerateNext() }
                    } label: {
                        Label(cl.autonomy == .l3SupervisedBatch ? "生成下一杯并进入倒计时" : "生成并自动下发下一杯", systemImage: "arrow.triangle.2.circlepath")
                            .font(.subheadline.bold()).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(cl.isBusy || (!cl.feedbackTags.isEmpty == false && cl.feedbackNote.trimmingCharacters(in: .whitespaces).isEmpty))
                    Button("本杯已满意，结束本轮闭环") { Task { await cl.endClosedLoop() } }.font(.caption)
                }
            }

            if cl.phase != .idle && cl.phase != .extracting {
                Button("结束当前闭环") { Task { await cl.endClosedLoop() } }
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("提示：萃取中请保持手机蓝牙与屏幕可用（OpenDATA 已在萃取时保持屏幕常亮）。任何异常请先按咖啡机机身停止键。")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .cardStyle()
    }

    private var safetyChecklistCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("启动安全门禁").font(.headline)
            if cl.checks.isEmpty {
                Text("下发候选曲线后，这里会实时列出启动前门禁检查。").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(cl.checks) { item in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: item.passed ? "checkmark.circle.fill" : (item.blocking ? "xmark.octagon.fill" : "exclamationmark.circle.fill"))
                            .foregroundStyle(item.passed ? Color.green : (item.blocking ? Color.red : Color.orange))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title + (item.blocking ? "" : "（非强制）")).font(.caption.bold())
                            Text(item.detail).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .cardStyle()
    }
}
