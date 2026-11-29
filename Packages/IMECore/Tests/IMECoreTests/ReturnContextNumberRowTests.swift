import XCTest
@testable import IMECore

/// Return、情境改變、組字中的數字（Issue #7）。數字列選字（FR-U22）已移除（2026-11-29）。全部使用虛構資料。
final class ReturnContextNumberRowTests: XCTestCase {

    private let twelve = (1...12).map { "字\($0)" }

    private func composer(display: ComposingDisplay = .bar) -> Composer {
        Composer(source: DictionaryCandidateSource([
            "a": twelve,
            "ab": ["三"],
            "b": ["六", "七"],
        ], maxCodeLength: 5), display: display)
    }

    // MARK: - Return（FR-K12、TBD-17）

    func testReturnWhileComposingSendsRawLettersWithoutNewline() {
        var c = composer()
        c.handle(.key("a"))
        c.handle(.key("b"))
        XCTAssertEqual(c.handle(.returnKey), [.insert("ab")])
        XCTAssertEqual(c.state, .idle)
    }

    func testReturnKeepsTypedCase() {
        // 字根一律小寫；Return 送出的是組字區顯示的小寫字母
        var c = composer()
        c.handle(.key("A"))
        XCTAssertEqual(c.handle(.returnKey), [.insert("a")])
    }

    func testReturnWithInvalidCodeSendsRawLetters() {
        var c = composer()
        "azz".forEach { c.handle(.key($0)) }
        XCTAssertEqual(c.handle(.returnKey), [.insert("azz")])
    }

    func testReturnWhenIdleInsertsNewline() {
        var c = composer()
        XCTAssertEqual(c.handle(.returnKey), [.insert("\n")])
    }

    func testReturnInInlineModeReplacesMarkedText() {
        var c = composer(display: .inline)
        c.handle(.key("a"))
        XCTAssertEqual(c.handle(.returnKey), [.insert("a")], "insert 會取代 marked text")
    }

    // MARK: - 情境改變（FR-K14、TBD-18）

    func testContextChangeClearsWithoutSending() {
        var c = composer()
        c.handle(.key("a"))
        XCTAssertEqual(c.handle(.contextChanged), [])
        XCTAssertEqual(c.state, .idle)
        XCTAssertEqual(c.handle(.space), [.insert(" ")], "清除後空白是一般空白，不會送出舊字")
    }

    func testContextChangeWhenIdleDoesNothing() {
        var c = composer()
        XCTAssertEqual(c.handle(.contextChanged), [])
    }

    func testContextChangeInInlineModeRemovesMarkedText() {
        var c = composer(display: .inline)
        c.handle(.key("a"))
        XCTAssertEqual(c.handle(.contextChanged), [.clearMarked])
    }

    // MARK: - 組字中的數字（FR-K17）

    func testDigitWhenIdleInsertsDigit() {
        var c = composer()
        XCTAssertEqual(c.handle(.key("3")), [.insert("3")])
    }

    func testDigitWhileComposingSendsCodeAsEnglish() {
        var c = composer()
        c.handle(.key("a"))
        XCTAssertEqual(c.handle(.key("2")), [.insert("a2")], "數字不再選字，也不送第一候選")
        XCTAssertEqual(c.state, .idle)
    }

    func testInlineDigitReplacesMarkedCode() {
        var c = composer(display: .inline)
        c.handle(.key("a"))
        XCTAssertEqual(c.handle(.key("1")), [.insert("a1")], "insert 會取代 marked text")
    }
}
