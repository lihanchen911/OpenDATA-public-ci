// Curve library layout & native-editor confirmation rules adapted from OpenHOYI
// CurveLibraryFragment.kt, curve-library-v2.png, curve-editor-v2.png (GPL-2.0).
import SwiftUI
import OpenDATACore

struct CurvesView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    @State private var searchText = ""
    @State private var filter = 0 // 0 all, 1 presets, 2 mine, 3 favorites
    @State private var sortMostUsed = true

    private var accent: OHThemeKey { OHThemeKey.fromStored(model.settings.accentName) }

    private var filteredProfiles: [BrewProfile] {
        var list = model.allProfiles
        switch filter {
        case 1: list = list.filter { p in BrewProfile.presets.contains(where: { $0.id == p.id }) }
        case 2: list = model.userProfiles
        case 3: list = list.filter { model.isFavorite($0.id) }
        default: break
        }
        if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            let q = searchText.lowercased()
            list = list.filter { $0.name.lowercased().contains(q) || $0.roastTag.lowercased().contains(q) || $0.notes.lowercased().contains(q) }
        }
        if sortMostUsed {
            list.sort { model.profileUsageCount($0.id) > model.profileUsageCount($1.id) }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("萃取曲线").font(.title.bold()).foregroundStyle(Theme.textInk(for: scheme))
                            Text("共 \(model.allProfiles.count) 条 · 我的 \(model.userProfiles.count) 条").font(.caption).foregroundStyle(Theme.mutedInk(for: scheme))
                        }
                        Spacer()
                        Button { model.presentAIChat(prompt: OHAIPolicy.templates[4].prompt) } label: {
                            Label("AI 定制", systemImage: "sparkles").font(.subheadline.bold())
                                .padding(.horizontal, 12).padding(.vertical, 8).background(accent.selectedBg).foregroundStyle(accent.accent).clipShape(Capsule())
                        }.buttonStyle(.plain)
                        Button { openNewEditor() } label: {
                            Image(systemName: "plus").font(.headline).foregroundStyle(.white)
                                .frame(width: 38, height: 38).background(accent.accent).clipShape(Circle())
                        }.buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted)
                        TextField("搜索曲线名称、烘焙度、风味…", text: $searchText).font(.subheadline)
                        if !searchText.isEmpty {
                            Button(action: { searchText = "" }, label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted)
                            }).buttonStyle(.plain)
                        }
                    }
                    .padding(10).background(Theme.surface(for: scheme)).clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.borderColor(for: scheme), lineWidth: 1))

                    HStack {
                        Menu {
                            Button("最常使用") { sortMostUsed = true }
                            Button("默认顺序") { sortMostUsed = false }
                        } label: {
                            HStack(spacing: 4) { Text(sortMostUsed ? "最常使用" : "默认顺序").font(.caption.bold()); Image(systemName: "chevron.down").font(.caption2) }
                                .foregroundStyle(Theme.textInk(for: scheme))
                        }
                        Text(" | ").foregroundStyle(Theme.border)
                        Menu {
                            Button("全部") { filter = 0 }
                            Button("官方/内置预置") { filter = 1 }
                            Button("我的曲线") { filter = 2 }
                            Button("已收藏") { filter = 3 }
                        } label: {
                            HStack(spacing: 4) {
                                Text(["筛选", "预置", "我的", "收藏"][filter]).font(.caption.bold())
                                Image(systemName: "slider.horizontal.3").font(.caption2)
                            }.foregroundStyle(Theme.textInk(for: scheme))
                        }
                        Spacer()
                        Button { model.inboxSheetPresented = true } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "tray.full").font(.caption)
                                Text("待确认 \(model.inboxProposals.count)").font(.caption.bold())
                            }
                            .foregroundStyle(model.inboxProposals.isEmpty ? Theme.muted : accent.accent)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(model.inboxProposals.isEmpty ? Theme.surface(for: scheme) : accent.selectedBg).clipShape(Capsule())
                        }.buttonStyle(.plain)
                    }

                    Text("全部  共 \(filteredProfiles.count) 条").font(.caption).foregroundStyle(Theme.mutedInk(for: scheme)).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
                .background(Theme.pageBg(for: scheme))

                if filteredProfiles.isEmpty {
                    VStack(spacing: 10) {
                        Spacer()
                        Image(systemName: "waveform.path").font(.largeTitle).foregroundStyle(Theme.muted)
                        Text(searchText.isEmpty ? "此分类暂无曲线" : "未找到匹配的曲线").font(.subheadline).foregroundStyle(Theme.muted)
                        Button("让 AI 定制一条") { model.presentAIChat(prompt: OHAIPolicy.templates[4].prompt) }.font(.subheadline.bold())
                        Spacer()
                    }.frame(maxWidth: .infinity).background(Theme.pageBg(for: scheme))
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(filteredProfiles) { p in
                                NavigationLink(value: p.id) {
                                    CurveListRow(profile: p, slotText: slotBadgeText(p), usage: model.profileUsageCount(p.id), accent: accent, isUser: model.userProfiles.contains(where: { $0.id == p.id }))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14).padding(.bottom, 24)
                    }
                    .background(Theme.pageBg(for: scheme))
                }
            }
            .navigationBarHidden(true)
            .navigationDestination(for: UUID.self) { id in CurveDetailView(profileID: id) }
        }
    }

    private func slotBadgeText(_ p: BrewProfile) -> String? {
        for slot in 1...4 {
            if model.profileForSlot(slot)?.id == p.id { return model.slotLabel(slot) }
        }
        return nil
    }

    private func openNewEditor() {
        var draft = model.selectedProfile
        draft.id = UUID()
        draft.name = "\(draft.name) 副本"
        draft.isAI = false
        model.editorLaunch = EditorLaunch(profile: draft, sourceProposalID: nil)
    }
}

