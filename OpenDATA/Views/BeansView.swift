import SwiftUI
import OpenDATACore

struct BeansView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showAdd = false
    @State private var ledgerBatch: BeanBatch? = nil

    private var accent: OHThemeKey { OHThemeKey.fromStored(model.settings.accentName) }

    private var sortedBatches: [BeanBatch] {
        model.beanBatches.sorted { a, b in a.isPinned != b.isPinned ? a.isPinned : a.createdAt > b.createdAt }
    }

    var body: some View {
        NavigationStack {
            List {
                if model.preparedBean != nil {
                    Section {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("本杯正在使用").font(.caption.bold()).foregroundStyle(accent.accent)
                                Text("\(model.preparedBean?.name ?? "") · 粉量 \(Int(model.settings.preparedDoseG))g").font(.subheadline.bold())
                            }
                            Spacer()
                            Button("取消准备") { model.prepareBean(nil) }.font(.caption)
                        }
                    }
                }

                Section {
                    if sortedBatches.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("豆仓还是空的").font(.headline)
                            Text("手动添加豆袋信息，或让 HOYI.AI 帮你整理豆袋文字生成入库草稿（不会未经确认自动入库）。")
                                .font(.caption).foregroundStyle(Theme.muted)
                            Button("让 AI 整理豆袋入库草稿") { model.presentAIChat(prompt: OHAIPolicy.templates[0].prompt) }
                                .font(.caption.bold()).buttonStyle(.bordered).tint(accent.accent)
                        }.padding(.vertical, 6)
                    }
                    ForEach(sortedBatches) { b in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(b.name).font(.headline)
                                if b.isPinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(accent.accent) }
                                Spacer()
                                Text(b.restStatusText()).font(.caption2).foregroundStyle(accent.accent)
                            }
                            Text([b.roaster, b.origin, b.process, b.roastLevel].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(Theme.muted)
                            if !b.flavorNotes.isEmpty { Text("风味：\(b.flavorNotes)").font(.caption2).foregroundStyle(Theme.muted) }
                            HStack {
                                Text("剩余 \(Int(b.remainingGrams)) g / 每份 \(Int(b.doseGrams)) g").font(.caption.bold())
                                Spacer()
                                Button("出入库") { ledgerBatch = b }.font(.caption)
                                Button(model.preparedBean?.id == b.id ? "已准备" : "准备本杯") {
                                    model.prepareBean(b, doseG: b.doseGrams)
                                }
                                .font(.caption).buttonStyle(.bordered).tint(accent.accent)
                            }
                        }
                        .padding(.vertical, 4)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { model.deleteBeanBatch(id: b.id) } label: { Label("删除", systemImage: "trash") }
                            Button { var c = b; c.isPinned.toggle(); model.saveBeanBatch(c) } label: { Label("置顶", systemImage: "pin") }.tint(.orange)
                        }
                    }
                } header: {
                    HStack { Text("咖啡豆批次 (\(model.beanBatches.count))"); Spacer(); Button("＋ 新增") { model.beanFormDraft = BeanBatch(name: "") } }
                }
            }
            .navigationTitle("豆子库存")
            .sheet(item: $ledgerBatch) { b in StockAdjustSheet(batch: b) }
        }
    }
}

struct StockAdjustSheet: View {
    var batch: BeanBatch
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var delta: Double = 18
    @State private var isAdd = false

    var body: some View {
        NavigationStack {
            Form {
                Section("调整 \(batch.name) 库存") {
                    Picker("类型", selection: $isAdd) { Text("消耗/萃取扣减").tag(false); Text("补充/新入").tag(true) }.pickerStyle(.segmented)
                    Stepper("克数：\(Int(delta)) g", value: $delta, in: 5...2000, step: 5)
                }
                if !model.beanLedger.filter({ $0.batchId == batch.id }).isEmpty {
                    Section("最近台账") {
                        ForEach(model.beanLedger.filter { $0.batchId == batch.id }.prefix(8)) { e in
                            HStack { Text("\(e.kind)").font(.caption); Spacer(); Text(String(format: "%+.1fg", e.deltaGrams)).font(.caption.bold()) }
                        }
                    }
                }
            }
            .navigationTitle("豆量出入库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认") { model.adjustBeanStock(id: batch.id, delta: isAdd ? delta : -delta); dismiss() }
                }
            }
        }
    }
}

struct BeanFormSheet: View {
    var initialBean: BeanBatch
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var b = BeanBatch(name: "")
    @State private var roastDate = Date()
    @State private var hasRoastDate = false
    @State private var priceText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("基础信息") {
                    TextField("豆名（必填）", text: $b.name)
                    TextField("烘焙商", text: $b.roaster)
                    TextField("产国 / 产区 / 庄园", text: $b.origin)
                    TextField("处理法（如水洗、日晒、厌氧蜜处理）", text: $b.process)
                    TextField("豆种（如瑰夏、铁皮卡）", text: $b.variety)
                    Picker("烘焙度", selection: $b.roastLevel) {
                        ForEach(["极浅烘", "浅烘", "浅中烘", "中烘", "中深烘", "深烘"], id: \.self) { Text($0).tag($0) }
                    }
                }
                Section("日期与养豆") {
                    Toggle("填写烘焙日期", isOn: $hasRoastDate)
                    if hasRoastDate { DatePicker("烘焙日期", selection: $roastDate, displayedComponents: .date) }
                    Stepper("目标养豆天数：\(b.restTargetDays) 天", value: $b.restTargetDays, in: 0...45)
                }
                Section("库存与冲煮") {
                    Stepper("入库总克数：\(Int(b.remainingGrams)) g", value: $b.remainingGrams, in: 0...3000, step: 10)
                    Stepper("单杯粉量：\(Int(b.doseGrams)) g", value: $b.doseGrams, in: 8...30, step: 0.5)
                    TextField("风味描述", text: $b.flavorNotes)
                    TextField("研磨参考备注", text: $b.grindNote)
                    TextField("价格（元，选填）", text: $priceText).keyboardType(.decimalPad)
                }
            }
            .navigationTitle("豆子入库 / 编辑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存入库") {
                        guard !b.name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                        b.roastDate = hasRoastDate ? roastDate : nil
                        b.price = Double(priceText)
                        model.saveBeanBatch(b)
                        // Clear any matching bean proposal from inbox
                        for p in model.inboxProposals where p.kind == .beanEntry && p.bean?.id == b.id {
                            model.dismissProposalFromInbox(p)
                        }
                        model.consumePreparedDoseIfNeeded()
                        dismiss()
                    }.disabled(b.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                b = initialBean
                hasRoastDate = initialBean.roastDate != nil
                if let d = initialBean.roastDate { roastDate = d }
                if let pr = initialBean.price { priceText = String(pr) }
            }
        }
    }
}
