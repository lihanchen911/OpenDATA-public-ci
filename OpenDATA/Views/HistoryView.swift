import SwiftUI
import OpenDATACore

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var search = ""
    @State private var exportItem: CSVExportItem?

    private struct CSVExportItem: Identifiable { let id = UUID(); let url: URL }

    private var filtered: [ShotRecord] {
        model.shots.filter { search.isEmpty || $0.profileName.localizedCaseInsensitiveContains(search) || $0.beanName.localizedCaseInsensitiveContains(search) || $0.tasteTags.contains(where: { $0.contains(search) }) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if !model.shots.isEmpty { statsCard }

                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("搜索曲线、豆子或口味标签", text: $search).textFieldStyle(.plain)
                    }
                    .padding(10)
                    .background(Theme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    if filtered.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "cup.and.saucer").font(.system(size: 44)).foregroundStyle(.secondary)
                            Text(model.shots.isEmpty ? "还没有萃取记录" : "没有匹配的记录").font(.headline)
                            Text("在冲煮页下发并萃取，或在 DATA.AI 运行闭环，结束后会自动记录整条压力、流量、液重与水温曲线。")
                                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        .padding(32).frame(maxWidth: .infinity).cardStyle()
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(filtered) { shot in
                                NavigationLink(value: shot.id) { ShotListCard(shot: shot) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(14)
            }
            .background(Theme.pageBackground)
            .navigationTitle("萃取记录")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if let url = model.exportShotsCSVURL() { exportItem = CSVExportItem(url: url) }
                    } label: { Image(systemName: "square.and.arrow.up") }
                    .disabled(model.shots.isEmpty)
                }
            }
            .navigationDestination(for: UUID.self) { id in
                ShotDetailView(shotID: id)
            }
            .sheet(item: $exportItem) { item in ActivityShareView(items: [item.url]) }
        }
    }

    private var statsCard: some View {
        let avgYield = model.shots.map { $0.measuredYieldG }.reduce(0, +) / Double(max(1, model.shots.count))
        let rated = model.shots.filter { $0.rating > 0 }
        let avgRating = rated.isEmpty ? 0 : Double(rated.map { $0.rating }.reduce(0, +)) / Double(rated.count)
        return HStack(spacing: 10) {
            MetricBox(title: "累计杯数", value: "\(model.shots.count)", unit: "杯", compact: true)
            MetricBox(title: "平均液重", value: String(format: "%.1f", avgYield), unit: "g", color: Theme.weightGreen, compact: true)
            MetricBox(title: "平均评分", value: rated.isEmpty ? "—" : String(format: "%.1f", avgRating), unit: "分", color: .orange, compact: true)
        }
        .cardStyle()
    }
}

private struct ShotListCard: View {
    var shot: ShotRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(shot.profileName).font(.headline).lineLimit(1)
                if shot.isMock { Text("演示").font(.caption2).padding(.horizontal, 5).padding(.vertical, 2).background(Color.blue.opacity(0.14)).foregroundStyle(.blue).clipShape(Capsule()) }
                Spacer()
                Text(shot.startedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
            }
            CurveChartView(profile: nil, samples: shot.samples, showTargets: false, height: 64, compact: true)
            HStack {
                Text(shot.measuredYieldG > 0 ? "\(String(format: "%.1f", shot.measuredYieldG))g" : "液重未测")
                Text("· \(String(format: "%.1f", shot.durationS))s")
                Text("· 峰值 \(String(format: "%.1f", shot.peakPressure))bar")
                Spacer()
                if shot.rating > 0 {
                    Text(String(repeating: "★", count: min(5, shot.rating))).font(.caption2).foregroundStyle(.orange)
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            if !shot.tasteTags.isEmpty {
                HStack(spacing: 5) {
                    ForEach(shot.tasteTags.prefix(4), id: \.self) { t in
                        Text(t).font(.caption2).padding(.horizontal, 6).padding(.vertical, 2).background(Color.primary.opacity(0.06)).clipShape(Capsule())
                    }
                }
            }
        }
        .cardStyle()
    }
}

private struct JSONShotItem: Identifiable { let id = UUID(); let url: URL }

struct ShotDetailView: View {
    @EnvironmentObject private var model: AppModel
    var shotID: UUID

    @State private var showTargets = true
    @State private var showP = true
    @State private var showF = true
    @State private var showW = true
    @State private var showT = false
    @State private var notes = ""
    @State private var yieldDraft: Double = 0
    @State private var exportItem: JSONShotItem?
    @State private var isReviewing = false

