// HOYI.AI chat experience adapted from OpenHOYI AiChatActivity.kt, AiChatPolicy.kt,
// AiPromptTemplates.kt (GPL-2.0). Proposals only open native editors; never auto-save or run hardware.
import SwiftUI
import OpenDATACore
import UIKit

struct AIChatView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var ai: AIAssistant
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    @State private var input = ""
    @State private var pendingCursor: Int? = nil
    @State private var pendingTemplate: AIPromptTemplate? = nil
    @State private var showOverwriteAlert = false
    @State private var showClearConfirm = false
    @State private var localInboxOpen = false

    private var accent: OHThemeKey { OHThemeKey.fromStored(model.settings.accentName) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                templateStrip

                if !ai.hasAPIKey {
                    apiKeyBanner
                }

                if ai.messages.isEmpty {
                    welcomePane
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(ai.messages) { m in MessageBubble(entry: m).id(m.id) }
                            }.padding(12)
                        }
                        .scrollDismissesKeyboard(.interactively)
                        .onChange(of: ai.messages.count) { _ in
                            if let last = ai.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                        }
                    }
                }

                if ai.isSending {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.8).tint(Theme.studioMuted(scheme))
                        Text(ai.statusNote.isEmpty ? "AI 正在思考…" : ai.statusNote)
                            .font(.caption).foregroundColor(Theme.studioMuted(scheme))
                        Spacer(minLength: 0)
                    }.padding(.horizontal, 14).padding(.vertical, 6)
                }

                inputBar
            }
            .background(Theme.studioPage(scheme))
            .navigationTitle("DATA.AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.down").font(.headline).foregroundColor(Theme.studioInk(scheme))
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button { localInboxOpen = true } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "tray.full").foregroundColor(Theme.studioInk(scheme))
                            if !model.inboxProposals.isEmpty {
                                Circle().fill(Theme.stopRed).frame(width: 8, height: 8).offset(x: 2, y: -2)
                            }
                        }
                    }
                    .accessibilityLabel("待确认提案收件箱")
                    Button { showClearConfirm = true } label: {
                        Image(systemName: "trash").foregroundColor(Theme.studioInk(scheme))
                    }
                    .disabled(ai.messages.isEmpty)
                }
            }
            .alert("覆盖当前输入？", isPresented: $showOverwriteAlert) {
                Button("取消", role: .cancel) {}
                Button("覆盖") {
                    if let t = pendingTemplate { applyTemplateText(t) }
                }
            } message: { Text("输入框已有内容，应用此模板将覆盖原有文字。") }
            .alert("清空当前对话记录？", isPresented: $showClearConfirm) {
                Button("取消", role: .cancel) {}
                Button("清空", role: .destructive) { ai.clearConversation() }
            } message: { Text("不会删除已保存的曲线、豆子或历史萃取记录。") }
            .onAppear {
                ai.app = model
                ai.consumeQueuedPromptIfNeeded()
            }
            .sheet(isPresented: $localInboxOpen) {
                NavigationStack { ProposalInboxView() }
                    .environmentObject(model)
            }
        }
    }

    private var templateStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(OHAIPolicy.templates) { t in
                    Button { applyTemplate(t) } label: {
                        Text(t.label)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 11).padding(.vertical, 7)
                            .background(Theme.studioCard(scheme)).foregroundColor(Theme.studioInk(scheme))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Theme.studioBorder(scheme), lineWidth: 1))
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 12).padding(.vertical, 8)
        }
        .background(Theme.studioPage(scheme))
    }

    /// 常驻未配置 Key 提示条：不受 messages 是否为空影响，随时一键跳转填写 Key
    private var apiKeyBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "key.horizontal")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(Theme.studioInk(scheme))
            VStack(alignment: .leading, spacing: 2) {
                Text("尚未配置 \(model.settings.aiProviderShortTitle) 的 API Key")
                    .font(.caption.weight(.semibold)).foregroundColor(Theme.studioInk(scheme))
                    .lineLimit(1).minimumScaleFactor(0.85)
                Text("去设置选择服务商并填入 Key 后即可对话")
                    .font(.caption2).foregroundColor(Theme.studioMuted(scheme))
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            Button("去填写") {
                jumpToAISettings()
            }
            .font(.caption.weight(.semibold))
            .foregroundColor(Theme.studioOnPrimary(scheme))
            .padding(.horizontal, 13).frame(height: 30)
            .background(Theme.studioPrimary(scheme)).clipShape(Capsule())
            .buttonStyle(.plain)
            .accessibilityIdentifier("aiBannerGoFillKey")
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(Theme.studioCard(scheme))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.studioBorder(scheme), lineWidth: 1))
        .padding(.horizontal, 12).padding(.bottom, 4)
    }

    private func jumpToAISettings() {
        UserDefaults.standard.set(true, forKey: "opendata.pendingAISectionScroll")
        model.isAIChatPresented = false
        NotificationCenter.default.post(name: Notification.Name("opendata.openAISettings"), object: nil)
    }

    private var welcomePane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Theme.studioPrimary(scheme))
                        .frame(width: 52, height: 52)
                    Text("AI").font(.title3.bold()).foregroundColor(Theme.studioOnPrimary(scheme))
                }
                Text("我是你的咖啡师调参搭档")
                    .font(.title3.bold()).foregroundColor(Theme.studioInk(scheme))
                Text("可以帮你查看 DATA-S 实时状态与 A–D 预设、推荐曲线库中的曲线、复盘某一杯的采样曲线，或生成曲线、豆子入库、口味复盘草稿。\n\n重要边界：我不会替你保存曲线、修改豆仓或启动咖啡机。提案卡只会打开预填好的原生编辑器，由你亲自点保存确认。")
                    .font(.footnote).foregroundColor(Theme.studioMuted(scheme)).lineSpacing(4)

                Text("试试这些入口：")
                    .font(.subheadline.weight(.semibold)).foregroundColor(Theme.studioInk(scheme))
                ForEach(OHAIPolicy.templates) { t in
                    Button { applyTemplate(t) } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(t.label).font(.subheadline.weight(.semibold)).foregroundColor(Theme.studioInk(scheme))
                                Text(t.prompt).font(.caption).foregroundColor(Theme.studioMuted(scheme)).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.left").font(.caption).foregroundColor(Theme.studioMuted(scheme))
                        }
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.studioCard(scheme))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.studioBorder(scheme), lineWidth: 1))
                    }.buttonStyle(.plain)
                }
            }.padding(16)
        }
        .background(Theme.studioPage(scheme))
    }

    private var inputBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                PromptTextField(placeholder: "和 DATA.AI 说说豆子、口感或想调的效果…",
                                text: $input, pendingCursor: $pendingCursor,
                                isDark: scheme == .dark, onSubmit: sendCurrent)
                    .frame(maxWidth: .infinity).frame(height: 40)
                    .accessibilityIdentifier("aiChatPromptField")
                Button(action: sendCurrent) {
                    let isEmpty = input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ZStack {
                        Circle()
                            .fill(isEmpty ? Theme.studioBorder(scheme) : Theme.studioPrimary(scheme))
                            .frame(width: 32, height: 32)
                        Image(systemName: "arrow.up")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(isEmpty ? Theme.studioMuted(scheme) : Theme.studioOnPrimary(scheme))
                    }
                    .frame(width: 36, height: 36)
                }
                .buttonStyle(.plain)
                .disabled(ai.isSending || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.studioCard(scheme))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.studioBorder(scheme), lineWidth: 1))
            Text("对话内容仅在你主动提问时发送至所选 AI 服务商 · 工具调用最多 16 次/轮")
                .font(.caption2).foregroundColor(Theme.studioMuted(scheme))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.studioPage(scheme))
    }

    private func applyTemplate(_ t: AIPromptTemplate) {
        switch OHAIPolicy.applyAction(currentDraft: input, templateText: t.prompt) {
        case .noOp: return
        case .insertDirectly:
            applyTemplateText(t)
        case .confirmOverwrite:
            pendingTemplate = t
            showOverwriteAlert = true
        }
    }

    private func applyTemplateText(_ t: AIPromptTemplate) {
        input = t.prompt
        pendingCursor = min(OHAIPolicy.cursorIndex(templateText: t.prompt), t.prompt.count)
    }

    private func sendCurrent() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let text = input
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !ai.isSending else { return }
        input = ""
        Task { await ai.send(text) }
    }
}

