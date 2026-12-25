import SwiftUI
import UniformTypeIdentifiers
import OpenDATACore

struct ProfilesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var search = ""
    @State private var filter = 0 // 0 全部 1 压力优先 2 流量优先 3 AI/闭环
    @State private var showImporter = false
    @State private var showNewSheet = false

    private var filteredProfiles: [BrewProfile] {
        model.allProfiles.filter { p in
            let matchesSearch = search.isEmpty || p.name.localizedCaseInsensitiveContains(search) || p.roastTag.localizedCaseInsensitiveContains(search)
            guard matchesSearch else { return false }
            switch filter {
            case 1: return p.stages.allSatisfy { $0.priority == .pressure }
            case 2: return p.stages.contains { $0.priority == .flow }
            case 3: return p.isAI
            default: return true
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    VStack(spacing: 10) {
                        HStack {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            TextField("搜索曲线名称或烘焙标签", text: $search)
                            if !search.isEmpty { Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) } }
                        }
                        .padding(10)
                        .background(Theme.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 12))

                        Picker("筛选", selection: $filter) {
                            Text("全部").tag(0)
                            Text("变压").tag(1)
                            Text("变流").tag(2)
                            Text("AI").tag(3)
                        }
                        .pickerStyle(.segmented)
                    }

                    if !model.proposals.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("AI 待确认提案（\(model.proposals.count)）", systemImage: "sparkles")
                                .font(.headline).foregroundStyle(Theme.accent(model.settings.accentName))
                            Text("AI 只能提交提案，保存与下发必须由你在这里确认。")
                                .font(.caption).foregroundStyle(.secondary)
                            ForEach(model.proposals) { prop in
                                ProposalCard(proposal: prop)
                            }
                        }
                        .cardStyle()
                    }

                    HStack {
                        Button { showNewSheet = true } label: {
                            Label("新建曲线", systemImage: "plus.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent(model.settings.accentName))

                        Button { showImporter = true } label: {
                            Label("导入 JSON", systemImage: "square.and.arrow.down")
                        }
                        .buttonStyle(.bordered)
                    }

                    LazyVStack(spacing: 10) {
                        ForEach(filteredProfiles) { p in
                            NavigationLink(value: p.id) {
                                ProfileListCard(profile: p, isFavorite: model.isFavorite(p.id))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(14)
            }
            .background(Theme.pageBackground)
            .navigationTitle("曲线库")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: UUID.self) { id in
                if let p = model.allProfiles.first(where: { $0.id == id }) {
                    ProfileEditorView(profile: p, isNew: false)
                } else {
                    Text("该曲线已被删除")
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json, .data], allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    let granted = url.startAccessingSecurityScopedResource()
                    defer { if granted { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) { model.importProfileData(data) }
                    else { model.showToast("无法读取所选文件") }
                }
            }
            .sheet(isPresented: $showNewSheet) {
                NavigationStack {
                    ProfileEditorView(profile: newTemplate(), isNew: true)
                }
            }
        }
    }

    private func newTemplate() -> BrewProfile {
        BrewProfile(name: "我的新曲线", notes: "", roastTag: "中烘", brewTempC: 92,
                    finishKind: .weight, finishValue: 36,
                    stages: [
                        BrewStage(label: "预浸", duration: 6, priority: .pressure, pressure: 3.0, waitAfter: 5),
                        BrewStage(label: "主萃", duration: 18, priority: .pressure, pressure: 8.5),
                        BrewStage(label: "尾段", duration: 8, priority: .flow, flow: 2.2)
                    ])
    }
}

