// Studio (xBloom-style) Curve Library & Detail ported from OpenHOYI CurveFragment.kt
// and CurveRecipePlanView.kt (STUDIO branch, GPL-2.0-only), adapted to DATA-S BrewProfile.
// Native editor & proposal inbox retained from previous version (only user manual save writes library).
import SwiftUI
import UniformTypeIdentifiers
import OpenDATACore

private enum StudioCurveFilter: String, CaseIterable {
    case all = "全部"
    case dark = "深烘"
    case medium = "中烘"
    case light = "浅烘"
    case constant = "恒压"
    case preinfusion = "预浸闷蒸"
    case superBrew = "超萃"

    func matches(_ p: BrewProfile) -> Bool {
        let tag = p.roastTag
        switch self {
        case .all: return true
        case .dark: return tag.contains("深") && !tag.contains("中深")
        case .medium: return tag.contains("中")
        case .light: return tag.contains("浅")
        case .constant: return p.name.contains("恒压") || (p.stages.count == 1 && p.stages.first?.priority == .pressure)
        case .preinfusion: return p.name.contains("预浸") || p.name.contains("闷蒸") || p.name.contains("Bloom") || p.stages.contains(where: { $0.waitAfter >= 6 })
        case .superBrew: return tag.contains("超") || p.name.contains("超萃")
        }
    }
}

private enum StudioCurveSort: String, CaseIterable {
    case recent = "最近使用"
    case name = "名称排序"
    case usage = "使用次数"
}

@MainActor private func curveCoverStyle(_ p: BrewProfile, model: AppModel) -> (Color, String) {
    let hasFlow = p.stages.contains(where: { $0.priority == .flow })
    if hasFlow { return (Theme.morandiSageGreen, "FLOW") }
    let isCustom = model.userProfiles.contains(where: { $0.id == p.id }) && !BrewProfile.presets.contains(where: { $0.id == p.id })
    if isCustom { return (Theme.morandiWarmOat, "CUSTOM") }
    if p.roastTag.contains("浅") { return (Theme.morandiSoftBlush, "PRESS") }
    if p.roastTag.contains("深") && !p.roastTag.contains("中深") { return (Theme.morandiWarmOat, "PRESS") }
    if p.roastTag.contains("中") { return (Theme.morandiDustyBlue, "PRESS") }
    if p.roastTag.contains("超") { return (Theme.morandiMistLavender, "PRESS") }
    // forSeed equivalent deterministic hash
    let hash = abs(p.id.uuidString.hashValue)
    let palette = Theme.morandiPalette
    return (palette[hash % palette.count], "PRESS")
}

private func curveCategoryLabel(_ p: BrewProfile) -> String {
    if p.roastTag.contains("浅") { return "浅烘" }
    if p.roastTag.contains("超") { return "超萃" }
    if p.roastTag.contains("深") && !p.roastTag.contains("中深") { return "深烘" }
    if p.roastTag.contains("中") { return "中烘" }
    return p.roastTag.isEmpty ? "其它" : p.roastTag
}

private func estimatedStageWaters(_ p: BrewProfile) -> [Double] {
    let durations = p.stages.map { Double(max(1, $0.duration)) }
    let sumD = durations.reduce(0, +)
    // For weight-ending profiles estimate target beverage mass ~= brew water passing through puck (~0.9 coefficient not assumed; use nominal target volume).
    let totalMl = p.finishKind == .volume ? p.finishValue : max(30, p.finishValue * 1.15)
    return durations.map { ($0 / sumD) * totalMl }
}

private func formatAmountMl(_ v: Double) -> String {
    let r = (v * 10).rounded() / 10
    if abs(r - r.rounded()) < 0.05 { return "\(Int(r.rounded())) mL" }
    return String(format: "%.1f mL", r)
}

