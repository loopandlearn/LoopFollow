// LoopFollow
// ExportableSettings.swift

import Foundation
import HealthKit

// MARK: - Nightscout Settings Export

struct NightscoutSettingsExport: Codable {
    let version: String
    let url: String
    let token: String
    let units: String
    let glycemicMetricMode: String
    let glycemicOutputUnit: String
    let timeInRangeMode: String
    let lowLine: Double?
    let highLine: Double?
    let variabilityMetricMode: String

    enum CodingKeys: String, CodingKey {
        case version
        case url
        case token
        case units
        case glycemicMetricMode
        case glycemicOutputUnit
        case timeInRangeMode
        case lowLine
        case highLine
        case variabilityMetricMode
    }

    init(
        version: String,
        url: String,
        token: String,
        units: String,
        glycemicMetricMode: String,
        glycemicOutputUnit: String,
        timeInRangeMode: String,
        lowLine: Double?,
        highLine: Double?,
        variabilityMetricMode: String
    ) {
        self.version = version
        self.url = url
        self.token = token
        self.units = units
        self.glycemicMetricMode = glycemicMetricMode
        self.glycemicOutputUnit = glycemicOutputUnit
        self.timeInRangeMode = timeInRangeMode
        self.lowLine = lowLine
        self.highLine = highLine
        self.variabilityMetricMode = variabilityMetricMode
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(String.self, forKey: .version)
        url = try container.decode(String.self, forKey: .url)
        token = try container.decode(String.self, forKey: .token)
        units = try container.decodeIfPresent(String.self, forKey: .units) ?? GlucoseDisplayUnit.mgdL.rawValue
        glycemicMetricMode = try container.decodeIfPresent(String.self, forKey: .glycemicMetricMode) ?? GlycemicMetricMode.gmi.rawValue
        glycemicOutputUnit = try container.decodeIfPresent(String.self, forKey: .glycemicOutputUnit) ?? GlycemicOutputUnit.percent.rawValue
        timeInRangeMode = try container.decodeIfPresent(String.self, forKey: .timeInRangeMode) ?? TimeInRangeDisplayMode.tir.rawValue
        lowLine = try container.decodeIfPresent(Double.self, forKey: .lowLine)
        highLine = try container.decodeIfPresent(Double.self, forKey: .highLine)
        variabilityMetricMode = try container.decodeIfPresent(String.self, forKey: .variabilityMetricMode) ?? VariabilityMetricMode.stdDeviation.rawValue
    }

    static func fromCurrentStorage() -> NightscoutSettingsExport {
        let storage = Storage.shared
        let unitSettings = UnitSettingsStore.shared
        return NightscoutSettingsExport(
            version: AppVersionManager().version(),
            url: storage.url.value,
            token: storage.token.value,
            units: storage.units.value,
            glycemicMetricMode: unitSettings.glycemicMetricMode.rawValue,
            glycemicOutputUnit: unitSettings.glycemicOutputUnit.rawValue,
            timeInRangeMode: unitSettings.timeInRangeMode.rawValue,
            lowLine: storage.lowLine.value,
            highLine: storage.highLine.value,
            variabilityMetricMode: unitSettings.variabilityMetricMode.rawValue
        )
    }

    func applyToStorage() {
        let storage = Storage.shared
        storage.url.value = url
        storage.token.value = token
        storage.units.value = units

        if let glycemicMetricMode = GlycemicMetricMode(rawValue: glycemicMetricMode) {
            UnitSettingsStore.shared.glycemicMetricMode = glycemicMetricMode
        }
        if let glycemicOutputUnit = GlycemicOutputUnit(rawValue: glycemicOutputUnit) {
            UnitSettingsStore.shared.glycemicOutputUnit = glycemicOutputUnit
        }
        if let timeInRangeMode = TimeInRangeDisplayMode(rawValue: timeInRangeMode) {
            UnitSettingsStore.shared.timeInRangeMode = timeInRangeMode
        }
        if let lowLine = lowLine {
            storage.lowLine.value = lowLine
        }
        if let highLine = highLine {
            storage.highLine.value = highLine
        }
        if let variabilityMetricMode = VariabilityMetricMode(rawValue: variabilityMetricMode) {
            UnitSettingsStore.shared.variabilityMetricMode = variabilityMetricMode
        }
    }