private struct ProfileListCard: View {
    var profile: BrewProfile
    var isFavorite: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(profile.name).font(.headline).foregroundStyle(.primary)
                if isFavorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.orange) }
                if profile.isAI { Text("AI").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2).background(Color.purple.opacity(0.14)).foregroundStyle(.purple).clipShape(Capsule()) }
                Spacer()
                Text("\(profile.brewTempC)°C").font(.subheadline.bold()).foregroundStyle(Theme.tempAmber)
            }
            CurveChartView(profile: profile, samples: [], showTargets: true, showWeight: profile.finishKind == .weight, compact: true, height: 72)
            HStack {
                Text(profile.roastTag).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text("\(profile.stages.count) 段 · \(profile.finishKind == .weight ? "\(Int(profile.finishValue))g 液重" : "\(Int(profile.finishValue))mL 泵水")")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

struct ProposalCard: View {
    @EnvironmentObject private var model: AppModel
    var proposal: ProposedProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(proposal.profile.name).font(.headline)
                Spacer()
                Button { model.dismissProposal(proposal) } label: { Image(systemName: "xmark").font(.caption) }.foregroundStyle(.secondary)
            }
            CurveChartView(profile: proposal.profile, samples: [], showTargets: true, height: 95)
            Text("\(proposal.profile.brewTempC)°C · 目标 \(Int(proposal.profile.finishValue))\(proposal.profile.finishKind == .weight ? "g" : "mL") · \(proposal.profile.stages.count) 段")
                .font(.caption.weight(.medium))
            if !proposal.reason.isEmpty { Text(proposal.reason).font(.caption).foregroundStyle(.secondary) }
            if !proposal.grindAdvice.isEmpty { Text("研磨建议：" + proposal.grindAdvice).font(.caption).foregroundStyle(.orange) }

            // 紧邻结果给出明确的下一步动作
            HStack(spacing: 8) {
                Button {
                    model.acceptProposal(proposal)
                } label: {
                    Label("保存到曲线库", systemImage: "bookmark.fill").font(.caption.bold()).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    let saved = model.acceptProposal(proposal)
                    model.runAsyncAction("下发曲线") {
                        _ = try await self.model.machine.uploadProfile(saved)
                    }
                } label: {
                    Label("确认保存并下发", systemImage: "arrow.up.to.line").font(.caption.bold()).frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!model.machine.isReady)
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.03))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