private func curveRowSubtitle(_ p: BrewProfile) -> String {
    if p.stages.isEmpty { return p.roastTag.isEmpty ? "暂无阶段" : p.roastTag }
    var parts: [String] = []
    // Group consecutive stages by priority into "9.0→8.5 bar" chains
    var i = 0
    while i < p.stages.count {
        let pri = p.stages[i].priority
        var vals: [String] = []
        while i < p.stages.count, p.stages[i].priority == pri {
            let v = pri == .pressure ? p.stages[i].pressure : p.stages[i].flow
            vals.append(String(format: "%.1f", v))
            i += 1
        }
        parts.append(vals.joined(separator: "→") + (pri == .pressure ? " bar" : " mL/s"))
    }
    let targetStr = p.finishKind == .weight
        ? "\(String(format: "%.1f", p.finishValue).replacingOccurrences(of: ".0", with: ""))g"
        : "\(Int(p.finishValue))mL"
    parts.append(targetStr)
    return parts.joined(separator: " · ")
}

struct CurvesView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    @State private var searchText = ""
    @State private var filter: StudioCurveFilter = .all
    @State private var sortMode: StudioCurveSort = .recent
    @State private var customOnly = false
    @State private var showManageDialog = false
    @State private var showSortDialog = false
    @State private var showImportPicker = false
    @State private var listWidth: CGFloat = 0

    private var filteredProfiles: [BrewProfile] {
        var list = model.allProfiles.filter { filter.matches($0) }
        if customOnly {
            let userIDs = Set(model.userProfiles.map { $0.id })
            list = list.filter { userIDs.contains($0.id) }
        }
        if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            let q = searchText.lowercased()
            list = list.filter { $0.name.lowercased().contains(q) || $0.roastTag.lowercased().contains(q) || $0.notes.lowercased().contains(q) }
        }
        switch sortMode {
        case .recent:
            let order = model.settings.recentProfileIDs
            list.sort { a, b in
                let ia = order.firstIndex(of: a.id.uuidString) ?? 999
                let ib = order.firstIndex(of: b.id.uuidString) ?? 999
                return ia == ib ? a.updatedAt > b.updatedAt : ia < ib
            }
        case .name:
            list.sort { $0.name.localizedCompare($1.name) == .orderedAscending }
        case .usage:
            list.sort { model.profileUsageCount($0.id) > model.profileUsageCount($1.id) }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 0) {
                    searchToolsRow
                    filterBar.padding(.top, 8)
                }
                .padding(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

                ScrollView {
                    if listWidth >= 620 {
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: listWidth >= 980 ? 3 : 2),
                            spacing: 8
                        ) {
                            if filteredProfiles.isEmpty {
                                Text("没有符合条件的曲线")
                                    .font(.subheadline).foregroundColor(Theme.studioMuted(scheme))
                                    .padding(.vertical, 40)
                            } else {
                                ForEach(filteredProfiles) { p in
                                    NavigationLink(value: p.id) { curveRow(p) }
                                        .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(EdgeInsets(top: 4, leading: 16, bottom: 24, trailing: 16))
                    } else {
                        LazyVStack(spacing: 4) {
                            if filteredProfiles.isEmpty {
                                Text("没有符合条件的曲线")
                                    .font(.subheadline).foregroundColor(Theme.studioMuted(scheme))
                                    .padding(.vertical, 40).frame(maxWidth: .infinity)
                            } else {
                                ForEach(filteredProfiles) { p in
                                    NavigationLink(value: p.id) { curveRow(p) }
                                        .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(EdgeInsets(top: 4, leading: 16, bottom: 24, trailing: 16))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    GeometryReader { g in
                        Color.clear
                            .onAppear { listWidth = g.size.width }
                            .onChange(of: g.size.width) { w in listWidth = w }
                    }
                )
            }
            .background(Theme.studioPage(scheme))
            .navigationBarHidden(true)
            .navigationDestination(for: UUID.self) { id in
                if let p = model.allProfiles.first(where: { $0.id == id }) {
                    CurveDetailView(profile: p)
                }
            }
            .confirmationDialog("曲线库管理", isPresented: $showManageDialog, titleVisibility: .visible) {
                Button("新建本地曲线") { openNewProfile() }
                Button("导入曲线 JSON") { showImportPicker = true }
                Button("待确认提案收件箱") { model.inboxSheetPresented = true }
                Button("取消", role: .cancel) {}
            }
            .confirmationDialog("排序与筛选", isPresented: $showSortDialog, titleVisibility: .visible) {
                ForEach(StudioCurveSort.allCases, id: \.self) { s in
                    Button(sortMode == s ? "✓ \(s.rawValue)" : s.rawValue) { sortMode = s }
                }
                Button(customOnly ? "✓ 仅看我的曲线（点按取消）" : "仅看我的曲线") { customOnly.toggle() }
                Button("取消", role: .cancel) {}
            }
            .fileImporter(isPresented: $showImportPicker, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result {
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url) {
                        model.importProfileData(data)
                        model.showToast("已处理曲线导入文件")
                    }
                }
            }
        }
    }

    // MARK: searchTools + iconOnly actions
    private var searchToolsRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(Theme.studioMuted(scheme))
                    .frame(width: 24, height: 24)
                TextField("搜索曲线", text: $searchText)
                    .font(.system(size: 16))
                    .foregroundColor(Theme.studioInk(scheme))
                    .autocorrectionDisabled()
            }
            .padding(.horizontal, 16)
            .frame(height: 48)
            .background(Theme.studioCard(scheme))
            .clipShape(Capsule())
            .frame(maxWidth: .infinity)

            // iconOnly new (plus)
            Button { openNewProfile() } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .regular))
                    .foregroundColor(Theme.studioInk(scheme))
                    .frame(width: 48, height: 48)
                    .background(Theme.studioCard(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            // iconOnly AI spark
            Button { model.presentAIChat() } label: {
                StudioGlyph(kind: "spark", color: Theme.studioInk(scheme)).frame(width: 24, height: 24)
                    .frame(width: 48, height: 48)
                    .background(Theme.studioCard(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            // iconOnly manage (sliders)
            Button { showManageDialog = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundColor(Theme.studioInk(scheme))
                    .frame(width: 48, height: 48)
                    .background(Theme.studioCard(scheme))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(StudioCurveFilter.allCases, id: \.self) { f in
                        let chosen = filter == f
                        Button {
                            withAnimation(.easeOut(duration: 0.15)) { filter = f }
                        } label: {
                            Text(f.rawValue)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(chosen ? Theme.studioOnPrimary(scheme) : Theme.studioMuted(scheme))
                                .padding(.horizontal, 16)
                                .frame(minHeight: 38)
                                .background(chosen ? Theme.studioPrimary(scheme) : Theme.studioCard(scheme))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Button { showSortDialog = true } label: {
                Text("\(customOnly ? "我的 · " : "")\(sortMode.rawValue) ▾")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Theme.studioInk(scheme))
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 38)
                    .background(Theme.studioCard(scheme))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Theme.studioBorder(scheme), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: Studio list row (cover 50x50 left + marginEnd 12, words weight 1, chevron 16 right)
    private func curveRow(_ p: BrewProfile) -> some View {
        let usage = model.profileUsageCount(p.id)
        let cs = curveCoverStyle(p, model: model)
        return HStack(alignment: .center, spacing: 0) {
            MorandiCoverBadgeView(color: cs.0, tag: cs.1, count: "\(max(p.stages.count, 1))", cornerRadius: 12, size: 50)
                .padding(.trailing, 12)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 8) {
                    Text(p.name)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(Theme.studioInk(scheme))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if usage > 0 {
                        Text("使用 \(usage) 次")
                            .font(.system(size: 12))
                            .foregroundColor(Theme.studioMuted(scheme))
                            .lineLimit(1)
                    }
                }
                Text(curveRowSubtitle(p))
                    .font(.system(size: 14))
                    .foregroundColor(Theme.studioMuted(scheme))
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.studioMuted(scheme))
                .frame(width: 16, height: 16)
                .padding(.leading, 8)
        }
        .padding(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        .frame(minHeight: 68)
        .contentShape(Rectangle())
    }

    private func openNewProfile() {
        let blank = BrewProfile(
            id: UUID(), name: "新建曲线", notes: "", roastTag: "自定义", brewTempC: 92,
            finishKind: .weight, finishValue: 36,
            stages: [
                BrewStage(label: "预浸", duration: 8, priority: .flow, pressure: 0, flow: 3.0, waitAfter: 0),
                BrewStage(label: "萃取", duration: 22, priority: .pressure, pressure: 8.0, flow: 0, waitAfter: 0),
            ],
            isAI: false
        )
        model.editorLaunch = EditorLaunch(profile: blank)
    }
}

// MARK: - Studio Curve Detail (CurveRecipePlanView STUDIO branch)
struct CurveDetailView: View {
    let profile: BrewProfile

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @Environment(\.colorScheme) private var scheme
    @State private var planExpanded = false
    @State private var showBindConfirm = false
    @State private var previewFocus: CurveMetric = .pressure

    private var liveProfile: BrewProfile {
        model.allProfiles.first(where: { $0.id == profile.id }) ?? profile
    }

    var body: some View {
        let p = liveProfile
        let waters = estimatedStageWaters(p)
        let cs = curveCoverStyle(p, model: model)
        let isPreset = BrewProfile.presets.contains(where: { $0.id == p.id })

        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Hero (bottomMargin 12)
                    MorandiRecipeHeroView(
                        color: cs.0,
                        eyebrow: cs.1,
                        title: p.name,
                        summary: heroSummary(p, waters: waters),
                        stageCount: max(p.stages.count, 1)
                    )
                    .padding(.bottom, 12)

                    // SpecStrip order: 设定温度 / 总水量上限 / 阶段数 / 目标杯重 (bottomMargin 14)
                    StudioSpecStripView(items: [
                        ("设定温度", "\(p.brewTempC) °C"),
                        ("总水量上限", formatAmountMl(totalWaterMl(p, waters: waters))),
                        ("阶段数", "\(p.stages.count)"),
                        ("目标杯重", p.finishKind == .weight ? String(format: "%.1f g", p.finishValue) : "不使用"),
                    ])
                    .padding(.bottom, 14)

                    // Bar graph (bottomMargin 16)
                    if !p.stages.isEmpty {
                        let maxTarget = p.stages.map { $0.priority == .pressure ? $0.pressure : $0.flow }.max() ?? 1.0
                        let denom = max(maxTarget, 0.1)
                        StudioStageBarGraphView(stages: p.stages.enumerated().map { idx, st in
                            let val = st.priority == .pressure ? st.pressure : st.flow
                            let unit = st.priority == .pressure ? "bar" : "mL/s"
                            return StudioStageBarItem(
                                id: idx,
                                topLabel: String(format: "%.1f %@", val, unit),
                                fraction: val / denom,
                                waterLabel: formatAmountMl(waters.indices.contains(idx) ? waters[idx] : 0),
                                footLabel: String(format: "#%02d", idx + 1)
                            )
                        })
                        .padding(.bottom, 16)
                    }

                    // Collapsible 萃取方案 (collapsed by default)
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { planExpanded.toggle() }
                    } label: {
                        HStack {
                            Text("萃取方案")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(Theme.studioInk(scheme))
                            Spacer()
                            Text(planExpanded ? "收起详情  ▴" : "展开详情  ▾")
                                .font(.system(size: 14))
                                .foregroundColor(Theme.studioMuted(scheme))
                        }
                        .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 14))
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .studioCardStyle(scheme: scheme, radius: 14)

                    if planExpanded {
                        planBody(p, waters: waters)
                            .padding(.top, 8)
                    }

                    // Real time-axis target curve preview (matches live workbench style)
                    ProfileTargetTimelineCard(profile: p, focusMetric: $previewFocus)
                        .padding(.top, 14)
                        .padding(.bottom, 16)

                    Text("机身原生按泵水量（mL）到达目标自动停泵；按液重模式需连电子秤由 App 辅助保护。实线为开泵后的真实采样，虚线为目标。")
                        .font(.caption2).foregroundColor(Theme.studioMuted(scheme))
                        .padding(.bottom, 20)
                }
                .padding(EdgeInsets(top: 8, leading: 16, bottom: 0, trailing: 16))
            }
            .background(Theme.studioPage(scheme))

            // Bottom CTA bar: 绑定机身按键 + 使用此曲线
            VStack(spacing: 0) {
                Rectangle().fill(Theme.studioBorder(scheme)).frame(height: 1)
                HStack(spacing: 10) {
                    Button { showBindConfirm = true } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "button.programmable").font(.system(size: 13))
                            Text("绑定机身键").font(.system(size: 14, weight: .medium))
                        }
                        .foregroundColor(Theme.studioInk(scheme))
                        .frame(height: 50)
                        .padding(.horizontal, 14)
                        .background(Theme.studioCard(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.studioBorder(scheme)))
                    }
                    Button {
                        model.openExtraction(profile: p)
                    } label: {
                        Text("使用此曲线")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(Theme.studioOnPrimary(scheme))
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(Theme.studioPrimary(scheme))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
            .background(Theme.shellBg(scheme))
            .confirmationDialog("绑定到机身冲煮物理按键？", isPresented: $showBindConfirm, titleVisibility: .visible) {
                Button("确认绑定「\(p.name)」") {
                    model.runAsyncAction("绑定曲线到机身按键", successText: "已绑定「\(p.name)」，按机身冲煮键即可直接运行") {
                        try await machine.bindProfileToShortcut(p)
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("官方 DATA-S 仅支持一条曲线绑定到机身冲煮按键（出厂默认 Constant Pressure）。绑定后按机身物理键即可离线启动该曲线。")
            }
            .onAppear {
                if p.stages.contains(where: { $0.priority == .pressure }) { previewFocus = .pressure } else { previewFocus = .flow }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 14) {
                    Button { model.toggleFavorite(p.id) } label: {
                        Image(systemName: model.isFavorite(p.id) ? "star.fill" : "star")
                            .font(.system(size: 17))
                            .foregroundColor(Theme.studioInk(scheme))
                    }
                    Button {
                        model.editorLaunch = EditorLaunch(profile: p)
                    } label: {
                        StudioGlyph(kind: "edit", color: Theme.studioInk(scheme)).frame(width: 22, height: 22)
                    }
                    .accessibilityLabel(isPreset ? "另存参数草稿" : "编辑草稿")
                }
            }
        }
    }

    private func heroSummary(_ p: BrewProfile, waters: [Double]) -> String {
        let isLocalCustom = model.userProfiles.contains(where: { $0.id == p.id }) && !BrewProfile.presets.contains(where: { $0.id == p.id })
        var parts: [String] = [isLocalCustom ? "本地草稿" : curveCategoryLabel(p)]
        parts.append(formatAmountMl(totalWaterMl(p, waters: waters)))
        if p.finishKind == .weight {
            parts.append(String(format: "%.1f g", p.finishValue))
        }
        return parts.joined(separator: " · ")
    }

    private func totalWaterMl(_ p: BrewProfile, waters: [Double]) -> Double {
        waters.reduce(0, +)
    }

    private func planBody(_ p: BrewProfile, waters: [Double]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(stride(from: 0, to: p.stages.count, by: 2)), id: \.self) { rowStart in
                HStack(alignment: .top, spacing: 12) {
                    stageCard(p, idx: rowStart, water: waters.indices.contains(rowStart) ? waters[rowStart] : 0)
                    if rowStart + 1 < p.stages.count {
                        stageCard(p, idx: rowStart + 1, water: waters.indices.contains(rowStart + 1) ? waters[rowStart + 1] : 0)
                    } else {
                        Color.clear.frame(maxWidth: .infinity, minHeight: 1)
                    }
                }
                .padding(.top, 8)
            }

            Text("水量分配")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(Theme.studioMuted(scheme))
                .padding(.top, 16)
            Text("合计 \(formatAmountMl(waters.reduce(0, +)))")
                .font(.system(size: 14))
                .foregroundColor(Theme.studioInk(scheme))
                .padding(.top, 4)

            // Water allocation stacked bar
            let total = max(0.1, waters.reduce(0, +))
            GeometryReader { geo in
                HStack(spacing: 1) {
                    ForEach(Array(p.stages.enumerated()), id: \.offset) { idx, st in
                        let w = waters.indices.contains(idx) ? waters[idx] : 0
                        Rectangle()
                            .fill(st.priority == .flow ? Color(hex: 0x087A78) : Color(hex: 0x176BD1))
                            .frame(width: max(0, (geo.size.width - CGFloat(p.stages.count - 1)) * CGFloat(w / total)))
                    }
                }
            }
            .frame(height: 10)
            .padding(.top, 8)
        }
    }

    private func stageCard(_ p: BrewProfile, idx: Int, water: Double) -> some View {
        let st = p.stages[idx]
        let isFlow = st.priority == .flow
        let accentColor = isFlow ? Color(hex: 0x087A78) : Color(hex: 0x176BD1)
        let value = isFlow ? st.flow : st.pressure
        let unit = isFlow ? "mL/s" : "bar"

        return VStack(alignment: .leading, spacing: 8) {
            Text(String(format: "%02d  ", idx + 1) + (isFlow ? "流量控制" : "压力控制"))
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(accentColor)
                .lineLimit(1)
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(String(format: "%.1f", value))
                    .font(.system(size: 32, weight: .bold))
                    .foregroundColor(Theme.studioInk(scheme))
                Text(unit).font(.system(size: 14)).foregroundColor(accentColor)
            }
            Text("阶段注水量  \(formatAmountMl(water))")
                .font(.system(size: 13))
                .foregroundColor(accentColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text("运行 \(Int(st.duration))s" + (st.waitAfter > 0 ? " · 浸泡 \(Int(st.waitAfter))s" : ""))
                .font(.system(size: 12))
                .foregroundColor(Theme.studioMuted(scheme))
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
        .frame(maxWidth: .infinity, alignment: .leading)
        .studioCardStyle(scheme: scheme, radius: 14)
    }
}