private struct CurveListRow: View {
    var profile: BrewProfile
    var slotText: String?
    var usage: Int
    var accent: OHThemeKey
    var isUser: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack {
                StageSparkline(profile: profile, color: accent.accent, height: 44)
            }
            .frame(width: 68, height: 62)
            .background(accent.selectedBg.opacity(0.7)).clipShape(RoundedRectangle(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(profile.name).font(.subheadline.bold()).foregroundStyle(Theme.ink).lineLimit(1)
                    if let s = slotText {
                        Text("槽 \(s)").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 2).background(accent.accent).clipShape(Capsule())
                    }
                }
                Text("\(profile.roastTag.isEmpty ? "意式通用" : profile.roastTag) · \(profile.stages.count) 阶段 · 使用 \(usage) 次")
                    .font(.caption).foregroundStyle(Theme.muted).lineLimit(1)
                HStack(spacing: 8) {
                    Text("\(profile.brewTempC)°C").font(.caption2.bold()).foregroundStyle(accent.accent)
                    Text(profile.finishKind == .weight ? "液重 \(Int(profile.finishValue))g" : "水量 \(Int(profile.finishValue))mL")
                        .font(.caption2).foregroundStyle(Theme.muted)
                    if profile.isAI { Text("AI").font(.system(size: 9, weight: .bold)).foregroundStyle(accent.accent).padding(.horizontal, 4).background(accent.selectedBg).clipShape(Capsule()) }
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Theme.muted)
        }
        .padding(12).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border, lineWidth: 1))
    }
}

struct CurveDetailView: View {
    var profileID: UUID

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @State private var showFullParams = false
    @State private var showDeleteConfirm = false
    @State private var showBindConfirm = false

    private var profile: BrewProfile? { model.allProfiles.first(where: { $0.id == profileID }) }
    private var accent: OHThemeKey { OHThemeKey.fromStored(model.settings.accentName) }

