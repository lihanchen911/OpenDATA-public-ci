// Adapted in part from OpenHOYI PresetSlots.kt, HomeDirectPresetSlots.kt, OpenMcpProposalInbox, GPL-2.0.
import Foundation
import OpenDATACore

extension AppModel {
    // MARK: Event log (for Open MCP list_recent_events)
    func recordEvent(_ kind: String, _ detail: String) {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        let line = "\(fmt.string(from: Date())) \(kind) \(detail)"
        eventLog.insert(line, at: 0)
        if eventLog.count > 80 { eventLog = Array(eventLog.prefix(80)) }
    }

    // MARK: A–D preset slots (OpenHOYI PresetSlots.userFacing = 1...4, label 'A'..'D')
    func slotLabel(_ slot: Int) -> String {
        let labels = ["A", "B", "C", "D"]
        guard slot >= 1, slot <= 4 else { return "?" }
        return labels[slot - 1]
    }

    func profileForSlot(_ slot: Int) -> BrewProfile? {
        guard slot >= 1, slot <= 4, settings.presetSlots.count >= slot else { return nil }
        let raw = settings.presetSlots[slot - 1]
        if raw == "empty" || raw.isEmpty { return nil }
        return UUID(uuidString: raw).flatMap { uuid in allProfiles.first(where: { $0.id == uuid }) }
    }

    func bindSlot(_ slot: Int, profile: BrewProfile?) {
        guard slot >= 1, slot <= 4 else { return }
        var slots = settings.presetSlots
        while slots.count < 4 { slots.append("empty") }
        slots[slot - 1] = profile?.id.uuidString ?? "empty"
        settings.presetSlots = slots
        recordEvent("preset.updated", "\(slotLabel(slot)) -> \(profile?.name ?? "空槽")")
    }

    var recentProfiles: [BrewProfile] {
        let resolved = settings.recentProfileIDs.compactMap { s in
            UUID(uuidString: s).flatMap { u in allProfiles.first { $0.id == u } }
        }
        if resolved.isEmpty { return Array(allProfiles.prefix(4)) }
        return resolved
    }

    func touchRecentProfile(_ id: UUID) {
        var list = settings.recentProfileIDs.filter { $0 != id.uuidString }
        list.insert(id.uuidString, at: 0)
        settings.recentProfileIDs = Array(list.prefix(8))
    }

    // MARK: Bean inventory (OpenHOYI bean-core style)
    var preparedBean: BeanBatch? {
        UUID(uuidString: settings.activeBeanIDString).flatMap { id in beanBatches.first { $0.id == id } }
    }

    func saveBeanBatch(_ b: BeanBatch) {
        if let idx = beanBatches.firstIndex(where: { $0.id == b.id }) {
            let old = beanBatches[idx]
            beanBatches[idx] = b
            let diff = b.remainingGrams - old.remainingGrams
            if abs(diff) > 0.05 {
                beanLedger.insert(BeanLedgerEntry(batchId: b.id, batchName: b.name, kind: diff >= 0 ? "ADD" : "ADJUST", deltaGrams: diff, note: "库存修正"), at: 0)
            }
        } else {
            beanBatches.insert(b, at: 0)
            beanLedger.insert(BeanLedgerEntry(batchId: b.id, batchName: b.name, kind: "ADD", deltaGrams: b.remainingGrams, note: "录入豆仓"), at: 0)
        }
        if beanLedger.count > 300 { beanLedger = Array(beanLedger.prefix(300)) }
        recordEvent("bean.saved", b.name)
        showToast("已保存豆子「\(b.name)」")
    }

    func deleteBeanBatch(id: UUID) {
        beanBatches.removeAll { $0.id == id }
        if settings.activeBeanIDString == id.uuidString { settings.activeBeanIDString = "" }
    }

    func adjustBeanStock(id: UUID, delta: Double, note: String = "手动扣减/补充") {
        guard let idx = beanBatches.firstIndex(where: { $0.id == id }) else { return }
        var b = beanBatches[idx]
        b.remainingGrams = max(0, b.remainingGrams + delta)
        beanBatches[idx] = b
        beanLedger.insert(BeanLedgerEntry(batchId: id, batchName: b.name, kind: delta >= 0 ? "ADD" : "CONSUME", deltaGrams: delta, note: note), at: 0)
        showToast("\(b.name) 余量 \(Int(b.remainingGrams))g")
    }

    func prepareBean(_ b: BeanBatch?, doseG: Double? = nil) {
        settings.activeBeanIDString = b?.id.uuidString ?? ""
        if let d = doseG, d >= 3, d <= 60 { settings.preparedDoseG = d }
        else if let b { settings.preparedDoseG = b.doseGrams }
        settings.beanInput.doseG = settings.preparedDoseG
        if let b { settings.beanInput.beanName = b.name }
        recordEvent("bean.prepared", "\(b?.name ?? "清除") · \(settings.preparedDoseG)g")
    }

    /// Consume one prepared dose from inventory (called after a brew is logged or explicitly by user).
    func consumePreparedDoseIfNeeded() {
        guard let bean = preparedBean else { return }
        adjustBeanStock(id: bean.id, delta: -settings.preparedDoseG, note: "冲煮出豆")
    }

    // MARK: Proposal inbox (OpenHOYI semantics: confirm opens prefilled native form, NEVER auto-saves)
    func enqueueProposal(_ p: InboxProposal) {
        var copy = p
        if copy.kind == .curve, var prof = copy.profile {
            prof.isAI = true
            copy.profile = prof
        }
        inboxProposals.insert(copy, at: 0)
        recordEvent("proposal.queued", p.title)
    }