private struct EditorExportItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct ProfileEditorView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @Environment(\.dismiss) private var dismiss

    @State private var draft: BrewProfile
    @State private var isUserOwned: Bool
    @State private var showStartConfirm = false
    @State private var showBindConfirm = false
    @State private var exportItem: EditorExportItem?

    init(profile: BrewProfile, isNew: Bool) {
        var d = profile
        if isNew { d.id = UUID() }
        self._draft = State(initialValue: d)
        self._isUserOwned = State(initialValue: !isNew && !BrewProfile.presets.contains(where: { $0.id == profile.id }))
    }

    private var errors: [String] { ProfileCompiler.validationErrors(draft) }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("曲线设定").font(.headline)
                        Spacer()
                        Button { model.toggleFavorite(draft.id) } label: {
                            Image(systemName: model.isFavorite(draft.id) ? "star.fill" : "star")
                                .foregroundStyle(.orange)
                        }
                        .buttonStyle(.plain)
                    }
                    TextField("曲线名称", text: $draft.name)
                        .font(.title3.bold()).textFieldStyle(.roundedBorder)
                    HStack {
                        Text("标签").font(.caption).foregroundStyle(.secondary)
                        TextField("如：浅烘水洗", text: $draft.roastTag).textFieldStyle(.roundedBorder).font(.subheadline)
                    }
                    Stepper("目标水温：\(draft.brewTempC)°C", value: $draft.brewTempC, in: 85...98)
                    Picker("目标方式", selection: $draft.finishKind) {
                        Text("按液重 g").tag(FinishKind.weight)
                        Text("按泵水量 mL").tag(FinishKind.volume)
                    }
                    .pickerStyle(.segmented)
                    if draft.finishKind == .weight {
                        Stepper("目标液重：\(Int(draft.finishValue)) g", value: $draft.finishValue, in: 10...120, step: 1)
                    } else {
                        Stepper("目标水量：\(Int(draft.finishValue)) mL", value: $draft.finishValue, in: 30...250, step: 5)
                    }
                    Toggle("自动联动下一条（auto_link）", isOn: $draft.autoLink).font(.subheadline)

                    CurveChartView(profile: draft, samples: [], showTargets: true, showWeight: draft.finishKind == .weight, height: 145)
                    if !errors.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(errors, id: \.self) { Text("• " + $0).font(.caption).foregroundStyle(.red) }
                        }
                    }
                    TextField("配方思路备注", text: $draft.notes, axis: .vertical).font(.caption).textFieldStyle(.roundedBorder)
                }
                .cardStyle()

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("原生阶段（\(draft.stages.count)/12）").font(.headline)
                        Spacer()
                        Text("压力 / 流量互斥").font(.caption2).foregroundStyle(.secondary)
                    }

                    ForEach(draft.stages.indices, id: \.self) { i in
                        stageEditor(i)
                    }

                    Button {
                        guard draft.stages.count < 12 else { return }
                        draft.stages.append(BrewStage(label: "新阶段", duration: 10, priority: .pressure, pressure: 7.0, flow: 0, waitAfter: 0))
                        draft.stages[draft.stages.count - 1].waitAfter = 0
                    } label: {
                        Label("添加阶段", systemImage: "plus").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(draft.stages.count >= 12)
                }
                .cardStyle()

                VStack(spacing: 10) {
                    Button {
                        persistDraft(select: true)
                        dismissIfSheet()
                    } label: {
                        Label(isUserOwned ? "保存修改" : "另存为我的曲线", systemImage: "square.and.arrow.down.fill")
                            .frame(maxWidth: .infinity).padding(.vertical, 5)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent(model.settings.accentName))
                    .disabled(!errors.isEmpty || draft.name.trimmingCharacters(in: .whitespaces).isEmpty)

                    HStack(spacing: 8) {
                        Button {
                            model.runAsyncAction("下发曲线") {
                                _ = try await self.model.machine.uploadProfile(draft)
                            }
                        } label: { Text("仅下发工作槽").font(.subheadline).frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                        .disabled(!errors.isEmpty || !machine.isReady)

                        Button {
                            showStartConfirm = true
                        } label: { Text("下发并萃取").font(.subheadline.bold()).frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!errors.isEmpty || !machine.isReady)
                    }

                    Button {
                        showBindConfirm = true
                    } label: {
                        Label("绑定到机身一键萃取槽", systemImage: "button.programmable").font(.caption).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!errors.isEmpty || !machine.isReady || machine.isMockMode)

                    HStack {
                        Button("点我生成分享文件") { exportItem = EditorExportItem(url: model.profileFileURL(draft)!) }
                            .font(.caption)
                            .disabled(draft.stages.isEmpty)
                    }
                    Text(machine.lastUploadSummary).font(.caption2).foregroundStyle(.secondary)
                }
                .cardStyle()
            }
            .padding(14)
        }
        .background(Theme.pageBackground)
        .navigationTitle(isUserOwned ? "编辑曲线" : "曲线详情")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("确认下发并开始萃取？", isPresented: $showStartConfirm) {
            Button("开始萃取", role: .destructive) {
                persistDraft(select: false)
                let p = draft
                model.runAsyncAction("启动萃取") { try await self.machine.startProfileBrew(p) }
            }
            Button("取消", role: .cancel) {}
        } message: { Text("将自动应用目标水温（若与当前不同）、写入曲线并启动萃取。请确认手柄与杯子就位。") }
        .confirmationDialog("绑定到机身一键槽？", isPresented: $showBindConfirm) {
            Button("确认写入机身绑定槽", role: .destructive) {
                let p = draft
                model.runAsyncAction("绑定快捷键") { try await self.machine.bindProfileToShortcut(p) }
            }
            Button("取消", role: .cancel) {}
        } message: { Text("会写入 DATA-S 绑定区（基址 2560）、模式寄存器 88 与绑定寄存器 30=1，影响机身实体一键萃取行为。请确认后再执行。") }
        .sheet(item: $exportItem) { item in ActivityShareView(items: [item.url]) }
    }

    private func stageEditor(_ i: Int) -> some View {
        let isLast = i == draft.stages.count - 1
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("阶段名", text: $draft.stages[i].label).font(.subheadline.bold()).textFieldStyle(.roundedBorder)
                Button(role: .destructive) {
                    if draft.stages.count > 1 { draft.stages.remove(at: i) }
                } label: { Image(systemName: "trash").font(.caption) }
                    .buttonStyle(.borderless)
                    .disabled(draft.stages.count <= 1)
            }
            Picker("控制优先", selection: $draft.stages[i].priority) {
                Text("压力优先").tag(StagePriority.pressure)
                Text("流量优先").tag(StagePriority.flow)
            }
            .pickerStyle(.segmented)

            Stepper("运行 \(draft.stages[i].duration) 秒", value: $draft.stages[i].duration, in: 1...120, step: 1)
            if draft.stages[i].priority == .pressure {
                VStack(alignment: .leading) {
                    Text("压力 \(String(format: "%.1f", draft.stages[i].pressure)) bar").font(.caption)
                    Slider(value: $draft.stages[i].pressure, in: 0...12, step: 0.1).tint(Theme.pressureBlue)
                }
            } else {
                VStack(alignment: .leading) {
                    Text("流量 \(String(format: "%.1f", draft.stages[i].flow)) ml/s").font(.caption)
                    Slider(value: $draft.stages[i].flow, in: 0...8, step: 0.1).tint(Theme.flowTeal)
                }
            }
            if isLast {
                Text("最后一段浸泡等待固定写为 0").font(.caption2).foregroundStyle(.secondary)
            } else {
                Stepper("后接浸泡等待 \(draft.stages[i].waitAfter) 秒", value: $draft.stages[i].waitAfter, in: 0...60, step: 1).font(.caption)
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.035))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func persistDraft(select: Bool) {
        if draft.stages.last?.waitAfter != 0 { draft.stages[draft.stages.count - 1].waitAfter = 0 }
        var p = draft
        if !isUserOwned { p.id = UUID() }
        model.saveUserProfile(p, select: select)
        draft = p
        isUserOwned = true
    }

    private func dismissIfSheet() {
        if isUserOwned { dismiss() }
    }
}
