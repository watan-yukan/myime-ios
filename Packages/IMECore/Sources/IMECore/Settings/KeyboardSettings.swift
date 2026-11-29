import Foundation

/// 鍵帽顯示：英文字母，或碼表的字根標籤（`%keyname`）。FR-A04。
public enum KeycapLabel: String, Codable, Equatable, Sendable {
    case letter
    case radical
}

public struct ClipboardSettings: Equatable, Sendable, Codable {
    public var enabled = true
    public var maxItems = 20
    public var maxDays = 7

    public init() {}

    private enum CodingKeys: String, CodingKey { case enabled, maxItems, maxDays }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ClipboardSettings()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        maxItems = try c.decodeIfPresent(Int.self, forKey: .maxItems) ?? d.maxItems
        maxDays = try c.decodeIfPresent(Int.self, forKey: .maxDays) ?? d.maxDays
    }
}

public struct ThemeSelection: Equatable, Sendable, Codable {
    public var id = "native"
    public var appearance = AppearanceSetting.system

    public init(id: String = "native", appearance: AppearanceSetting = .system) {
        self.id = id
        self.appearance = appearance
    }

    private enum CodingKeys: String, CodingKey { case id, appearance }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = ThemeSelection()
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? d.id
        appearance = try c.decodeIfPresent(AppearanceSetting.self, forKey: .appearance) ?? d.appearance
    }
}

public struct BackupSettings: Equatable, Sendable, Codable {
    public var enabled = true
    public var keep = 10

    public init() {}

    private enum CodingKeys: String, CodingKey { case enabled, keep }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = BackupSettings()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
        keep = try c.decodeIfPresent(Int.self, forKey: .keep) ?? d.keep
    }
}

/// 使用者設定（`settings.json`，docs/06_資料格式.md 3.1）。缺少的欄位一律使用預設值，舊檔仍可載入。
public struct KeyboardSettings: Equatable, Sendable, Codable {
    public static let currentSchemaVersion = 1