    func encodeToJSON() -> String? {
        do {
            let data = try JSONEncoder().encode(self)
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    func hasValidSettings() -> Bool {
        return !url.isEmpty && !token.isEmpty
    }
}

// MARK: - Dexcom Settings Export

struct DexcomSettingsExport: Codable {
    let version: String
    let userName: String
    let password: String
    let server: String

    static func fromCurrentStorage() -> DexcomSettingsExport {
        let storage = Storage.shared
        return DexcomSettingsExport(
            version: AppVersionManager().version(),
            userName: storage.shareUserName.value,
            password: storage.sharePassword.value,
            server: storage.shareServer.value
        )
    }

    func applyToStorage() {
        let storage = Storage.shared
        storage.shareUserName.value = userName
        storage.sharePassword.value = password
        storage.shareServer.value = server
    }

    func encodeToJSON() -> String? {
        do {
            let data = try JSONEncoder().encode(self)
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    func hasValidSettings() -> Bool {
        return !userName.isEmpty && !password.isEmpty
    }
}

// MARK: - Alarm Settings Export

struct AlarmSettingsExport: Codable {
    let version: String
    let alarms: [Alarm]
    let alarmConfiguration: AlarmConfiguration

    static func fromCurrentStorage() -> AlarmSettingsExport {
        let storage = Storage.shared
        return AlarmSettingsExport(
            version: AppVersionManager().version(),
            alarms: storage.alarms.value,
            alarmConfiguration: storage.alarmConfiguration.value
        )
    }

    static func fromSelectedAlarms(_ selectedAlarms: [Alarm]) -> AlarmSettingsExport {
        let storage = Storage.shared
        return AlarmSettingsExport(
            version: AppVersionManager().version(),
            alarms: selectedAlarms,
            alarmConfiguration: storage.alarmConfiguration.value
        )
    }

    func applyToStorage() {
        let storage = Storage.shared
        // When importing, merge with existing alarms instead of replacing
        var existingAlarms = storage.alarms.value
        var updatedAlarms: [Alarm] = []

        // Keep existing alarms that aren't being imported
        for existingAlarm in existingAlarms {
            if !alarms.contains(where: { $0.id == existingAlarm.id }) {
                updatedAlarms.append(existingAlarm)
            }
        }

        // Add imported alarms
        updatedAlarms.append(contentsOf: alarms)

        storage.alarms.value = updatedAlarms
        storage.alarmConfiguration.value = alarmConfiguration
    }

    func encodeToJSON() -> String? {
        do {
            let data = try JSONEncoder().encode(self)
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    func hasValidSettings() -> Bool {
        return !alarms.isEmpty
    }
}

// MARK: - Alarm QR Code

/// The text of an alarm QR code: compact JSON, which every version with an import
/// reads, or the same JSON compressed when it is too long for a QR code.
struct AlarmQRCode {
    /// At correction level L, 2500 characters make a code of 165 modules a side.
    static let maxLength = 2500
    static let correctionLevel = "L"
    private static let compressedPrefix = "LFZ1:"

    let text: String

    var isCompressed: Bool {
        text.hasPrefix(Self.compressedPrefix)
    }

    var fits: Bool {
        text.utf8.count <= Self.maxLength
    }

    init?(_ export: AlarmSettingsExport) {
        let encoder = JSONEncoder()
        encoder.userInfo[.compactAlarms] = true
        guard let json = try? encoder.encode(export) else { return nil }
        if json.count <= Self.maxLength {
            text = String(decoding: json, as: UTF8.self)
        } else {
            guard let compressed = try? (json as NSData).compressed(using: .zlib) else { return nil }
            text = Self.compressedPrefix + compressed.base64EncodedString()
        }
    }

    /// The JSON of a scanned code. Text without the prefix is returned as it is.
    static func json(from scanned: String) -> Data? {
        guard scanned.hasPrefix(compressedPrefix) else { return scanned.data(using: .utf8) }
        guard let compressed = Data(base64Encoded: String(scanned.dropFirst(compressedPrefix.count))) else { return nil }
        return try? (compressed as NSData).decompressed(using: .zlib) as Data
    }
}

// MARK: - Remote Settings Export

struct RemoteSettingsExport: Codable {
    let version: String
    let remoteType: RemoteType
    let user: String
    let sharedSecret: String
    let remoteApnsKey: String
    let remoteKeyId: String
    let teamId: String?
    let maxBolus: Double
    let maxCarbs: Double
    let maxProtein: Double
    let maxFat: Double
    let mealWithBolus: Bool
    let mealWithFatProtein: Bool
    let productionEnvironment: Bool
    let loopAPNSQrCodeURL: String
    let loopLollipopAbsorptionMinutes: Int?
    let loopMaxFutureCarbHours: Int?
    let device: String

    /// The key fields carry the key that signs commands, so a phone of the same team
    /// gets LoopFollow's own key from them; without one, the remote key as stored.
    static func fromCurrentStorage() -> RemoteSettingsExport {
        let storage = Storage.shared
        let signing = RemoteSigningKey.resolve(
            lfTeamID: BuildDetails.default.teamID ?? "",
            remoteTeamID: storage.teamId.value ?? "",
            lfKey: (storage.lfApnsKey.value, storage.lfKeyId.value),
            remoteKey: (storage.remoteApnsKey.value, storage.remoteKeyId.value)
        )
        return RemoteSettingsExport(
            version: AppVersionManager().version(),
            remoteType: storage.remoteType.value,
            user: storage.user.value,
            sharedSecret: storage.sharedSecret.value,
            remoteApnsKey: signing.key.isEmpty ? storage.remoteApnsKey.value : signing.key,
            remoteKeyId: signing.key.isEmpty ? storage.remoteKeyId.value : signing.keyID,
            teamId: storage.teamId.value,
            maxBolus: storage.maxBolus.value.doubleValue(for: .internationalUnit()),
            maxCarbs: storage.maxCarbs.value.doubleValue(for: .gram()),
            maxProtein: storage.maxProtein.value.doubleValue(for: .gram()),
            maxFat: storage.maxFat.value.doubleValue(for: .gram()),
            mealWithBolus: storage.mealWithBolus.value,
            mealWithFatProtein: storage.mealWithFatProtein.value,
            productionEnvironment: storage.productionEnvironment.value,
            loopAPNSQrCodeURL: storage.loopAPNSQrCodeURL.value,
            loopLollipopAbsorptionMinutes: storage.loopLollipopAbsorptionMinutes.value,
            loopMaxFutureCarbHours: storage.loopMaxFutureCarbHours.value,
            device: storage.device.value
        )
    }

    func applyToStorage() {
        let storage = Storage.shared

        storage.remoteType.value = remoteType
        storage.user.value = user
        storage.sharedSecret.value = sharedSecret
        storage.remoteApnsKey.value = remoteApnsKey
        storage.remoteKeyId.value = remoteKeyId
        storage.teamId.value = teamId
        storage.adoptRemoteKeyAsLoopFollowKey()
        storage.maxBolus.value = HKQuantity(unit: .internationalUnit(), doubleValue: maxBolus)
        storage.maxCarbs.value = HKQuantity(unit: .gram(), doubleValue: maxCarbs)
        storage.maxProtein.value = HKQuantity(unit: .gram(), doubleValue: maxProtein)
        storage.maxFat.value = HKQuantity(unit: .gram(), doubleValue: maxFat)
        storage.mealWithBolus.value = mealWithBolus
        storage.mealWithFatProtein.value = mealWithFatProtein
        storage.productionEnvironment.value = productionEnvironment
        storage.loopAPNSQrCodeURL.value = loopAPNSQrCodeURL
        if let loopLollipopAbsorptionMinutes {
            storage.loopLollipopAbsorptionMinutes.value = loopLollipopAbsorptionMinutes
        }
        if let loopMaxFutureCarbHours {
            storage.loopMaxFutureCarbHours.value = loopMaxFutureCarbHours
        }

        // Set device temporarily from import (will be overridden by Nightscout connection)
        if !device.isEmpty {
            storage.device.value = device
        } else {
            // Fallback to automatic device type based on remote type
            switch remoteType {
            case .loopAPNS:
                storage.device.value = "Loop"
            case .trc:
                storage.device.value = "Trio"
            case .none:
                break
            }
        }
    }

    func encodeToJSON() -> String? {
        do {
            let data = try JSONEncoder().encode(self)
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    func hasValidSettings() -> Bool {
        switch remoteType {
        case .none:
            return true
        case .trc:
            return !user.isEmpty && !sharedSecret.isEmpty && !remoteApnsKey.isEmpty && !remoteKeyId.isEmpty
        case .loopAPNS:
            return !remoteKeyId.isEmpty && !remoteApnsKey.isEmpty && teamId != nil && !loopAPNSQrCodeURL.isEmpty
        }
    }

    /// Validates compatibility with current storage settings
    func validateCompatibilityWithCurrentStorage() -> (isCompatible: Bool, shouldPromptForURL: Bool, shouldPromptForToken: Bool, message: String) {
        let storage = Storage.shared
        var message = ""
        var shouldPromptForURL = false
        var shouldPromptForToken = false

        // Check if there are existing remote settings
        let currentRemoteType = storage.remoteType.value
        let currentUser = storage.user.value

        // If remote type is changing, warn user
        if currentRemoteType != .none && currentRemoteType != remoteType {
            message += "Remote type is changing from \(currentRemoteType.rawValue) to \(remoteType.rawValue). This may affect your remote commands.\n"
        }

        // If user is changing, warn user
        if !currentUser.isEmpty && currentUser != user {
            message += "Remote user is changing from '\(currentUser)' to '\(user)'. This may affect your remote commands.\n"
        }

        // For TRC and LoopAPNS, check if key details are changing
        if remoteType == .trc || remoteType == .loopAPNS {
            let currentKeyId = storage.remoteKeyId.value
            let currentApnsKey = storage.remoteApnsKey.value

            if !currentKeyId.isEmpty, currentKeyId != remoteKeyId {
                message += "APNS Key ID is changing. This may affect your remote commands.\n"
            }

            if !currentApnsKey.isEmpty, currentApnsKey != remoteApnsKey {
                message += "APNS Key is changing. This may affect your remote commands.\n"
            }
        }

        // For TRC, check shared secret
        if remoteType == .trc {
            let currentSharedSecret = storage.sharedSecret.value
            if !currentSharedSecret.isEmpty, currentSharedSecret != sharedSecret {
                message += "Shared secret is changing. This may affect your remote commands.\n"
            }
        }

        // For LoopAPNS, check team ID and QR code URL
        if remoteType == .loopAPNS {
            let currentTeamId = storage.teamId.value
            let currentQrCodeURL = storage.loopAPNSQrCodeURL.value

            if let teamId = teamId, let currentTeamId = currentTeamId, teamId != currentTeamId {
                message += "Team ID is changing. This may affect your remote commands.\n"
            }

            if !currentQrCodeURL.isEmpty, currentQrCodeURL != loopAPNSQrCodeURL {
                message += "Loop APNS QR Code URL is changing. This may affect your remote commands.\n"
            }
        }

        // If both have tokens but they don't match, show warning
        let hasCurrentToken = !storage.token.value.isEmpty
        if hasCurrentToken {
            message += "Note: This import does not include Nightscout token settings. Your current Nightscout token will be preserved.\n"
        }

        let isCompatible = !shouldPromptForURL && !shouldPromptForToken

        return (isCompatible, shouldPromptForURL, shouldPromptForToken, message)
    }
}

// MARK: - APNS Settings Export

struct APNSSettingsExport: Codable {
    let version: String
    let keyId: String
    let apnsKey: String
    /// The exporting LoopFollow's team; nil from versions that did not send it.
    let teamId: String?

    static func fromCurrentStorage() -> APNSSettingsExport {
        let storage = Storage.shared
        return APNSSettingsExport(
            version: AppVersionManager().version(),
            keyId: storage.lfKeyId.value,
            apnsKey: storage.lfApnsKey.value,
            teamId: BuildDetails.default.teamID
        )
    }

    /// The key belongs to this LoopFollow's team, or one of the teams is not known.
    var matchesThisBuild: Bool {
        !RemoteSigningKey.otherTeam(lfTeamID: BuildDetails.default.teamID ?? "", remoteTeamID: teamId ?? "")
    }

    func applyToStorage() {
        let storage = Storage.shared
        storage.lfKeyId.value = keyId

        let apnsService = LoopAPNSService()
        storage.lfApnsKey.value = apnsService.validateAndFixAPNSKey(apnsKey)
    }

    func encodeToJSON() -> String? {
        do {
            let data = try JSONEncoder().encode(self)
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    func hasValidSettings() -> Bool {
        APNsCredentialValidator.isFullyConfigured(keyId: keyId, apnsKey: apnsKey)
    }
}

// MARK: - Combined Settings Export

struct CombinedSettingsExport: Codable {
    let version: String
    let appVersion: String
    let nightscout: NightscoutSettingsExport?
    let dexcom: DexcomSettingsExport?
    let remote: RemoteSettingsExport?
    let alarms: AlarmSettingsExport?
    let apns: APNSSettingsExport?
    let exportType: String
    let timestamp: Date

    init(nightscout: NightscoutSettingsExport? = nil,
         dexcom: DexcomSettingsExport? = nil,
         remote: RemoteSettingsExport? = nil,
         alarms: AlarmSettingsExport? = nil,
         apns: APNSSettingsExport? = nil,
         exportType: String)
    {
        version = "1.0"
        appVersion = AppVersionManager().version()
        self.nightscout = nightscout
        self.dexcom = dexcom
        self.remote = remote
        self.alarms = alarms
        self.apns = apns
        self.exportType = exportType
        timestamp = Date()
    }

    func encodeToJSON() -> String? {
        do {
            let data = try JSONEncoder().encode(self)
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    static func decodeFromJSON(_ jsonString: String) -> CombinedSettingsExport? {
        guard let data = jsonString.data(using: .utf8) else { return nil }
        do {
            return try JSONDecoder().decode(CombinedSettingsExport.self, from: data)
        } catch {
            return nil
        }
    }
}
