// Tool names, scope model & safety semantics adapted from OpenHOYI
// OpenHoyiToolRegistry.kt, AiChatPolicy.kt, OpenMcpTools.kt (GPL-2.0), bound to Wendougee DATA-S.
import Foundation
import OpenDATACore

final class OHTurnBox {
    var readCurveIDs: Set<String> = []
}

enum OHToolSchemas {
    static let curveObject: [String: Any] = [
        "type": "object",
        "properties": [
            "name": ["type": "string", "description": "曲线名称"],
            "roastTag": ["type": "string", "description": "烘焙/风味标签，如 浅烘水洗、中深烘"],
            "brewTempC": ["type": "integer", "minimum": 85, "maximum": 100, "description": "目标萃取水温 °C（整数）"],
            "finishKind": ["type": "string", "enum": ["weight", "volume"], "description": "按液重 weight 或按泵水量 volume 结束"],
            "finishValue": ["type": "number", "description": "目标液重(g)或目标水量(mL)"],
            "notes": ["type": "string"],
            "stages": [
                "type": "array", "minItems": 1, "maxItems": 12,
                "description": "1–12 个原生定时阶段，压力优先与流量优先互斥；最后一段 waitAfter 写 0",
                "items": [
                    "type": "object",
                    "properties": [
                        "label": ["type": "string"],
                        "duration": ["type": "integer", "minimum": 1, "maximum": 120, "description": "泵运行秒数"],
                        "priority": ["type": "string", "enum": ["pressure", "flow"]],
                        "pressure": ["type": "number", "minimum": 0, "maximum": 12, "description": "压力优先时目标 bar；流量优先写 0"],
                        "flow": ["type": "number", "minimum": 0, "maximum": 10, "description": "流量优先时目标 ml/s；压力优先写 0"],
                        "waitAfter": ["type": "integer", "minimum": 0, "maximum": 60, "description": "本段后浸泡等待秒数（非末段）"]
                    ],
                    "required": ["duration", "priority", "pressure", "flow", "waitAfter"]
                ] as [String: Any]
            ] as [String: Any]
        ],
        "required": ["name", "brewTempC", "finishKind", "finishValue", "stages"]
    ]

    static func obj(_ properties: [String: Any], required: [String] = []) -> [String: Any] {
        var d: [String: Any] = ["type": "object", "properties": properties, "additionalProperties": false]
        if !required.isEmpty { d["required"] = required }
        return d
    }

    static let sInt: [String: Any] = ["type": "integer"]
    static let sStr: [String: Any] = ["type": "string"]
    static let sNum: [String: Any] = ["type": "number"]
    static let sBool: [String: Any] = ["type": "boolean"]

    static func strEnum(_ values: [String]) -> [String: Any] { ["type": "string", "enum": values] }

    // MARK: - HOYI.AI (DeepSeek function calling) descriptors — OpenHOYI tool names
    static func aiDescriptors() -> [[String: Any]] {
        var curveWrap = curveObject
        curveWrap["description"] = "完整的 DATA-S 曲线草稿 JSON"
        let list = curveWrap["properties"] as? [String: Any] ?? [:]
        _ = list

        let defs: [(String, String, [String: Any])] = [
            ("machine_context", "Read DATA-S live telemetry, target temperatures, boiler toggles, presets A-D, scale status and active prepared bean dose.", obj([:])),
            ("list_curves", "List saved DATA-S extraction curves (presets + user library). Use offset/limit pagination (page size max 10). Reading registers candidate curve IDs for present_curve_cards.", obj(["offset": sInt, "limit": sInt])),
            ("custom_curve_document", "Read the complete JSON document of one exact curve by its id (from list_curves).", obj(["id": sStr], required: ["id"])),
            ("extraction_history", "List saved shot summaries (page size max 10). Optionally filter by beanName. Returns exact shotId strings for extraction_samples.", obj(["offset": sInt, "limit": sInt, "beanName": sStr])),
            ("extraction_samples", "Get saved telemetry samples for an exact shotId. Never falls back to another shot if shotId is missing.", obj(["shotId": sStr, "maxPoints": sInt], required: ["shotId"])),
            ("bean_inventory", "List coffee bean batches in inventory (pinned first), remaining grams, rest days and flavor notes.", obj([:])),
            ("bean_detail", "Get full archive details of one bean batch by batchId.", obj(["batchId": sStr], required: ["batchId"])),
            ("present_curve_cards", "Present exact curve IDs already read via list_curves/custom_curve_document this turn as selectable curve cards in chat. Default to exactly 1 best-fit card unless user explicitly asks for more.", obj(["ids": ["type": "array", "items": ["type": "string"]]], required: ["ids"])),
            ("propose_custom_curve", "Create or replace a DATA-S custom curve proposal draft. NEVER saves, NEVER sends to machine: user must open the native editor and tap Save. Pass fields at top level (name, brewTempC, finishKind, finishValue, stages, roastTag, notes, reason).", obj(["name": sStr, "roastTag": sStr, "brewTempC": sInt, "finishKind": strEnum(["weight", "volume"]), "finishValue": sNum, "notes": sStr, "reason": sStr, "stages": curveObject["stages"] ?? [:]], required: ["name", "brewTempC", "finishKind", "finishValue", "stages"])),
            ("propose_bean_entry", "Prepare a bean inventory entry draft from user description or label info. NEVER saves automatically; opens prefilled native bean form on user confirm.", obj([
                "name": sStr, "roaster": sStr, "origin": sStr, "process": sStr, "variety": sStr, "roastLevel": sStr,
                "roastDateISO": sStr, "remainingGrams": sNum, "doseGrams": sNum, "restTargetDays": sInt, "flavorNotes": sStr
            ], required: ["name"])),
            ("propose_brew_review", "Draft a tasting note / review for an exact existing shotId. NEVER writes automatically; user confirms in native form.", obj([
                "shotId": sStr, "reviewText": sStr, "rating": sInt, "tasteTags": ["type": "array", "items": sStr] as [String: Any]
            ], required: ["shotId", "reviewText"]))
        ]
        return defs.map { name, desc, schema in
            ["type": "function", "function": ["name": name, "description": desc, "parameters": schema]] as [String: Any]
        }
    }