    var body: some View {
        Group {
            if let p = profile { content(p) }
            else { Text("该曲线已被删除").foregroundStyle(Theme.muted) }
        }
        .background(Theme.pageBg(for: .light))
        .navigationBarTitleDisplayMode(.inline)
        .alert("删除这条曲线？", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) { model.deleteUserProfile(id: profileID) }
        }
        .alert("绑定到机身一键实体槽位？", isPresented: $showBindConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认写入机器") {
                let cur = profile ?? model.selectedProfile
                model.runAsyncAction("绑定机身一键槽位") { _ = try await machine.bindProfileToShortcut(cur); return () }
            }
        } message: { Text("将向 DATA-S 写入曲线参数并占用机身物理一键槽位（与 App 内 A–D 槽位不同）。") }
    }

    private func content(_ p: BrewProfile) -> some View {
        let isPreset = BrewProfile.presets.contains(where: { $0.id == p.id })
        let isUserSaved = model.userProfiles.contains(where: { $0.id == p.id })
        return ScrollView {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(p.name).font(.title2.bold()).foregroundStyle(Theme.ink)
                            Text(p.roastTag + (isPreset ? " · 内置预置" : (p.isAI ? " · AI 生成" : " · 自定义"))).font(.caption).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Button { model.toggleFavorite(p.id) } label: {
                            Image(systemName: model.isFavorite(p.id) ? "star.fill" : "star").foregroundStyle(accent.accent)
                        }.buttonStyle(.plain)
                    }
                    HStack(spacing: 10) {
                        Button { model.editorLaunch = EditorLaunch(profile: p, sourceProposalID: nil) } label: {
                            Text("编辑").font(.caption.bold()).frame(maxWidth: .infinity).padding(.vertical, 8).background(Theme.softCard).clipShape(Capsule())
                        }.buttonStyle(.plain)
                        ShareLink(item: shareText(p)) {
                            Text("分享").font(.caption.bold()).frame(maxWidth: .infinity).padding(.vertical, 8).background(Theme.softCard).clipShape(Capsule())
                        }.buttonStyle(.plain)
                        Menu {
                            Button("复制为新曲线") {
                                var c = p; c.id = UUID(); c.name = p.name + " 副本"; c.isAI = false
                                model.saveUserProfile(c, select: true)
                            }
                            if isUserSaved {
                                Button("删除曲线", role: .destructive) { showDeleteConfirm = true }
                            }
                        } label: {
                            HStack { Image(systemName: "ellipsis"); Text("更多") }.font(.caption.bold()).frame(maxWidth: .infinity).padding(.vertical, 8).background(Theme.softCard).clipShape(Capsule())
                        }.buttonStyle(.plain).foregroundStyle(Theme.ink)
                    }
                }
                .cardStyle()

                VStack(alignment: .leading, spacing: 6) {
                    Text("三栏指标").font(.caption).foregroundStyle(Theme.muted)
                    HStack(spacing: 0) {
                        bigMetric("设定温度", "\(p.brewTempC)", "°C")
                        Divider().frame(height: 44)
                        bigMetric(p.finishKind == .weight ? "目标液重" : "目标水量", "\(Int(p.finishValue))", p.finishKind == .weight ? "g" : "mL")
                        Divider().frame(height: 44)
                        bigMetric("阶段数", "\(p.stages.count)", "阶段")
                    }
                }
                .cardStyle()

                VStack(alignment: .leading, spacing: 8) {
                    Text("阶段压力目标").font(.headline).foregroundStyle(Theme.ink)
                    StageTargetChart(profile: p, height: 220)
                    Text("阶段目标示意，不代表实际时间走势。").font(.caption2).foregroundStyle(Theme.muted)

                    Button { withAnimation { showFullParams.toggle() } } label: {
                        HStack { Text("查看完整参数").font(.subheadline.bold()); Spacer(); Image(systemName: showFullParams ? "chevron.up" : "chevron.right").font(.caption) }
                            .foregroundStyle(accent.accent).padding(.top, 4)
                    }.buttonStyle(.plain)

                    if showFullParams {
                        Divider()
                        ForEach(Array(p.stages.enumerated()), id: \.offset) { idx, st in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("阶段 \(idx + 1) · \(st.label)").font(.subheadline.bold())
                                    Spacer()
                                    Text(st.priority == .pressure ? "压力优先" : "流量优先")
                                        .font(.caption2.bold()).padding(.horizontal, 7).padding(.vertical, 3)
                                        .background(st.priority == .pressure ? Color(hex: 0xE6F0FE) : Theme.selectedSoft).clipShape(Capsule())
                                }
                                Text(st.priority == .pressure
                                     ? String(format: "压力 %.1f bar · 泵运行 %d 秒 · 后等待 %d 秒", st.pressure, st.duration, st.waitAfter)
                                     : String(format: "流量 %.1f ml/s · 泵运行 %d 秒 · 后等待 %d 秒", st.flow, st.duration, st.waitAfter))
                                    .font(.caption).foregroundStyle(Theme.muted)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    if !p.notes.isEmpty {
                        Text(p.notes).font(.caption).foregroundStyle(Theme.muted).padding(.top, 4)
                    }
                }
                .cardStyle()

                VStack(alignment: .leading, spacing: 10) {
                    Text("槽位与下发").font(.headline)
                    HStack {
                        Text("绑定到首页 A–D 槽位").font(.subheadline)
                        Spacer()
                        Menu("选择槽位") {
                            ForEach(1...4, id: \.self) { slot in
                                Button("槽位 \(model.slotLabel(slot))") { model.bindSlot(slot, profile: p); model.showToast("已绑定到槽位 \(model.slotLabel(slot))") }
                            }
                        }.font(.caption.bold()).foregroundStyle(accent.accent)
                    }
                    Button { showBindConfirm = true } label: {
                        Text("写入机身实体一键槽位…").font(.caption).foregroundStyle(Theme.muted)
                    }.buttonStyle(.plain).disabled(!machine.isConnected)
                    if isPreset {
                        Text("内置预置曲线不可直接覆盖；点击「编辑」保存时会自动另存为我的曲线。").font(.caption2).foregroundStyle(Theme.muted)
                    }
                }
                .cardStyle()

                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.readyGreen)
                    Text("可用于萃取").font(.subheadline.weight(.medium)).foregroundStyle(Theme.readyGreen)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    model.selectedProfileID = p.id
                    model.brewPrepProfile = p
                } label: {
                    HStack(spacing: 6) {
                        Text("用于本杯").font(.headline.bold())
                        Image(systemName: "arrow.right")
                    }
                    .foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(Theme.readyGreen).clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
            .padding(14)
        }
    }

    private func bigMetric(_ label: String, _ value: String, _ unit: String) -> some View {
        VStack(spacing: 4) {
            Text(label).font(.caption).foregroundStyle(Theme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.title.bold()).foregroundStyle(Theme.ink)
                Text(unit).font(.caption.bold()).foregroundStyle(Theme.muted)
            }
        }.frame(maxWidth: .infinity)
    }

    private func shareText(_ p: BrewProfile) -> String {
        let stages = p.stages.map { "  - \($0.label): \($0.priority == .pressure ? "压力 \($0.pressure) bar" : "流量 \($0.flow) ml/s") / \($0.duration)s / 等待 \($0.waitAfter)s" }.joined(separator: "\n")
        return "【OpenDATA 萃取曲线】\(p.name)\n水温 \(p.brewTempC)°C · 目标 \(Int(p.finishValue))\(p.finishKind == .weight ? "g" : "mL") · \(p.stages.count) 阶段\n\(stages)"
    }
}

