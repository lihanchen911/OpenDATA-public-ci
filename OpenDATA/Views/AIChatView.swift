// HOYI.AI chat experience adapted from OpenHOYI AiChatActivity.kt, AiChatPolicy.kt,
// AiPromptTemplates.kt (GPL-2.0). Proposals only open native editors; never auto-save or run hardware.
import SwiftUI
import OpenDATACore
import UIKit

struct AIChatView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var ai: AIAssistant
    @Environment(\.dismiss) private var dismiss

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

                if ai.messages.isEmpty {
                    welcomePane
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(ai.messages) { m in MessageBubble(entry: m).id(m.id) }
                            }.padding(12)
                        }
                        .onChange(of: ai.messages.count) { _ in
                            if let last = ai.messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                        }
                    }
                }

                if ai.isSending {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.8)
                        Text(ai.statusNote.isEmpty ? "AI 正在思考…" : ai.statusNote).font(.caption).foregroundStyle(Theme.muted)
                        Spacer()
                    }.padding(.horizontal, 14).padding(.vertical, 4)
                }

                inputBar
            }
            .background(Color(hex: 0xF2F2EF))
            .navigationTitle("DATA.AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "chevron.down").font(.headline) }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button { localInboxOpen = true } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "tray.full")
                            if !model.inboxProposals.isEmpty {
                                Circle().fill(Theme.stopRed).frame(width: 8, height: 8).offset(x: 2, y: -2)
                            }
                        }
                    }
                    .accessibilityLabel("待确认提案收件箱")
                    Button { showClearConfirm = true } label: { Image(systemName: "trash") }.disabled(ai.messages.isEmpty)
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
            .sheet(isPresented: $localInboxOpen) { NavigationStack { ProposalInboxView() } }
        }
    }

    private var templateStrip: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(OHAIPolicy.templates) { t in
                        Button { applyTemplate(t) } label: {
                            Text(t.label).font(.caption.weight(.medium))
                                .padding(.horizontal, 11).padding(.vertical, 7)
                                .background(Color.white).foregroundStyle(Theme.ink).clipShape(Capsule())
                                .overlay(Capsule().stroke(Theme.border, lineWidth: 1))
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
        .background(Color(hex: 0xF2F2EF))
    }

    private var welcomePane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 20).fill(accent.accent).frame(width: 64, height: 64)
                    Text("AI").font(.title.bold()).foregroundStyle(.white)
                }
                Text("我是你的咖啡师调参搭档").font(.title2.bold())
                Text("可以帮你查看 DATA-S 实时状态与 A–D 预设、推荐曲线库中的曲线、复盘某一杯的采样曲线，或生成曲线、豆子入库、口味复盘草稿。\n\n重要边界：我不会替你保存曲线、修改豆仓或启动咖啡机。提案卡只会打开预填好的原生编辑器，由你亲自点保存确认。")
                    .font(.subheadline).foregroundStyle(Theme.muted).lineSpacing(4)

                if !ai.hasAPIKey {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "key.horizontal")
                            Text("尚未配置 AI 服务商 Key").font(.subheadline.bold())
                        }
                        Text("支持 DeepSeek、豆包、Kimi、智谱、通义、Claude、OpenAI、Gemini、硅基流动及自定义接口，填入 Key 即可开始对话。")
                            .font(.caption).foregroundStyle(Theme.muted).lineSpacing(3)
                        Button {
                            UserDefaults.standard.set(true, forKey: "opendata.pendingAISectionScroll")
                            model.isAIChatPresented = false
                            NotificationCenter.default.post(name: Notification.Name("opendata.openAISettings"), object: nil)
                        } label: {
                            HStack(spacing: 6) {
                                Text("去选择服务商并填写 Key")
                                Image(systemName: "arrow.right")
                            }
                            .font(.caption.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(height: 34)
                            .background(accent.accent).clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }.cardStyle()
                }

                Text("试试这些入口：").font(.subheadline.bold())
                ForEach(OHAIPolicy.templates) { t in
                    Button { applyTemplate(t) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(t.label).font(.subheadline.bold()).foregroundStyle(Theme.ink)
                                Text(t.prompt).font(.caption).foregroundStyle(Theme.muted).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.left").font(.caption).foregroundStyle(accent.accent)
                        }.cardStyle()
                    }.buttonStyle(.plain)
                }
            }.padding(16)
        }
    }

    private var inputBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                PromptTextField(placeholder: "和 DATA.AI 说说豆子、口感或想调的效果…", text: $input, pendingCursor: $pendingCursor, onSubmit: sendCurrent)
                    .frame(minHeight: 40)
                Button(action: sendCurrent) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 32)).foregroundStyle(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Theme.muted : accent.accent)
                }
                .buttonStyle(.plain)
                .disabled(ai.isSending || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(8).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.border, lineWidth: 1))
            Text("对话内容仅在你主动提问时发送至所选 AI 服务商 · 工具调用最多 16 次/轮").font(.caption2).foregroundStyle(Theme.muted)
        }.padding(.horizontal, 12).padding(.vertical, 8).background(Color(hex: 0xF2F2EF))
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
        let text = input
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !ai.isSending else { return }
        input = ""
        Task { await ai.send(text) }
    }
}