    // MARK: - Open MCP tools/list descriptors (OpenHoyiToolRegistry names + annotations + scopes)
    static func mcpDescriptors() -> [[String: Any]] {
        func entry(_ name: String, _ title: String, _ desc: String, _ schema: [String: Any], ro: Bool, destr: Bool = false) -> [String: Any] {
            [
                "name": name, "title": title, "description": desc, "inputSchema": schema,
                "annotations": [
                    "readOnlyHint": ro, "destructiveHint": destr, "idempotentHint": ro, "openWorldHint": false
                ] as [String: Any]
            ] as [String: Any]
        }
        let pageSchema = obj(["offset": sInt, "limit": sInt])
        let shotSchema = obj(["shotId": sStr], required: ["shotId"])
        let curveIdSchema = obj(["id": sStr], required: ["id"])
        let beanIdSchema = obj(["batchId": sStr], required: ["batchId"])

        return [
            entry("get_current_status", "Get Current Machine & Scale Status", "Read live DATA-S connection status, run status, sleepState and scale readings.", obj([:]), ro: true),
            entry("get_machine_context", "Get Machine Target Settings & Preset Slots", "Read target brew/steam temperatures, boiler heating flags and A-D preset bindings.", obj([:]), ro: true),
            entry("list_extraction_history", "List Extraction History", "List bounded shot history summaries (max 50).", pageSchema, ro: true),
            entry("get_extraction_samples", "Get Saved Extraction Samples", "Get saved telemetry samples for an exact shotId.", shotSchema, ro: true),
            entry("get_shot_ai_review", "Get Stored Shot AI Review", "Read the stored AI review text for an exact shotId.", shotSchema, ro: true),
            entry("list_recent_events", "List Recent OpenDATA Events", "Read recent sequenced business events (shot.completed, curve.saved, proposal.queued...).", obj(["limit": sInt]), ro: true),
            entry("propose_brew_review", "Propose Brew Review Draft (Requires App Confirmation)", "Queue a review/tasting note proposal in the App Pending Proposals inbox. Never writes automatically.", shotSchema, ro: false),
            entry("update_brew_review", "Update Brew Review Notes & Rating", "Directly update notes/rating/tasteTags of an existing shotId. Requires write:notes scope. Never sends machine commands.", shotSchema, ro: false, destr: true),
            entry("list_beans", "List Bean Inventory", "Read bean batches, remaining weight (g), roast rest days and prepared dose.", obj([:]), ro: true),
            entry("get_bean_detail", "Get Complete Bean Batch Detail", "Read complete bean batch fields by batchId.", beanIdSchema, ro: true),
            entry("list_bean_ledger", "List Bean Stock Ledger", "Read ADD/CONSUME/ADJUST bean stock ledger events.", pageSchema, ro: true),
            entry("propose_bean_entry", "Propose Bean Entry Draft (Requires App Confirmation)", "Queue a bean entry draft in the App Pending Proposals inbox. Never saves automatically.", obj(["name": sStr], required: ["name"]), ro: false),
            entry("upsert_bean_batch", "Create or Update Coffee Bean Batch", "Create or update a local bean batch. Requires write:beans scope. Never touches machine.", obj(["name": sStr], required: ["name"]), ro: false, destr: true),
            entry("adjust_bean_stock", "Adjust or Consume Bean Batch Stock", "Adjust stock by positive/negative deltaGrams. Requires write:beans scope.", beanIdSchema, ro: false, destr: true),
            entry("set_prepared_dose", "Set Active Prepared Bean Dose", "Set or clear active bean and dose for next brew. Requires write:beans scope.", beanIdSchema, ro: false),
            entry("list_curves", "List Espresso Curves", "Read bounded preset and user curves.", pageSchema, ro: true),
            entry("get_curve_document", "Get Complete Curve Document", "Read one exact curve document by UUID.", curveIdSchema, ro: true),
            entry("propose_custom_curve", "Propose Custom Curve Draft (Requires App Confirmation)", "Validate and queue a DATA-S custom curve proposal in Pending Proposals inbox. Never saves silently and NEVER sends commands to the coffee machine.", curveObject, ro: false),
            entry("save_custom_curve", "Save Custom Curve Directly to Local Draft Library", "Validate against safety policy and save to local user curve library ONLY. Never alters presets, never sends commands to machine. Requires write:curves scope.", curveObject, ro: false, destr: true),
            entry("get_proposal_status", "Get Proposal Confirmation Status", "Check whether an inbox proposal is still pending or already resolved/dismissed.", obj(["proposalId": sStr], required: ["proposalId"]), ro: true),
            entry("disconnect_device", "Disconnect Bluetooth Device Link", "Disconnect the Bluetooth link only (never stops/starts brew or changes heating). Requires disconnect scope enabled in Settings.", obj([:]), ro: false, destr: true)
        ]
    }
}
