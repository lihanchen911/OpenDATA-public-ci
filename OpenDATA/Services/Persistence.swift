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
    var accentName: String = "teal"
    var appearanceMode: String = "system"
    var deepseekBaseURL: String = "https://api.deepseek.com"
    var deepseekModel: String = "deepseek-chat"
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

    init() {}

    enum CodingKeys: String, CodingKey {
        case isMockMode, autoReconnect, lastPeripheralID, weightSource, profileFormatOverride
        case accentName, appearanceMode, deepseekBaseURL, deepseekModel, autoReviewAfterShot
        case mcpPort, strictReadback, maxAutoPressure, brewTempTolerance, preDripCompensation
        case volumeCeilingMl, defaultAutonomyRaw, beanInput, favorites
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        isMockMode = try c.decodeIfPresent(Bool.self, forKey: .isMockMode) ?? d.isMockMode
        autoReconnect = try c.decodeIfPresent(Bool.self, forKey: .autoReconnect) ?? d.autoReconnect
        lastPeripheralID = try c.decodeIfPresent(String.self, forKey: .lastPeripheralID) ?? d.lastPeripheralID
        weightSource = try c.decodeIfPresent(WeightRegisterSource.self, forKey: .weightSource) ?? d.weightSource
        profileFormatOverride = try c.decodeIfPresent(String.self, forKey: .profileFormatOverride) ?? d.profileFormatOverride
        accentName = try c.decodeIfPresent(String.self, forKey: .accentName) ?? d.accentName
        appearanceMode = try c.decodeIfPresent(String.self, forKey: .appearanceMode) ?? d.appearanceMode
        deepseekBaseURL = try c.decodeIfPresent(String.self, forKey: .deepseekBaseURL) ?? d.deepseekBaseURL
        deepseekModel = try c.decodeIfPresent(String.self, forKey: .deepseekModel) ?? d.deepseekModel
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
    }
}