private struct MessageBubble: View {
    var entry: AIChatEntry
    @EnvironmentObject private var model: AppModel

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
                Text(entry.text).font(.subheadline).foregroundStyle(Theme.ink).lineSpacing(3).textSelection(.enabled)
                if !entry.toolEvents.isEmpty {
                    FlowWrapChips(items: entry.toolEvents)
                }
                ForEach(entry.curveCards) { p in CurveChatCard(profile: p) }
                ForEach(entry.proposals) { prop in ProposalChatCard(proposal: prop) }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.border, lineWidth: 1))
        }
    }
}

private struct FlowWrapChips: View {
    var items: [String]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], alignment: .leading, spacing: 4) {
            ForEach(items, id: \.self) { t in
                HStack(spacing: 4) {
                    Image(systemName: "wrench.adjustable").font(.system(size: 9))
                    Text(t).font(.caption2)
                }
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Theme.softCard).foregroundStyle(Theme.muted).clipShape(Capsule())
            }
        }
    }
}

private struct CurveChatCard: View {
    var profile: BrewProfile
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(profile.name).font(.subheadline.bold())
                Spacer()
                Text("库中曲线").font(.caption2).foregroundStyle(Theme.muted)
            }
            StageSparkline(profile: profile, color: Theme.accent(model.settings.accentName), height: 32)
            Text("\(profile.brewTempC)°C · \(profile.finishKind == .weight ? "液重" : "水量") \(Int(profile.finishValue)) · \(profile.stages.count) 阶段")
                .font(.caption).foregroundStyle(Theme.muted)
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
                .font(.caption2).foregroundStyle(Theme.muted)
        }
        .padding(10).background(Theme.softCard).clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

private struct ProposalChatCard: View {
    var proposal: InboxProposal
    @EnvironmentObject private var model: AppModel

    private var liveInInbox: InboxProposal? { model.inboxProposals.first(where: { $0.id == proposal.id }) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("提案 · 待你原生确认").font(.caption2.bold()).foregroundStyle(Theme.accent(model.settings.accentName))
                Spacer()
                if liveInInbox == nil { Text("已离开收件箱").font(.caption2).foregroundStyle(Theme.muted) }
            }
            Text(proposal.title).font(.subheadline.bold())
            Text(proposal.summary).font(.caption).foregroundStyle(Theme.muted)
            if let p = proposal.profile {
                StageSparkline(profile: p, color: Theme.accent(model.settings.accentName), height: 30)
                Text("\(p.brewTempC)°C · \(Int(p.finishValue))\(p.finishKind == .weight ? "g" : "mL") · \(p.stages.count) 阶段").font(.caption2)
            }
            HStack(spacing: 10) {
                Button(action: openNative) {
                    Text(actionTitle).font(.caption.bold())
                }.buttonStyle(.borderedProminent).tint(Theme.accent(model.settings.accentName))

                if let live = liveInInbox {
                    Button("忽略") { model.dismissProposalFromInbox(live) }.font(.caption).foregroundStyle(Theme.muted)
                }
            }
            Text("不会自动保存，也不会发送机器指令；确认后才会预填原生表单。")
                .font(.caption2).foregroundStyle(Theme.muted)
        }
        .padding(10).background(Theme.selectedSoft.opacity(0.55)).clipShape(RoundedRectangle(cornerRadius: 12))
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
    var onSubmit: () -> Void

    func makeUIView(context: Context) -> UITextField {
        let tf = UITextField()
        tf.placeholder = placeholder
        tf.font = UIFont.systemFont(ofSize: 15)
        tf.returnKeyType = .send
        tf.delegate = context.coordinator
        tf.backgroundColor = .clear
        return tf
    }

    func updateUIView(_ uiView: UITextField, context: Context) {
        context.coordinator.parent = self
        if uiView.text != text { uiView.text = text }
        if let pos = pendingCursor {
            let safe = max(0, min(pos, uiView.text?.count ?? 0))
            if let start = uiView.position(from: uiView.beginningOfDocument, offset: safe) {
                uiView.selectedTextRange = uiView.textRange(from: start, to: start)
            }
            DispatchQueue.main.async { pendingCursor = nil }
        }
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
            return true
        }
    }
}