struct ProfileEditorView: View {
    var launch: EditorLaunch

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @Environment(\.dismiss) private var dismiss

    @State private var draft: BrewProfile
    @State private var saved = false
    @State private var saveErrors: [String] = []
    @State private var uploadStatus = ""

    init(launch: EditorLaunch) {
        self.launch = launch
        _draft = State(initialValue: launch.profile)
    }

    private var accent: OHThemeKey { OHThemeKey.fromStored(model.settings.accentName) }
    private var isPresetSource: Bool { BrewProfile.presets.contains(where: { $0.id == draft.id }) }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if launch.sourceProposalID != nil && !saved {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "hand.raised.fill").foregroundStyle(accent.accent)
                        Text("这是来自提案的草稿。在这里核对并点击「保存到曲线库」才会入库；在此之前没有改动任何已保存曲线或咖啡机。")
                            .font(.caption).foregroundStyle(Theme.ink)
                    }
                    .padding(12).background(accent.selectedBg).clipShape(RoundedRectangle(cornerRadius: 12))
                }
                if isPresetSource && !saved {
                    Text("正在编辑内置预置曲线：点击保存将自动另存为「我的曲线」，不会修改原预置。")
                        .font(.caption).foregroundStyle(Color.orange).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Theme.warningBg).clipShape(RoundedRectangle(cornerRadius: 10))
                }

                VStack(spacing: 10) {
                    HStack { Text("名称").frame(width: 64, alignment: .leading).foregroundStyle(Theme.muted); TextField("曲线名称", text: $draft.name).textFieldStyle(.roundedBorder) }
                    HStack { Text("标签").frame(width: 64, alignment: .leading).foregroundStyle(Theme.muted); TextField("如：浅烘水洗 / 中深烘", text: $draft.roastTag).textFieldStyle(.roundedBorder) }
                    Stepper("设定水温：\(draft.brewTempC) °C", value: $draft.brewTempC, in: 85...100)
                    Picker("结束方式", selection: $draft.finishKind) {
                        Text("按液重 (g)").tag(FinishKind.weight)
                        Text("按泵水量 (mL)").tag(FinishKind.volume)
                    }.pickerStyle(.segmented)
                    VStack(alignment: .leading) {
                        Text("目标值：\(Int(draft.finishValue)) \(draft.finishKind == .weight ? "g" : "mL")").font(.subheadline.bold())
                        Slider(value: $draft.finishValue, in: draft.finishKind == .weight ? 10...120 : 20...220, step: 1)
                    }
                    HStack(alignment: .top) {
                        Text("备注").frame(width: 64, alignment: .leading).foregroundStyle(Theme.muted)
                        TextField("风味思路或调参说明", text: $draft.notes, axis: .vertical).textFieldStyle(.roundedBorder)
                    }
                }
                .font(.subheadline)
                .cardStyle()

                VStack(alignment: .leading, spacing: 8) {
                    Text("阶段目标总览").font(.headline)
                    StageTargetChart(profile: draft, height: 170)
                    Text("阶段目标示意，不代表实际时间走势。压力优先与流量优先互斥。").font(.caption2).foregroundStyle(Theme.muted)
                }
                .cardStyle()

                ForEach(draft.stages.indices, id: \.self) { idx in
                    StageEditorCard(stage: $draft.stages[idx], index: idx, total: draft.stages.count,
                                    maxPressure: model.settings.maxAutoPressure, accent: accent,
                                    onMove: { dir in moveStage(at: idx, by: dir) },
                                    onDelete: { removeStage(at: idx) })
                }

                Button { addStage() } label: {
                    Label("添加阶段（\(draft.stages.count)/12）", systemImage: "plus.circle.fill").font(.subheadline.bold()).frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(.bordered).tint(accent.accent).disabled(draft.stages.count >= 12)

                if !saveErrors.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("参数未通过安全校验：").font(.subheadline.bold()).foregroundStyle(Theme.dangerRed)
                        ForEach(saveErrors, id: \.self) { e in Text("· \(e)").font(.caption).foregroundStyle(Theme.dangerRed) }
                    }.cardStyle()
                }

                if saved {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack { Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.readyGreen); Text("已保存到我的曲线库").font(.headline.bold()) }
                        Text("下一步你可以直接下发到咖啡机，或进入本杯萃取流程：").font(.caption).foregroundStyle(Theme.muted)
                        HStack(spacing: 10) {
                            Button("下发到工作槽") {
                                model.runAsyncAction("下发曲线") { _ = try await machine.uploadProfile(draft); return () }
                            }.buttonStyle(.bordered).tint(accent.accent).disabled(!machine.isConnected)
                            Button("下发并用于本杯 →") {
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                                    model.selectedProfileID = draft.id
                                    model.brewPrepProfile = draft
                                }
                            }.buttonStyle(.borderedProminent).tint(Theme.readyGreen)
                        }
                        if !uploadStatus.isEmpty { Text(uploadStatus).font(.caption).foregroundStyle(Theme.muted) }
                    }
                    .cardStyle()
                }

                Button(action: saveTapped) {
                    Text("保存到曲线库").font(.headline.bold()).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 14).background(accent.accent).clipShape(RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(.plain)
            }
            .padding(14)
        }
        .background(Theme.pageBg(for: .light))
        .navigationTitle("曲线编辑器")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("放弃") { dismiss() } }
        }
    }

    private func addStage() {
        guard draft.stages.count < 12 else { return }
        // Insert new stage BEFORE last stage (last stage must have waitAfter=0), or keep last clean
        draft.stages.append(BrewStage(label: "阶段 \(draft.stages.count + 1)", duration: 6, priority: .pressure, pressure: 8.0, flow: 0, waitAfter: 0))
        for i in draft.stages.indices { draft.stages[i].waitAfter = i == draft.stages.count - 1 ? 0 : draft.stages[i].waitAfter }
        saved = false
    }

    private func removeStage(at index: Int) {
        guard draft.stages.count > 1, draft.stages.indices.contains(index) else { return }
        draft.stages.remove(at: index)
        draft.stages[draft.stages.count - 1].waitAfter = 0
        saved = false
    }

    private func moveStage(at index: Int, by delta: Int) {
        let target = index + delta
        guard draft.stages.indices.contains(index), draft.stages.indices.contains(target) else { return }
        draft.stages.swapAt(index, target)
        draft.stages[draft.stages.count - 1].waitAfter = 0
        saved = false
    }

    private func saveTapped() {
        draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名曲线" : draft.name
        if draft.stages.last != nil { draft.stages[draft.stages.count - 1].waitAfter = 0 }
        let errs = ProfileCompiler.validationErrors(draft, maxPressure: max(10.0, model.settings.maxAutoPressure), maxFlow: 8.0)
        if !errs.isEmpty { saveErrors = errs; return }
        saveErrors = []
        if isPresetSource { draft.id = UUID(); draft.isAI = false }
        model.saveUserProfile(draft, select: true)
        if let pid = launch.sourceProposalID { model.completeProposalSource(pid) }
        saved = true
        uploadStatus = "已保存到本地库，尚未下发到机器。"
    }
}

