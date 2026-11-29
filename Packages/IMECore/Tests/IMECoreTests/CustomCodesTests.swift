import XCTest
@testable import IMECore

/// 自訂字根（FR-K18）。全部使用虛構資料。
final class CustomCodesTests: XCTestCase {

    private let table = DictionaryCandidateSource([
        "a": ["一", "二"],
        "ab": ["三"],
    ], maxCodeLength: 5)

    // MARK: - 編輯與驗證

    func testAddNormalizesAndKeepsOrder() throws {
        var custom = CustomCodeTable()
        try custom.add(code: " AB ", text: " 甲 ")
        try custom.add(code: "ab", text: "乙")
        XCTAssertEqual(custom.candidates(for: "ab"), ["甲", "乙"], "字根轉小寫、去空白，依新增順序")
        XCTAssertTrue(custom.hasCode(withPrefix: "a"))
        XCTAssertFalse(custom.hasCode(withPrefix: "z"))
    }

    func testValidationRules() {
        var custom = CustomCodeTable()
        XCTAssertThrowsError(try custom.add(code: "", text: "甲")) { XCTAssertEqual($0 as? CustomCodeTable.ValidationError, .emptyCode) }
        XCTAssertThrowsError(try custom.add(code: "abcdefghijk", text: "甲")) {
            XCTAssertEqual($0 as? CustomCodeTable.ValidationError, .codeTooLong)
        }
        XCTAssertThrowsError(try custom.add(code: "a1", text: "甲")) {
            XCTAssertEqual($0 as? CustomCodeTable.ValidationError, .invalidCodeCharacter("1"))
        }
        XCTAssertThrowsError(try custom.add(code: "a", text: " ")) { XCTAssertEqual($0 as? CustomCodeTable.ValidationError, .emptyText) }
        XCTAssertThrowsError(try custom.add(code: "a", text: String(repeating: "字", count: 51))) {
            XCTAssertEqual($0 as? CustomCodeTable.ValidationError, .textTooLong)
        }
        XCTAssertNoThrow(try custom.add(code: "x,.", text: "符號字根可以用 , ."))
        XCTAssertThrowsError(try custom.add(code: "x,.", text: "符號字根可以用 , .")) {
            XCTAssertEqual($0 as? CustomCodeTable.ValidationError, .duplicate)
        }
    }

    func testUpdateKeepsPositionAndRemove() throws {
        var custom = CustomCodeTable()
        let first = try custom.add(code: "aa", text: "甲")
        try custom.add(code: "bb", text: "乙")
        try custom.update(first, code: "cc", text: "丙")
        XCTAssertEqual(custom.entries.map(\.text), ["丙", "乙"])
        XCTAssertEqual(custom.candidates(for: "cc"), ["丙"])
        XCTAssertTrue(custom.candidates(for: "aa").isEmpty)
        custom.remove(CustomCodeEntry(code: "bb", text: "乙"))
        XCTAssertEqual(custom.entries.count, 1)
    }

    // MARK: - 和碼表合併

    func testCompositeOrderFollowsSetting() throws {
        var custom = CustomCodeTable()
        try custom.add(code: "a", text: "甲")
        try custom.add(code: "a", text: "二")  // 和碼表重複
        let first = CompositeCandidateSource(base: table, custom: custom, customFirst: true)
        XCTAssertEqual(first.candidates(for: "a"), ["甲", "二", "一"], "自訂在前，重複的只留前面那個")
        let after = CompositeCandidateSource(base: table, custom: custom, customFirst: false)
        XCTAssertEqual(after.candidates(for: "a"), ["一", "二", "甲"])
        XCTAssertEqual(first.candidates(for: "ab"), ["三"], "沒有自訂的字根照碼表")
    }

    func testCompositeExtendsCodesAndLength() throws {
        var custom = CustomCodeTable()
        try custom.add(code: "addrhome", text: "台北市某路一段一號")
        let source = CompositeCandidateSource(base: table, custom: custom)
        XCTAssertEqual(source.maxCodeLength, 8, "自訂字根可以比碼表長")
        XCTAssertTrue(source.hasCode(withPrefix: "addr"))
        var composer = Composer(source: source)
        "addrhome".forEach { composer.handle(.key($0)) }
        XCTAssertEqual(composer.handle(.space), [.insert("台北市某路一段一號")])
    }

    func testCustomCodesWorkWithoutTable() throws {
        var custom = CustomCodeTable()
        try custom.add(code: "xyz", text: "堃")
        let source = CompositeCandidateSource(base: DictionaryCandidateSource([:]), custom: custom)
        var composer = Composer(source: source)
        "xyz".forEach { composer.handle(.key($0)) }
        XCTAssertEqual(composer.state.candidates, ["堃"])
    }

    // MARK: - 文字檔與存檔

    func testImportAndExportText() {
        var custom = CustomCodeTable()
        let summary = custom.importText("""
            # 註解
            xyz\t堃
            addr 台北市 某路

            1bad\t不合規則
            沒有分隔
            xyz\t堃
            """)
        XCTAssertEqual(summary, .init(added: 2, skipped: 3))
        XCTAssertEqual(custom.candidates(for: "addr"), ["台北市 某路"], "第一個空白之後全部是字詞")

        var again = CustomCodeTable()
        again.importText(custom.exportText())
        XCTAssertEqual(again, custom, "匯出再匯入內容相同")
    }

    func testFileStoreRoundTripAndMissingFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("custom-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = CustomCodeFileStore(url: url)
        XCTAssertTrue(store.load().table.isEmpty)
        var custom = CustomCodeTable()
        try custom.add(code: "xyz", text: "堃")
        try store.save(custom)
        let loaded = store.load()
        XCTAssertEqual(loaded.table, custom)
        XCTAssertTrue(loaded.writable)
    }

    func testSettingDefaultAndBackupRoundTrip() throws {
        XCTAssertTrue(KeyboardSettings().customCodesFirst, "預設自訂的字排前面")
        let entries = [CustomCodeEntry(code: "xyz", text: "堃")]
        let file = BackupFile(
            appVersion: "1.0", createdAt: Date(timeIntervalSince1970: 0), settings: KeyboardSettings(),
            phrases: [], customCodes: entries)
        let restored = try BackupCodec.restore(from: BackupCodec.encode(file))
        XCTAssertEqual(restored.customCodes, entries)

        let old = #"{ "app": "MyIME", "schemaVersion": 1, "appVersion": "1.0", "phrases": [] }"#
        XCTAssertNil(try BackupCodec.restore(from: Data(old.utf8)).customCodes, "舊備份沒有自訂字根：不動目前的")
    }
}
