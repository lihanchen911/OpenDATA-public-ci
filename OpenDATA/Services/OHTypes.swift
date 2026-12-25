import Foundation
import OpenDATACore

/// Unified pending proposal inbox shared by HOYI.AI and Open MCP (OpenHOYI OpenMcpProposalInbox model).
/// Confirming NEVER silently saves or touches the machine; it opens a prefilled native form/editor.
struct InboxProposal: Identifiable, Codable, Hashable {
    enum Kind: String, Codable { case curve, brewReview, beanEntry }

    var id: UUID = UUID()
    var kind: Kind
    var title: String
    var summary: String
    var source: String          // "HOYI.AI" or "Open MCP · <client>"
    var createdAt: Date = Date()
    var profile: BrewProfile? = nil
    var bean: BeanBatch? = nil
    var shotID: UUID? = nil
    var reviewText: String = ""
    var reviewRating: Int = 0
    var reviewTags: [String] = []
}

struct EditorLaunch: Identifiable {
    var id: UUID = UUID()
    var profile: BrewProfile
    var sourceProposalID: UUID? = nil
}

struct ReviewDraftLaunch: Identifiable {
    var id: UUID = UUID()
    var shotID: UUID
    var initialText: String = ""
    var initialRating: Int = 0
    var initialTags: [String] = []
    var sourceProposalID: UUID? = nil
}

struct OHToolOutcome {
    var text: String
    var curveCards: [BrewProfile] = []
    var curveProposal: InboxProposal? = nil
    var beanProposal: InboxProposal? = nil
    var reviewProposal: InboxProposal? = nil
}
