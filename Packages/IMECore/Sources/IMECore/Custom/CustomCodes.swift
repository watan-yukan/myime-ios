import Foundation

/// 一筆自訂字根（FR-K18）：打 `code` 時，候選列多出 `text`。
public struct CustomCodeEntry: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var code: String
    public var text: String

    public var id: String { code + "\u{1F}" + text }

    public init(code: String, text: String) {
        self.code = code
        self.text = text
    }
}

/// 使用者自訂的字根表（FR-K18）：補充碼表沒有的字，或自訂常用詞的縮寫碼。
///
/// 和碼表分開存放（`custom_codes.json`），重新匯入碼表也不會不見；查字時由
/// `CompositeCandidateSource` 和碼表合在一起。同一個字根可以有多個字，依新增順序排列。
public struct CustomCodeTable: Equatable, Sendable {
    /// 字根最長幾碼（可以當縮寫，例如 `addr`）。
    public static let maxCodeLength = 10
    /// 字詞最長幾個字（地址、常用句也放得下）。
    public static let maxTextLength = 50
    /// 字根可用的字元：英文字母，以及多數嘸蝦米碼表本身就當字根的 `,` `.`。
    public static let allowedCodeCharacters = Set("abcdefghijklmnopqrstuvwxyz,.")

    public enum ValidationError: Error, Equatable {
        case emptyCode
        case codeTooLong
        case invalidCodeCharacter(Character)
        case emptyText
        case textTooLong
        case duplicate
    }

    /// 依新增順序。
    public private(set) var entries: [CustomCodeEntry]
    private var byCode: [String: [String]]

    public init(entries: [CustomCodeEntry] = []) {
        self.entries = []
        self.byCode = [:]
        for entry in entries { try? add(code: entry.code, text: entry.text) }
    }

    public static func == (lhs: CustomCodeTable, rhs: CustomCodeTable) -> Bool {
        lhs.entries == rhs.entries
    }

    // MARK: - 查詢

    public var isEmpty: Bool { entries.isEmpty }

    public func candidates(for code: String) -> [String] {
        byCode[code] ?? []
    }

    public func hasCode(withPrefix prefix: String) -> Bool {
        byCode.keys.contains { $0.hasPrefix(prefix) }
    }

    /// 最長的自訂字根長度。
    public var longestCode: Int {
        byCode.keys.map(\.count).max() ?? 0
    }

    /// 自訂字根用到的非字母字元（併入可組字的按鍵）。
    public var extraCodeKeys: Set<Character> {
        Set(byCode.keys.flatMap { $0.filter { !$0.isLetter } })
    }

    // MARK: - 驗證與編輯