private struct MessageBubble: View {
    var entry: AIChatEntry
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    private var accent: OHThemeKey { OHThemeKey.fromStored(model.settings.accentName) }

    var body: some View {
        if entry.role == "user" {
            HStack {
                Spacer(minLength: 40)
                VStack(alignment: .leading, spacing: 4) {
                    if let sid = entry.completionShotID {
                        Text("关联记录：\(String(sid.prefix(8)))").font(.caption2).foregroundStyle(.white.opacity(0.85))
                    }
                    Text(entry.text).font(.subheadline).foregroundStyle(.white)
                }
                .padding(12).background(accent.accent).clipShape(RoundedRectangle(cornerRadius: 16))
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text(entry.text).font(.subheadline).foregroundStyle(Theme.studioInk(scheme)).lineSpacing(3).textSelection(.enabled)
                if !entry.toolEvents.isEmpty {
                    FlowWrapChips(items: entry.toolEvents)
                }
                ForEach(entry.curveCards) { p in CurveChatCard(profile: p) }
                ForEach(entry.proposals) { prop in ProposalChatCard(proposal: prop) }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.studioCard(scheme)).clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.studioBorder(scheme), lineWidth: 1))
        }
    }
}

private struct FlowWrapChips: View {
    var items: [String]
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], alignment: .leading, spacing: 4) {
            ForEach(items, id: \.self) { t in
                HStack(spacing: 4) {
                    Image(systemName: "wrench.adjustable").font(.system(size: 9))
                    Text(t).font(.caption2)
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Theme.actionIdleBg(scheme)).foregroundColor(Theme.studioMuted(scheme)).clipShape(Capsule())
            }
        }
    }
}