struct ProfileEditorView: View {
    var launch: EditorLaunch

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var machine: MachineManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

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
                        Image(systemName: "hand.raised.fill").foregroundColor(accent.accent)
                        Text("这是来自提案的草稿。在这里核对并点击「保存到曲线库」才会入库；在此之前没有改动任何已保存曲线或咖啡机。")
                            .font(.caption).foregroundColor(Theme.ink)
                    }
                    .padding(12).background(accent.selectedBg).clipShape(RoundedRectangle(cornerRadius: 12))
                }
                if isPresetSource && !saved {
                    Text("正在编辑内置预置曲线：点击保存将自动另存为「我的曲线」，不会修改原预置。")
                        .font(.caption).foregroundColor(Color.orange).padding(10).frame(maxWidth: .infinity, alignment: .leading).background(Theme.warningBg).clipShape(RoundedRectangle(cornerRadius: 10))
                }

                Menu {
                    ForEach(BrewProfile.presets) { tpl in
                        Button("\(tpl.name)（\(Int(tpl.brewTempC))°C · \(tpl.stages.count)段）") {
                            applyTemplate(tpl)
                        }
                    }
                } label: {
                    HStack {
                        Image(systemName: "doc.on.doc")
                        Text("从内置经典曲线模板快速填充（共 \(BrewProfile.presets.count) 款）")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(Theme.studioInk(scheme))
                    .padding(12)
                    .background(Theme.studioCard(scheme)).clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.studioBorder(scheme)))
                }

                VStack(spacing: 10) {
                    HStack { Text("名称").frame(width: 64, alignment: .leading).foregroundColor(Theme.muted); TextField("曲线名称", text: $draft.name).textFieldStyle(.roundedBorder) }
                    HStack { Text("标签").frame(width: 64, alignment: .leading).foregroundColor(Theme.muted); TextField("如：浅烘水洗 / 中深烘", text: $draft.roastTag).textFieldStyle(.roundedBorder) }
                    Stepper("设定水温：\(draft.brewTempC) °C", value: $draft.brewTempC, in: 85...100)
                    Picker("结束方式", selection: $draft.finishKind) {
                        Text("按液重 (g)").tag(FinishKind.weight)
                        Text("按泵水量 (mL)").tag(FinishKind.volume)
                    }.pickerStyle(.segmented)
                    if draft.finishKind == .weight {
                        Text("提示：DATA-S 机身原生按泵水量停泵；按液重停机需要已连接电子秤。").font(.caption2).foregroundColor(.orange)
                    }
                    VStack(alignment: .leading) {
                        Text("目标值：\(Int(draft.finishValue)) \(draft.finishKind == .weight ? "g" : "mL")").font(.subheadline.bold())
                        Slider(value: $draft.finishValue, in: draft.finishKind == .weight ? 10...120 : 20...220, step: 1).tint(Theme.studioPrimary(scheme))
                    }
                    HStack(alignment: .top) {
                        Text("备注").frame(width: 64, alignment: .leading).foregroundColor(Theme.muted)
                        TextField("风味思路或调参说明", text: $draft.notes, axis: .vertical).textFieldStyle(.roundedBorder)
                    }
                }
                .font(.subheadline)
                .cardStyle()

                VStack(alignment: .leading, spacing: 8) {
                    ProfileTargetTimelineCard(profile: draft, focusMetric: .constant(draft.stages.contains(where: { $0.priority == .flow }) ? .flow : .pressure))
                    Text("目标曲线随下方阶段参数实时更新（虚线）。同一阶段内压力或流量优先二选一，不同阶段之间可自由混合压力段与流量段。").font(.caption2).foregroundStyle(Theme.muted)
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
                .buttonStyle(.bordered).tint(Theme.studioPrimary(scheme)).disabled(draft.stages.count >= 12)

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
                                model.runAsyncAction("下发曲线") {
                                    _ = try await machine.uploadProfile(draft)
                                }
                            }
                            .buttonStyle(.bordered).tint(accent.accent).disabled(!machine.isConnected)
                            Button("用于本杯 →") {
                                let toOpen = draft
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                                    model.openExtraction(profile: toOpen)
                                }
                            }.buttonStyle(.borderedProminent).tint(Theme.studioPrimary(scheme))
                        }
                        if !uploadStatus.isEmpty { Text(uploadStatus).font(.caption).foregroundStyle(Theme.muted) }
                    }
                    .cardStyle()
                }

                Button(action: saveTapped) {
                    Text("保存到曲线库").font(.headline.bold()).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 14).background(Theme.studioPrimary(scheme)).clipShape(RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(.plain)
            }
            .padding(14)
        }
        .background(Theme.studioPage(scheme))
        .navigationTitle("曲线编辑器")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("放弃") { dismiss() } }
        }
    }

    private func addStage() {
        guard draft.stages.count < 12 else { return }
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

    private func applyTemplate(_ tpl: BrewProfile) {
        // Keep user's current name (or adopt template name if still default/empty), fill technique fields
        draft.stages = tpl.stages
        draft.brewTempC = tpl.brewTempC
        draft.finishKind = tpl.finishKind
        draft.finishValue = tpl.finishValue
        draft.roastTag = tpl.roastTag
        draft.notes = tpl.notes
        draft.autoLink = false
        if draft.name.isEmpty || draft.name == "未命名曲线" { draft.name = tpl.name + " 副本" }
        saved = false
        model.showToast("已套用「\(tpl.name)」参数模板，可继续微调后保存")
    }

    private func saveTapped() {
        draft.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名曲线" : draft.name
        if draft.stages.last != nil { draft.stages[draft.stages.count - 1].waitAfter = 0 }
        let errs = ProfileCompiler.validationErrors(draft, maxPressure: max(10.0, model.settings.maxAutoPressure), maxFlow: 10.0)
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
                    Slider(value: $stage.pressure, in: 0...min(maxPressure, 10.5), step: 0.1).tint(accent.accent)
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack { Text("目标流量"); Spacer(); Text(String(format: "%.1f ml/s", stage.flow)).font(.subheadline.bold()).foregroundStyle(accent.accent) }
                        .font(.caption)
                    Slider(value: $stage.flow, in: 0...8.0, step: 0.1).tint(accent.accent)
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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if model.inboxProposals.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "tray").font(.system(size: 44)).foregroundStyle(Theme.muted)
                    Text("暂无待确认的提案").font(.headline).foregroundStyle(Theme.studioInk(scheme))
                    Text("DATA.AI 或 Open MCP 生成的曲线、豆子入库、复盘草稿都会先进入这里，只有你确认并原生保存后才会生效。")
                        .font(.caption).foregroundStyle(Theme.studioMuted(scheme)).multilineTextAlignment(.center).padding(.horizontal, 32)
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
                                    .buttonStyle(.borderedProminent).tint(Color(hex: 0x111113)).font(.caption)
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

// MARK: - Real target curve preview on time axis (used by curve detail & editor)
struct ProfileTargetTimelineCard: View {
    var profile: BrewProfile
    @Binding var focusMetric: CurveMetric
    @Environment(\.colorScheme) private var scheme

    private var hasPressure: Bool { profile.stages.contains(where: { $0.priority == .pressure }) }
    private var hasFlow: Bool { profile.stages.contains(where: { $0.priority == .flow }) }
    private var visible: Set<CurveMetric> {
        var s: Set<CurveMetric> = []
        if hasPressure { s.insert(.pressure) }
        if hasFlow { s.insert(.flow) }
        if s.isEmpty { s = [.pressure] }
        return s
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("时间轴目标曲线").font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.studioInk(scheme))
                Spacer()
                Text("总时长 ~\(profile.plannedWallDuration)s").font(.caption2.monospacedDigit()).foregroundColor(Theme.studioMuted(scheme))
            }
            HStack(spacing: 12) {
                if hasPressure {
                    Button { focusMetric = .pressure } label: {
                        HStack(spacing: 4) {
                            Circle().fill(CurveMetric.pressure.color(scheme)).frame(width: 7, height: 7)
                            Text("压力目标 (bar)").font(.caption).foregroundColor(focusMetric == .pressure ? Theme.studioInk(scheme) : Theme.studioMuted(scheme))
                        }
                    }.buttonStyle(.plain)
                }
                if hasFlow {
                    Button { focusMetric = .flow } label: {
                        HStack(spacing: 4) {
                            Circle().fill(CurveMetric.flow.color(scheme)).frame(width: 7, height: 7)
                            Text("流量目标 (mL/s)").font(.caption).foregroundColor(focusMetric == .flow ? Theme.studioInk(scheme) : Theme.studioMuted(scheme))
                        }
                    }.buttonStyle(.plain)
                }
                Spacer()
            }
            LiveCurveChartView(
                profile: profile,
                samples: [],
                visibleMetrics: visible,
                focusMetric: $focusMetric,
                showTargets: true,
                showStageLabels: true,
                showEndpointLabels: false,
                fixedAxes: false,
                initialTimeSeconds: max(40, Double(profile.plannedWallDuration) + 8),
                referenceSamples: [],
                height: 205
            )
            Text("横轴为真实萃取时间轴（含关泵浸泡段），开泵后实测曲线将以实线叠加。")
                .font(.caption2).foregroundColor(Theme.studioMuted(scheme))
        }
        .padding(14)
        .studioCardStyle(scheme: scheme)
    }
}

