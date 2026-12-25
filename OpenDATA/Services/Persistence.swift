import Foundation
import Security
import OpenDATACore

enum KeychainStore {
    private static let service = "io.opendata.mobile.secrets"

    static func read(_ account: String) -> String? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    static func save(_ value: String, account: String) -> Bool {
        let data = Data(value.utf8)
        let base: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData] = data
        add[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    static func delete(_ account: String) {
        let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
        SecItemDelete(query as CFDictionary)
    }
}

enum LocalStore {
    private static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
    }

    static func load<T: Decodable>(_ type: T.Type, file: String, default defaultValue: T) -> T {
        let url = documents.appendingPathComponent(file)
        guard let data = try? Data(contentsOf: url) else { return defaultValue }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(type, from: data)) ?? defaultValue
    }

    static func save<T: Encodable>(_ value: T, file: String) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(value) else { return }
        let url = documents.appendingPathComponent(file)
        try? data.write(to: url, options: .atomic)
    }

    static func writeTemp(_ data: Data, filename: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("OpenDATAExports", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safeName = filename.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "-")
        let url = dir.appendingPathComponent(safeName)
        try data.write(to: url, options: .atomic)
        return url
    }
}

struct AppSettings: Codable {
    var isMockMode: Bool = false
    var autoReconnect: Bool = true
    var lastPeripheralID: String = ""
    var weightSource: WeightRegisterSource = .automatic
    var profileFormatOverride: String = "auto"
    var accentName: String = "classic"
    var appearanceMode: String = "system"
    var deepseekBaseURL: String = "https://api.deepseek.com"
    var deepseekModel: String = "deepseek-chat"
    var aiProviderID: String = "deepseek"
    var aiEndpoints: [String: AIEndpointConfig] = [:]
    var autoReviewAfterShot: Bool = false
    var mcpPort: Int = 18765
    var strictReadback: Bool = true
    var maxAutoPressure: Double = 10.5
    var brewTempTolerance: Double = 2.5
    var preDripCompensation: Double = 0.4
    var volumeCeilingMl: Double = 160
    var defaultAutonomyRaw: Int = 2
    var beanInput: BeanProfileInput = BeanProfileInput()
    var favorites: [String] = []

    // OpenHOYI-aligned navigation & A-D presets & MCP scopes
    var showBeansInNav: Bool = true
    var showScaleInNav: Bool = true
    var showGrinderInNav: Bool = true
    var presetSlots: [String] = BrewProfile.presets.prefix(4).map { $0.id.uuidString }
    var recentProfileIDs: [String] = []
    var preparedDoseG: Double = 18
    var activeBeanIDString: String = ""
    var mcpAllowPropose: Bool = true
    var mcpAllowWriteCurves: Bool = false
    var mcpAllowWriteBeans: Bool = false
    var mcpAllowWriteNotes: Bool = false
    var mcpAllowDisconnect: Bool = false

    init() {}

    var aiPreset: AIProviderPreset { AIProviderCatalog.preset(for: aiProviderID) }
    var aiProviderShortTitle: String { aiPreset.shortTitle }

    private var activeAIEndpoint: AIEndpointConfig {
        aiEndpoints[aiProviderID] ?? AIEndpointConfig.fromPreset(aiPreset)
    }

    var aiBaseURL: String {
        get { activeAIEndpoint.baseURL }
        set {
            var ep = activeAIEndpoint
            ep.baseURL = newValue
            aiEndpoints[aiProviderID] = ep
        }
    }

    var aiModel: String {
        get { activeAIEndpoint.model }
        set {
            var ep = activeAIEndpoint
            ep.model = newValue
            aiEndpoints[aiProviderID] = ep
        }
    }

    var aiProtocolKind: String {
        get { activeAIEndpoint.protocolKind }
        set {
            var ep = activeAIEndpoint
            ep.protocolKind = newValue
            aiEndpoints[aiProviderID] = ep
        }
    }