private struct StageEditorCard: View {
    @Binding var stage: BrewStage
    var index: Int
    var total: Int
    var maxPressure: Double
    var accent: OHThemeKey
    var onMove: (Int) -> Void
    var onDelete: () -> Void

    private var isLast: Bool { index == total - 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("阶段 \(index + 1)").font(.subheadline.bold()).foregroundStyle(accent.accent)
                TextField("阶段名称", text: $stage.label).font(.subheadline).textFieldStyle(.roundedBorder).frame(maxWidth: 130)
                Spacer()
                Button { onMove(-1) } label: { Image(systemName: "chevron.up") }.disabled(index == 0)
                Button { onMove(1) } label: { Image(systemName: "chevron.down") }.disabled(isLast)
                Button(role: .destructive, action: onDelete) { Image(systemName: "trash") }.disabled(total <= 1)
            }
            .foregroundStyle(Theme.muted)

            Picker("优先级", selection: Binding(
                get: { stage.priority },
                set: { newPri in
                    stage.priority = newPri
                    if newPri == .pressure { stage.flow = 0 } else { stage.pressure = 0 }
                    if stage.duration <= 0 { stage.duration = 5 }
                }
            )) {
                Text("压力优先 (bar)").tag(StagePriority.pressure)
                Text("流量优先 (ml/s)").tag(StagePriority.flow)
            }.pickerStyle(.segmented)