private struct CurveChatCard: View {
    var profile: BrewProfile
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(profile.name).font(.subheadline.bold()).foregroundColor(Theme.studioInk(scheme))
                Spacer()
                Text("库中曲线").font(.caption2).foregroundColor(Theme.studioMuted(scheme))
            }
            StageSparkline(profile: profile, color: Theme.accent(model.settings.accentName), height: 32)
            Text("\(profile.brewTempC)°C · \(profile.finishKind == .weight ? "液重" : "水量") \(Int(profile.finishValue)) · \(profile.stages.count) 阶段")
                .font(.caption).foregroundColor(Theme.studioMuted(scheme))
            HStack(spacing: 10) {
                Button("在编辑器中打开") {
                    model.isAIChatPresented = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        model.editorLaunch = EditorLaunch(profile: profile, sourceProposalID: nil)
                    }
                }.font(.caption.bold()).buttonStyle(.bordered)
                Button("用于本杯") {
                    model.selectedProfileID = profile.id
                    model.isAIChatPresented = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        model.brewPrepProfile = profile
                    }
                }.font(.caption.bold()).buttonStyle(.borderedProminent).tint(Theme.accent(model.settings.accentName))
            }
            Text("推荐卡片不会自动下发机器；点「用于本杯」需经萃取准备确认才启动。")
                .font(.caption2).foregroundColor(Theme.studioMuted(scheme))
        }
        .padding(10).background(Theme.studioPage(scheme)).clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

private struct ProposalChatCard: View {
    var proposal: InboxProposal
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme

    private var liveInInbox: InboxProposal? { model.inboxProposals.first(where: { $0.id == proposal.id }) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("提案 · 待你原生确认").font(.caption2.bold()).foregroundStyle(Theme.accent(model.settings.accentName))
                Spacer()
                if liveInInbox == nil { Text("已离开收件箱").font(.caption2).foregroundColor(Theme.studioMuted(scheme)) }
            }
            Text(proposal.title).font(.subheadline.bold()).foregroundColor(Theme.studioInk(scheme))
            Text(proposal.summary).font(.caption).foregroundColor(Theme.studioMuted(scheme))
            if let p = proposal.profile {
                StageSparkline(profile: p, color: Theme.accent(model.settings.accentName), height: 30)
                Text("\(p.brewTempC)°C · \(Int(p.finishValue))\(p.finishKind == .weight ? "g" : "mL") · \(p.stages.count) 阶段")
                    .font(.caption2).foregroundColor(Theme.studioInk(scheme))
            }
            HStack(spacing: 10) {
                Button(action: openNative) {
                    Text(actionTitle).font(.caption.bold())
                }.buttonStyle(.borderedProminent).tint(Theme.accent(model.settings.accentName))

                if let live = liveInInbox {
                    Button("忽略") { model.dismissProposalFromInbox(live) }.font(.caption).foregroundColor(Theme.studioMuted(scheme))
                }
            }
            Text("不会自动保存，也不会发送机器指令；确认后才会预填原生表单。")
                .font(.caption2).foregroundColor(Theme.studioMuted(scheme))
        }
        .padding(10).background(Theme.studioPage(scheme)).clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var actionTitle: String {
        switch proposal.kind {
        case .curve: return "在编辑器中确认保存"
        case .beanEntry: return "打开入库草稿确认"
        case .brewReview: return "打开复盘草稿确认"
        }
    }

    private func openNative() {
        let target = liveInInbox ?? proposal
        model.isAIChatPresented = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            model.openProposalInNativeEditor(target)
        }
    }
}

struct PromptTextField: UIViewRepresentable {
    var placeholder: String
    @Binding var text: String
    @Binding var pendingCursor: Int?
    var isDark: Bool = false
    var onSubmit: () -> Void

    private var textUIColor: UIColor {
        isDark ? UIColor.white : UIColor(red: 0x0D / 255.0, green: 0x0D / 255.0, blue: 0x0F / 255.0, alpha: 1)
    }
    private var placeholderUIColor: UIColor {
        isDark
            ? UIColor(red: 0x9A / 255.0, green: 0x9A / 255.0, blue: 0xA0 / 255.0, alpha: 1)
            : UIColor(red: 0x66 / 255.0, green: 0x66 / 255.0, blue: 0x6B / 255.0, alpha: 1)
    }

    func makeUIView(context: Context) -> UITextField {
        let tf = UITextField()
        tf.placeholder = placeholder
        tf.font = UIFont.systemFont(ofSize: 15)
        tf.textColor = textUIColor
        tf.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: placeholderUIColor])
        tf.returnKeyType = .send
        tf.delegate = context.coordinator
        tf.backgroundColor = .clear
        return tf
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.parent = self
        if uiView.text != text { uiView.text = text }
        if uiView.textColor != textUIColor { uiView.textColor = textUIColor }
        uiView.attributedPlaceholder = NSAttributedString(string: placeholder, attributes: [.foregroundColor: placeholderUIColor])
        if let pos = pendingCursor {
            let safe = max(0, min(pos, uiView.text?.count ?? 0))
            if let start = uiView.position(from: uiView.beginningOfDocument, offset: safe) {
                uiView.selectedTextRange = uiView.textRange(from: start, to: start)
            }
            DispatchQueue.main.async { pendingCursor = nil }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 280, height: 40)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var parent: PromptTextField
        init(parent: PromptTextField) { self.parent = parent }
        func textFieldDidChangeSelection(_ textField: UITextField) {
            parent.text = textField.text ?? ""
        }
        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            parent.onSubmit()
            textField.resignFirstResponder()
            return true
        }
    }
}