    var body: some View {
        ScrollView {
            if let shot = model.shots.first(where: { $0.id == shotID }) {
                VStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(shot.profileName).font(.title3.bold())
                            Spacer()
                            Text(shot.startedAt.formatted(date: .long, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                        }
                        CurveChartView(profile: showTargets ? shot.profileSnapshot : nil, samples: shot.samples,
                                       showTargets: showTargets, showPressure: showP, showFlow: showF,
                                       showWeight: showW, showTemp: showT, height: 235)
                        HStack(spacing: 6) {
                            Button("目标") { showTargets.toggle() }.font(.caption2).buttonStyle(.bordered)
                            Toggle("压力", isOn: $showP).font(.caption2)
                            Toggle("流量", isOn: $showF).font(.caption2)
                            Toggle("液重", isOn: $showW).font(.caption2)
                            Toggle("温度", isOn: $showT).font(.caption2)
                        }
                    }
                    .cardStyle()

                    VStack(spacing: 8) {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            MetricBox(title: "实测液重", value: String(format: "%.1f", shot.measuredYieldG), unit: "g", color: Theme.weightGreen, compact: true)
                            MetricBox(title: "总时长", value: String(format: "%.1f", shot.durationS), unit: "s", compact: true)
                            MetricBox(title: "粉水比", value: shot.ratioText, color: Theme.accent(model.settings.accentName), compact: true)
                            MetricBox(title: "峰值压力", value: String(format: "%.2f", shot.peakPressure), unit: "bar", color: Theme.pressureBlue, compact: true)
                            MetricBox(title: "平均压力", value: String(format: "%.2f", shot.avgPressure), unit: "bar", color: Theme.pressureBlue, compact: true)
                            MetricBox(title: "峰值流量", value: String(format: "%.2f", shot.peakFlow), unit: "ml/s", color: Theme.flowTeal, compact: true)
                        }
                        Stepper("补录/修正液重：\(String(format: "%.1f", yieldDraft)) g", value: $yieldDraft, in: 0...200, step: 0.5) { _ in }
                        Button("应用液重修正") { model.updateShotMeta(id: shot.id, yield: yieldDraft.rounded()) }
                            .font(.caption).buttonStyle(.bordered)
                    }
                    .cardStyle()

                    VStack(alignment: .leading, spacing: 10) {
                        Text("口味与评分").font(.headline)
                        HStack(spacing: 8) {
                            ForEach(1...5, id: \.self) { star in
                                Button { model.updateShotMeta(id: shot.id, rating: star) } label: {
                                    Image(systemName: shot.rating >= star ? "star.fill" : "star").font(.title3).foregroundStyle(.orange)
                                }.buttonStyle(.plain)
                            }
                        }
                        FlowTagGrid(tags: shot.tasteTags) { tag in
                            var set = Set(shot.tasteTags)
                            if set.contains(tag) { set.remove(tag) } else { set.insert(tag) }
                            model.updateShotMeta(id: shot.id, tags: Array(set))
                        }
                        TextField("口味备注", text: $notes, axis: .vertical).textFieldStyle(.roundedBorder)
                            .onChange(of: notes) { newVal in model.updateShotMeta(id: shot.id, notes: newVal) }
                    }
                    .cardStyle()

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("AI 完杯复盘").font(.headline)
                            Spacer()
                            Button {
                                Task {
                                    isReviewing = true
                                    if let review = await model.requestAIReview(for: shot) { model.updateShotReview(id: shot.id, text: review) }
                                    isReviewing = false
                                }
                            } label: { Label("生成复盘", systemImage: "sparkles").font(.caption.bold()) }
                            .buttonStyle(.borderedProminent)
                            .disabled(isReviewing || !model.ai.hasAPIKey)
                        }
                        if isReviewing { ProgressView() }
                        if shot.aiReview.isEmpty {
                            Text("结合本杯曲线与采样，让 DeepSeek 给出下一杯调整建议（需在设备页保存 API Key）。")
                                .font(.caption).foregroundStyle(.secondary)
                        } else {
                            Text(shot.aiReview).font(.subheadline).textSelection(.enabled)
                        }
                    }
                    .cardStyle()

                    HStack(spacing: 10) {
                        Button("导出本条 JSON") {
                            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.prettyPrinted]
                            if let d = try? encoder.encode(shot), let url = try? LocalStore.writeTemp(d, filename: "OpenDATA-单杯记录.json") {
                                exportItem = JSONShotItem(url: url)
                            }
                        }
                        .buttonStyle(.bordered)
                        Button(role: .destructive) {
                            model.deleteShot(id: shot.id)
                        } label: { Text("删除记录") }.buttonStyle(.bordered)
                    }
                    .cardStyle()
                }
                .padding(14)
                .onAppear {
                    notes = shot.notes
                    yieldDraft = shot.measuredYieldG
                }
            } else {
                Text("记录已删除").padding(40)
            }
        }
        .background(Theme.pageBackground)
        .navigationTitle("曲线复盘")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $exportItem) { item in ActivityShareView(items: [item.url]) }
    }
}

private struct FlowTagGrid: View {
    var tags: [String]
    var onToggle: (String) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 82))], alignment: .leading, spacing: 8) {
            ForEach(TasteFeedback.quickTags, id: \.self) { tag in
                Button { onToggle(tag) } label: {
                    Text(tag).font(.caption)
                        .frame(maxWidth: .infinity).padding(.vertical, 7)
                        .background(tags.contains(tag) ? Color.orange.opacity(0.2) : Color.primary.opacity(0.05))
                        .foregroundStyle(tags.contains(tag) ? .orange : .primary)
                        .clipShape(Capsule())
                }.buttonStyle(.plain)
            }
        }
    }
}