    public var schemaVersion = KeyboardSettings.currentSchemaVersion
    /// 按鍵音（`playInputClick`）。
    public var keySound = true
    /// 按鍵震動，需完整取用（FR-U14）。
    public var haptics = true
    /// 英文自動大寫（FR-U07）。
    public var autoCapitalize = true
    /// 雙空白句點（FR-U08）。
    public var doubleSpacePeriod = true
    /// 空白鍵上滑直輸英文（FR-E03、E04）。
    public var spaceSwipeUpEnglish = true
    /// 以上滑或英文選項送出英文後自動補空格（FR-E04）。
    public var spaceSwipeUpAppendSpace = false
    /// 送出的英文套用自動大寫（FR-E07）。
    public var autoCapitalizeEnglishSend = true
    /// 中文模式的半形符號轉全形（FR-K09）。
    public var fullWidthPunctuation = true
    /// 字母鍵上方小字的輸入方式（FR-U25）；nil 表示依裝置預設：iPhone 長按、iPad 下滑（比照原生）。
    public var secondaryInput: SecondaryInput?
    /// 長按輸入次選字要按住多久（FR-U25，預設「中」）。
    public var longPressSpeed = LongPressSpeed.medium
    /// 打的碼查不到字時，把一碼換成鄰近按鍵再查，候選列以淡色顯示（FR-K15）。
    public var fuzzyNeighborKeys = true
    /// 組字時停用組不出字的下一個字根鍵；開啟時空白鍵上滑切換中 / 英（FR-K16，預設關閉）。
    public var blockInvalidKeys = false
    /// 空白鍵移動游標的速度（FR-U04，預設「中」）。
    public var cursorSpeed = CursorSpeed.medium
    /// 鍵盤中間的送字預覽（FR-U29）：組字時顯示按空白會送出的字，按空白後放大淡出。欄位名稱沿用舊的 `commitFlash`。
    public var commitFlash = true
    public var keycapLabel = KeycapLabel.letter
    /// 組字顯示位置（FR-K13）。
    public var composingDisplay = ComposingDisplay.bar
    /// 候選列字數，0 表示依寬度自動。
    public var candidateCount = 0
    /// 記錄常用詞（FR-S05）。
    public var phraseLearning = true
    /// 內建詞庫聯想（FR-S02，預設開啟）。
    public var builtinLexicon = true
    /// 自訂字根排在碼表候選字前面（FR-K18，預設開啟）；關閉時接在後面。
    public var customCodesFirst = true
    public var clipboard = ClipboardSettings()
    public var theme = ThemeSelection()
    public var backup = BackupSettings()

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, keySound, haptics, autoCapitalize, doubleSpacePeriod
        case spaceSwipeUpEnglish, spaceSwipeUpAppendSpace, autoCapitalizeEnglishSend
        case fullWidthPunctuation, secondaryInput, longPressSpeed, fuzzyNeighborKeys, commitFlash, cursorSpeed, blockInvalidKeys, keycapLabel, composingDisplay, candidateCount
        case phraseLearning, builtinLexicon, customCodesFirst, clipboard, theme, backup
    }

    /// 舊版欄位，只在讀取時轉換。`numberRow`（數字列）已移除（2026-11-29），讀到會忽略。
    private enum LegacyKeys: String, CodingKey {
        case flickSecondary
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = KeyboardSettings()
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? d.schemaVersion
        keySound = try c.decodeIfPresent(Bool.self, forKey: .keySound) ?? d.keySound
        haptics = try c.decodeIfPresent(Bool.self, forKey: .haptics) ?? d.haptics
        autoCapitalize = try c.decodeIfPresent(Bool.self, forKey: .autoCapitalize) ?? d.autoCapitalize
        doubleSpacePeriod = try c.decodeIfPresent(Bool.self, forKey: .doubleSpacePeriod) ?? d.doubleSpacePeriod
        spaceSwipeUpEnglish = try c.decodeIfPresent(Bool.self, forKey: .spaceSwipeUpEnglish) ?? d.spaceSwipeUpEnglish
        spaceSwipeUpAppendSpace =
            try c.decodeIfPresent(Bool.self, forKey: .spaceSwipeUpAppendSpace) ?? d.spaceSwipeUpAppendSpace
        autoCapitalizeEnglishSend =
            try c.decodeIfPresent(Bool.self, forKey: .autoCapitalizeEnglishSend) ?? d.autoCapitalizeEnglishSend
        fullWidthPunctuation = try c.decodeIfPresent(Bool.self, forKey: .fullWidthPunctuation) ?? d.fullWidthPunctuation
        secondaryInput = try? c.decodeIfPresent(SecondaryInput.self, forKey: .secondaryInput)
        if secondaryInput == nil, let legacy = try? decoder.container(keyedBy: LegacyKeys.self),
           (try? legacy.decodeIfPresent(Bool.self, forKey: .flickSecondary)) == false {
            secondaryInput = .off  // 舊版「字母鍵下滑輸入」關閉 → 關閉；開啟則改用裝置預設
        }
        longPressSpeed = (try? c.decodeIfPresent(LongPressSpeed.self, forKey: .longPressSpeed)) ?? d.longPressSpeed
        fuzzyNeighborKeys = try c.decodeIfPresent(Bool.self, forKey: .fuzzyNeighborKeys) ?? d.fuzzyNeighborKeys
        commitFlash = try c.decodeIfPresent(Bool.self, forKey: .commitFlash) ?? d.commitFlash
        blockInvalidKeys = try c.decodeIfPresent(Bool.self, forKey: .blockInvalidKeys) ?? d.blockInvalidKeys
        cursorSpeed = (try? c.decodeIfPresent(CursorSpeed.self, forKey: .cursorSpeed)) ?? d.cursorSpeed
        keycapLabel = try c.decodeIfPresent(KeycapLabel.self, forKey: .keycapLabel) ?? d.keycapLabel
        composingDisplay = try c.decodeIfPresent(ComposingDisplay.self, forKey: .composingDisplay) ?? d.composingDisplay
        candidateCount = try c.decodeIfPresent(Int.self, forKey: .candidateCount) ?? d.candidateCount
        phraseLearning = try c.decodeIfPresent(Bool.self, forKey: .phraseLearning) ?? d.phraseLearning
        builtinLexicon = try c.decodeIfPresent(Bool.self, forKey: .builtinLexicon) ?? d.builtinLexicon
        customCodesFirst = try c.decodeIfPresent(Bool.self, forKey: .customCodesFirst) ?? d.customCodesFirst
        clipboard = try c.decodeIfPresent(ClipboardSettings.self, forKey: .clipboard) ?? d.clipboard
        theme = try c.decodeIfPresent(ThemeSelection.self, forKey: .theme) ?? d.theme
        backup = try c.decodeIfPresent(BackupSettings.self, forKey: .backup) ?? d.backup
    }
}