    /// 字根一律小寫、去掉前後空白。
    public static func normalize(code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public static func normalize(text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 驗證已正規化的字根與字詞。
    public func validate(code: String, text: String, ignoring existing: CustomCodeEntry? = nil) throws {
        guard !code.isEmpty else { throw ValidationError.emptyCode }
        guard code.count <= Self.maxCodeLength else { throw ValidationError.codeTooLong }
        if let bad = code.first(where: { !Self.allowedCodeCharacters.contains($0) }) {
            throw ValidationError.invalidCodeCharacter(bad)
        }
        guard !text.isEmpty else { throw ValidationError.emptyText }
        guard text.count <= Self.maxTextLength else { throw ValidationError.textTooLong }
        let entry = CustomCodeEntry(code: code, text: text)
        if entry != existing, entries.contains(entry) { throw ValidationError.duplicate }
    }

    /// 新增一筆（字根與字詞會先正規化）。
    @discardableResult
    public mutating func add(code rawCode: String, text rawText: String) throws -> CustomCodeEntry {
        let code = Self.normalize(code: rawCode)
        let text = Self.normalize(text: rawText)
        try validate(code: code, text: text)
        let entry = CustomCodeEntry(code: code, text: text)
        entries.append(entry)
        byCode[code, default: []].append(text)
        return entry
    }

    /// 修改一筆；保留原本在清單中的位置。
    public mutating func update(_ old: CustomCodeEntry, code rawCode: String, text rawText: String) throws {
        guard let index = entries.firstIndex(of: old) else { return }
        let code = Self.normalize(code: rawCode)
        let text = Self.normalize(text: rawText)
        try validate(code: code, text: text, ignoring: old)
        entries[index] = CustomCodeEntry(code: code, text: text)
        rebuildIndex()
    }

    public mutating func remove(_ entry: CustomCodeEntry) {
        entries.removeAll { $0 == entry }
        rebuildIndex()
    }

    private mutating func rebuildIndex() {
        byCode = [:]
        for entry in entries { byCode[entry.code, default: []].append(entry.text) }
    }

    // MARK: - 文字檔匯入匯出

    /// 匯入結果：新增幾筆、略過幾行（格式不對、不合規則或重複）。
    public struct ImportSummary: Equatable, Sendable {
        public var added: Int
        public var skipped: Int
    }

    /// 匯入文字檔：每行「字根 <Tab 或空白> 字詞」；空行與 `#` 開頭的行忽略。
    /// 一行有問題只略過那一行。
    @discardableResult
    public mutating func importText(_ content: String) -> ImportSummary {
        var summary = ImportSummary(added: 0, skipped: 0)
        for rawLine in content.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let separator = line.firstIndex(where: { $0 == "\t" || $0 == " " }) else {
                summary.skipped += 1
                continue
            }
            let code = String(line[..<separator])
            let text = String(line[line.index(after: separator)...])
            if (try? add(code: code, text: text)) != nil {
                summary.added += 1
            } else {
                summary.skipped += 1
            }
        }
        return summary
    }

    /// 匯出成文字檔（與匯入格式相同）。
    public func exportText() -> String {
        var lines = ["# MyIME 自訂字根：每行「字根<Tab>字詞」"]
        lines += entries.map { "\($0.code)\t\($0.text)" }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// 碼表＋自訂字根合在一起的候選來源（FR-K18）。
///
/// `customFirst` 為 true 時自訂的字排在碼表候選前面（按空白直接送出），否則接在後面；
/// 兩邊有同一個字時只留排在前面的那個。
public struct CompositeCandidateSource: CandidateSource {
    public let base: any CandidateSource
    public let custom: CustomCodeTable
    public let customFirst: Bool

    public init(base: any CandidateSource, custom: CustomCodeTable, customFirst: Bool = true) {
        self.base = base
        self.custom = custom
        self.customFirst = customFirst
    }

    public func candidates(for code: String) -> [String] {
        let mine = custom.candidates(for: code)
        guard !mine.isEmpty else { return base.candidates(for: code) }
        let ordered = customFirst ? mine + base.candidates(for: code) : base.candidates(for: code) + mine
        var seen = Set<String>()
        return ordered.filter { seen.insert($0).inserted }
    }

    public func hasCode(withPrefix prefix: String) -> Bool {
        custom.hasCode(withPrefix: prefix) || base.hasCode(withPrefix: prefix)
    }

    public var maxCodeLength: Int {
        max(base.maxCodeLength, custom.longestCode)
    }

    public var extraCodeKeys: Set<Character> {
        base.extraCodeKeys.union(custom.extraCodeKeys)
    }
}

/// `custom_codes.json` 的讀寫（docs/06_資料格式.md）：壞檔與較新的檔案都不會被覆蓋。
public struct CustomCodeFileStore {
    public static let currentSchemaVersion = 1

    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    private struct File: Codable {
        var schemaVersion: Int
        var items: [CustomCodeEntry]
    }

    /// `writable` 為 false 代表檔案比這版 App 新，只讀不寫。
    public func load() -> (table: CustomCodeTable, writable: Bool) {
        let object: JSONObject
        let writable: Bool
        switch VersionedFile.load(from: url, migrator: JSONMigrator(currentVersion: Self.currentSchemaVersion)) {
        case .loaded(let value), .migrated(let value, _):
            object = value
            writable = true
        case .readOnlyNewer(let value, _):
            object = value
            writable = false
        case .missing, .migrationFailed, .corrupt:
            return (CustomCodeTable(), true)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let file = try? JSONDecoder().decode(File.self, from: data) else {
            return (CustomCodeTable(), writable)
        }
        return (CustomCodeTable(entries: file.items), writable)
    }

    public func save(_ table: CustomCodeTable) throws {
        let data = try JSONEncoder().encode(File(schemaVersion: Self.currentSchemaVersion, items: table.entries))
        guard let object = try JSONSerialization.jsonObject(with: data) as? JSONObject else { return }
        try VersionedFile.save(object, to: url)
    }
}