    enum CodingKeys: String, CodingKey {
        case isMockMode, autoReconnect, lastPeripheralID, weightSource, profileFormatOverride
        case accentName, appearanceMode, deepseekBaseURL, deepseekModel, aiProviderID, aiEndpoints, autoReviewAfterShot
        case mcpPort, strictReadback, maxAutoPressure, brewTempTolerance, preDripCompensation
        case volumeCeilingMl, defaultAutonomyRaw, beanInput, favorites
        case showBeansInNav, showScaleInNav, showGrinderInNav, presetSlots, recentProfileIDs, preparedDoseG, activeBeanIDString
        case mcpAllowPropose, mcpAllowWriteCurves, mcpAllowWriteBeans, mcpAllowWriteNotes, mcpAllowDisconnect
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        isMockMode = try c.decodeIfPresent(Bool.self, forKey: .isMockMode) ?? d.isMockMode
        autoReconnect = try c.decodeIfPresent(Bool.self, forKey: .autoReconnect) ?? d.autoReconnect
        lastPeripheralID = try c.decodeIfPresent(String.self, forKey: .lastPeripheralID) ?? d.lastPeripheralID
        weightSource = try c.decodeIfPresent(WeightRegisterSource.self, forKey: .weightSource) ?? d.weightSource
        profileFormatOverride = try c.decodeIfPresent(String.self, forKey: .profileFormatOverride) ?? d.profileFormatOverride
        let rawAccent = try c.decodeIfPresent(String.self, forKey: .accentName) ?? d.accentName
        accentName = OHThemeKey.fromStored(rawAccent).rawValue
        appearanceMode = try c.decodeIfPresent(String.self, forKey: .appearanceMode) ?? d.appearanceMode
        deepseekBaseURL = try c.decodeIfPresent(String.self, forKey: .deepseekBaseURL) ?? d.deepseekBaseURL
        deepseekModel = try c.decodeIfPresent(String.self, forKey: .deepseekModel) ?? d.deepseekModel
        let rawProviderID = try c.decodeIfPresent(String.self, forKey: .aiProviderID) ?? d.aiProviderID
        aiProviderID = AIProviderCatalog.isValidProviderID(rawProviderID) ? rawProviderID : AIProviderCatalog.defaultProviderID
        var loadedAIEndpoints = try c.decodeIfPresent([String: AIEndpointConfig].self, forKey: .aiEndpoints) ?? [:]
        if loadedAIEndpoints["deepseek"] == nil {
            loadedAIEndpoints["deepseek"] = AIEndpointConfig(baseURL: deepseekBaseURL, model: deepseekModel, protocolKind: "openai")
        }
        aiEndpoints = loadedAIEndpoints
        autoReviewAfterShot = try c.decodeIfPresent(Bool.self, forKey: .autoReviewAfterShot) ?? d.autoReviewAfterShot
        mcpPort = try c.decodeIfPresent(Int.self, forKey: .mcpPort) ?? d.mcpPort
        strictReadback = try c.decodeIfPresent(Bool.self, forKey: .strictReadback) ?? d.strictReadback
        maxAutoPressure = try c.decodeIfPresent(Double.self, forKey: .maxAutoPressure) ?? d.maxAutoPressure
        brewTempTolerance = try c.decodeIfPresent(Double.self, forKey: .brewTempTolerance) ?? d.brewTempTolerance
        preDripCompensation = try c.decodeIfPresent(Double.self, forKey: .preDripCompensation) ?? d.preDripCompensation
        volumeCeilingMl = try c.decodeIfPresent(Double.self, forKey: .volumeCeilingMl) ?? d.volumeCeilingMl
        defaultAutonomyRaw = try c.decodeIfPresent(Int.self, forKey: .defaultAutonomyRaw) ?? d.defaultAutonomyRaw
        beanInput = try c.decodeIfPresent(BeanProfileInput.self, forKey: .beanInput) ?? d.beanInput
        favorites = try c.decodeIfPresent([String].self, forKey: .favorites) ?? d.favorites
        showBeansInNav = try c.decodeIfPresent(Bool.self, forKey: .showBeansInNav) ?? d.showBeansInNav
        showScaleInNav = try c.decodeIfPresent(Bool.self, forKey: .showScaleInNav) ?? d.showScaleInNav
        showGrinderInNav = try c.decodeIfPresent(Bool.self, forKey: .showGrinderInNav) ?? d.showGrinderInNav
        let loadedSlots = try c.decodeIfPresent([String].self, forKey: .presetSlots) ?? d.presetSlots
        presetSlots = Array((loadedSlots + Array(repeating: "empty", count: 4)).prefix(4))
        recentProfileIDs = try c.decodeIfPresent([String].self, forKey: .recentProfileIDs) ?? d.recentProfileIDs
        preparedDoseG = try c.decodeIfPresent(Double.self, forKey: .preparedDoseG) ?? d.preparedDoseG
        activeBeanIDString = try c.decodeIfPresent(String.self, forKey: .activeBeanIDString) ?? d.activeBeanIDString
        mcpAllowPropose = try c.decodeIfPresent(Bool.self, forKey: .mcpAllowPropose) ?? d.mcpAllowPropose
        mcpAllowWriteCurves = try c.decodeIfPresent(Bool.self, forKey: .mcpAllowWriteCurves) ?? d.mcpAllowWriteCurves
        mcpAllowWriteBeans = try c.decodeIfPresent(Bool.self, forKey: .mcpAllowWriteBeans) ?? d.mcpAllowWriteBeans
        mcpAllowWriteNotes = try c.decodeIfPresent(Bool.self, forKey: .mcpAllowWriteNotes) ?? d.mcpAllowWriteNotes
        mcpAllowDisconnect = try c.decodeIfPresent(Bool.self, forKey: .mcpAllowDisconnect) ?? d.mcpAllowDisconnect
    }
}