/// 設定檔的讀寫：載入時自動升級，壞檔或較新的檔案都不會被覆蓋（FR-D06）。
public struct SettingsStore {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    private var migrator: JSONMigrator {
        JSONMigrator(currentVersion: KeyboardSettings.currentSchemaVersion)
    }

    /// 讀取設定；`writable` 為 false 代表檔案比這版 App 新，App 只讀不寫以免洗掉新欄位。
    public func load() -> (settings: KeyboardSettings, writable: Bool) {
        let object: JSONObject
        let writable: Bool
        switch VersionedFile.load(from: url, migrator: migrator) {
        case .loaded(let value), .migrated(let value, _):
            object = value
            writable = true
        case .readOnlyNewer(let value, _):
            object = value
            writable = false
        case .missing, .migrationFailed, .corrupt:
            return (KeyboardSettings(), true)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let settings = try? JSONDecoder().decode(KeyboardSettings.self, from: data) else {
            return (KeyboardSettings(), writable)
        }
        return (settings, writable)
    }

    public func save(_ settings: KeyboardSettings) throws {
        let data = try JSONEncoder().encode(settings)
        guard let object = try JSONSerialization.jsonObject(with: data) as? JSONObject else { return }
        try VersionedFile.save(object, to: url)
    }
}

/// 空白鍵移動游標的速度（FR-U04）。
public enum CursorSpeed: String, Codable, Equatable, Sendable, CaseIterable {
    case fast, medium, slow

    /// 手指每移動多少 pt，游標走一個字。
    public var pointsPerStep: Double {
        switch self {
        case .fast: return 6
        case .medium: return 10
        case .slow: return 14
        }
    }

    /// 手指滑得快時最多加速幾倍（1 表示不加速）。
    public var maxAcceleration: Int {
        switch self {
        case .fast: return 3
        case .medium: return 2
        case .slow: return 1
        }
    }
}

/// 字母鍵上方小字（數字、符號）的輸入方式（FR-U25）。
public enum SecondaryInput: String, Codable, Equatable, Sendable, CaseIterable {
    /// 往下滑（iPad 原生的方式）。
    case flick
    /// 長按約 0.4 秒（快打時不會因手指滑動而誤判）。
    case longPress
    /// 不用，鍵帽不顯示小字。
    case off

    /// 沒設定過時的預設：iPhone 長按、iPad 下滑。
    public static func deviceDefault(isPad: Bool) -> SecondaryInput {
        isPad ? .flick : .longPress
    }
}

extension KeyboardSettings {
    /// 實際使用的次選字輸入方式。
    public func resolvedSecondaryInput(isPad: Bool) -> SecondaryInput {
        secondaryInput ?? SecondaryInput.deviceDefault(isPad: isPad)
    }
}

/// 長按輸入次選字的速度（FR-U25）。
public enum LongPressSpeed: String, Codable, Equatable, Sendable, CaseIterable {
    case fast, medium, slow

    /// 要按住多久（秒）才換成次選字。
    public var delay: Double {
        switch self {
        case .fast: return 0.25
        case .medium: return 0.3
        case .slow: return 0.4
        }
    }
}