    func dismissProposalFromInbox(_ p: InboxProposal) {
        inboxProposals.removeAll { $0.id == p.id }
    }

    func completeProposalSource(_ id: UUID?) {
        guard let id else { return }
        inboxProposals.removeAll { $0.id == id }
    }

    /// Opens the corresponding native prefilled editor/form. Does NOT save anything by itself.
    func openProposalInNativeEditor(_ p: InboxProposal) {
        switch p.kind {
        case .curve:
            if let prof = p.profile { editorLaunch = EditorLaunch(profile: prof, sourceProposalID: p.id) }
        case .beanEntry:
            if let b = p.bean { beanFormDraft = b }
        case .brewReview:
            if let sid = p.shotID, shots.contains(where: { $0.id == sid }) {
                reviewDraftLaunch = ReviewDraftLaunch(shotID: sid, initialText: p.reviewText, initialRating: p.reviewRating, initialTags: p.reviewTags, sourceProposalID: p.id)
            } else {
                showToast("对应的历史萃取记录已不存在")
            }
        }
    }

    func presentAIChat(prompt: String? = nil, shotID: UUID? = nil) {
        ai.queuedPrompt = prompt
        ai.queuedCompletionShotID = shotID
        isAIChatPresented = true
    }

    func profileUsageCount(_ id: UUID) -> Int {
        let count = shots.filter { $0.profileId == id }.count
        return count
    }

    /// Parses an AI/MCP curve JSON dictionary into a validated BrewProfile, preserving unchanged fields if replacing.
    func parseCurveDictionary(_ dict: [String: Any]) throws -> BrewProfile {
        let root: [String: Any]
        if let nested = dict["curve"] as? [String: Any] { root = nested }
        else if let nested = dict["profile"] as? [String: Any] { root = nested }
        else { root = dict }

        guard let name = (root["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            throw ModbusProtocolError.invalidArgument("缺少曲线名称 name")
        }
        let roastTag = (root["roastTag"] as? String) ?? (root["tag"] as? String) ?? "AI 定制"
        let brewTempC = (root["brewTempC"] as? Int) ?? Int((root["temperatureC"] as? NSNumber)?.doubleValue ?? (root["brewTempC"] as? NSNumber)?.doubleValue ?? 92)
        let finishKind: FinishKind
        if let fk = root["finishKind"] as? String {
            finishKind = (fk == "volume" || fk.lowercased().contains("ml")) ? .volume : .weight
        } else {
            finishKind = .weight
        }
        let finishValue: Double
        if let fv = (root["finishValue"] as? NSNumber)?.doubleValue { finishValue = fv }
        else if let fv = (root["targetYieldG"] as? NSNumber)?.doubleValue { finishValue = fv }
        else { finishValue = finishKind == .weight ? 36 : 90 }

        guard let stagesRaw = root["stages"] as? [[String: Any]], !stagesRaw.isEmpty else {
            throw ModbusProtocolError.invalidArgument("stages 必须为非空数组（1–12 段）")
        }
        var stages: [BrewStage] = []
        for (idx, s) in stagesRaw.enumerated() {
            let label = (s["label"] as? String) ?? (s["name"] as? String) ?? "阶段 \(idx + 1)"
            let duration = max(1, Int((s["duration"] as? NSNumber)?.doubleValue ?? (s["durationS"] as? NSNumber)?.doubleValue ?? 10))
            let priRaw = ((s["priority"] as? String) ?? (s["controlMode"] as? String) ?? "pressure").lowercased()
            let priority: StagePriority = priRaw.contains("flow") ? .flow : .pressure
            let pressure = (s["pressure"] as? NSNumber)?.doubleValue ?? (s["pressureBar"] as? NSNumber)?.doubleValue ?? 0
            let flow = (s["flow"] as? NSNumber)?.doubleValue ?? (s["flowMlS"] as? NSNumber)?.doubleValue ?? 0
            let wait = max(0, Int((s["waitAfter"] as? NSNumber)?.doubleValue ?? (s["waitS"] as? NSNumber)?.doubleValue ?? 0))
            stages.append(BrewStage(label: String(label.prefix(20)), duration: min(duration, 120), priority: priority,
                                    pressure: min(max(pressure, 0), 12), flow: min(max(flow, 0), 10),
                                    waitAfter: idx == stagesRaw.count - 1 ? 0 : min(wait, 60)))
        }
        var p = BrewProfile(name: String(name.prefix(40)), notes: (root["notes"] as? String) ?? "", roastTag: roastTag,
                            brewTempC: min(max(brewTempC, 85), 100), finishKind: finishKind, finishValue: finishValue,
                            autoLink: (root["autoLink"] as? Bool) ?? false, stages: stages, isAI: true)
        if let idStr = root["id"] as? String, let uuid = UUID(uuidString: idStr), userProfiles.contains(where: { $0.id == uuid }) {
            p.id = uuid
        }
        p = ProfileSanitizer.sanitize(p, maxPressure: settings.maxAutoPressure, maxFlow: 7.5).profile
        let issues = ProfileCompiler.validationErrors(p, maxPressure: settings.maxAutoPressure, maxFlow: 7.5)
        guard issues.isEmpty else {
            throw ModbusProtocolError.invalidArgument("曲线安全校验未通过：" + issues.joined(separator: "；"))
        }
        return p
    }
}


@MainActor
extension AppModel {
    func clearLivePreviewSamples() {
        liveCurveSamples = []
    }
}