            if stage.priority == .pressure {
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Text("目标压力"); Spacer(); Text(String(format: "%.1f bar", stage.pressure)).font(.subheadline.bold()).foregroundStyle(accent.accent) }
                        .font(.caption)
                    Slider(value: $stage.pressure, in: 0...min(maxPressure, 10.5), step: 0.1)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Text("目标流量"); Spacer(); Text(String(format: "%.1f ml/s", stage.flow)).font(.subheadline.bold()).foregroundStyle(accent.accent) }
                        .font(.caption)
                    Slider(value: $stage.flow, in: 0...8.0, step: 0.1)
                }
            }

            HStack(spacing: 12) {
                Stepper("运行 \(stage.duration)s", value: $stage.duration, in: 1...120).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
            }
            if isLast {
                Text("末段浸泡等待固定为 0 秒（安全规则）").font(.caption2).foregroundStyle(Theme.muted)
            } else {
                Stepper("段后浸泡/等待 \(stage.waitAfter) 秒", value: $stage.waitAfter, in: 0...60).font(.caption)
            }
        }
        .cardStyle()
    }
}

struct ProposalInboxView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if model.inboxProposals.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "tray").font(.system(size: 44)).foregroundStyle(Theme.muted)
                    Text("暂无待确认的提案").font(.headline).foregroundStyle(Theme.ink)
                    Text("HOYI.AI 或 Open MCP 生成的曲线、豆子入库、复盘草稿都会先进入这里，只有你确认并原生保存后才会生效。")
                        .font(.caption).foregroundStyle(Theme.muted).multilineTextAlignment(.center).padding(.horizontal, 32)
                    Spacer()
                }
            } else {
                List {
                    ForEach(model.inboxProposals) { prop in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(prop.title).font(.subheadline.bold())
                                Spacer()
                                Text(prop.source).font(.caption2).foregroundStyle(Theme.muted)
                            }
                            Text(prop.summary).font(.caption).foregroundStyle(Theme.muted)
                            HStack(spacing: 12) {
                                Button("去确认") { dismiss(); open(prop) }
                                    .buttonStyle(.borderedProminent).tint(Theme.accent(model.settings.accentName)).font(.caption)
                                Button("忽略", role: .destructive) { model.dismissProposalFromInbox(prop) }
                                    .font(.caption)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .navigationTitle("待确认提案收件箱")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } } }
    }

    private func open(_ prop: InboxProposal) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            self.model.openProposalInNativeEditor(prop)
        }
    }
}
