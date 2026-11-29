import Foundation

/// 嘸蝦米組字狀態機（Issue #4、#6、#7，FR-K02~K14、U22）。
///
/// 純邏輯：輸入 `InputEvent`，更新 `state` 並回傳要對輸入框做的 `OutputAction`，
/// 不接觸 UIKit，所有行為都能單元測試。
///
/// 中英混打（#8）：候選列英文選項、Shift 直輸大寫、空白上滑、超過碼長不判錯碼。
public struct Composer {
    /// 組字內容最長保留的字母數（超過碼長仍保留，供送出英文，FR-E05）。
    public static let maxBufferLength = 32

    public private(set) var state: ComposerState = .idle
    /// 最近一次 `handle` 送出的候選字（送出英文字母時為 nil）；每次 `handle` 開始時清除。
    /// 空白鍵送字的放大淡出提示用（FR-U29）。
    public private(set) var lastCommittedCandidate: String?
    public var display: ComposingDisplay
    /// 目前輸入模式（FR-K08），以 `.toggleInputMode` 切換。
    public private(set) var mode: InputMode = .chinese
    /// 中文模式下，非字根的半形符號轉成全形（FR-K09）。
    public var fullWidthPunctuation = true
    /// 停用組不出字的下一個字根鍵（FR-K16，預設關閉）：按了不動作。
    public var blockInvalidKeys = false
    /// 鄰鍵容錯（FR-K15，預設開啟）。
    public var fuzzyNeighborKeys = true
    /// 空白鍵上滑直輸英文（FR-E03）；關閉時 `.swipeUpSpace` 不動作（FR-E04，預設開啟）。
    public var spaceSwipeUpEnglish = true
    /// 以英文選項或空白上滑送出英文後，自動補一個空格（FR-E04，預設關閉）。
    public var appendSpaceAfterEnglish = false
    /// 送出英文時把第一個字母轉大寫（由 UI 依 `AutoCapitalization` 判斷後設定，FR-E07）。
    public var capitalizeEnglishSend = false
    /// 雙空白句點（FR-U08，預設開啟）。需要 `textBeforeCursor` 才能判斷。
    public var doubleSpacePeriod = true
    /// 游標前的文字；鍵盤每次事件前以 `documentContextBeforeInput` 更新。
    public var textBeforeCursor: String?

    private let source: any CandidateSource
    private let codeKeys: Set<Character>

    public init(source: any CandidateSource, display: ComposingDisplay = .bar) {
        self.source = source
        self.display = display
        self.codeKeys = Set("abcdefghijklmnopqrstuvwxyz").union(source.extraCodeKeys)
    }

    /// 處理一個事件，回傳要對輸入框執行的動作（依序執行）。
    @discardableResult
    public mutating func handle(_ event: InputEvent) -> [OutputAction] {
        lastCommittedCandidate = nil
        if mode == .english, event != .toggleInputMode {
            return handleEnglish(event)
        }
        switch event {
        case .toggleInputMode:
            // 切換前先送出組字中的內容，避免字根殘留
            let output = commitForPassthrough()
            mode = mode == .chinese ? .english : .chinese
            return output
        case .key(let character):
            return handleKey(character)
        case .shiftedKey(let character):
            // Shift + 字母：直輸大寫，不進入組字（FR-E02）。組字中時當成在打英文，
            // 字根（英文，依設定自動大寫）接上大寫字母一起送出，例如 ab + C → abC（FR-K17）
            let upper = String(character).uppercased()
            return state.isComposing ? commit(englishCode + upper) : [.insert(upper)]
        case .space:
            return handleSpace()
        case .backspace:
            return handleBackspace()
        case .selectCandidate(let index):
            let all = state.allCandidates  // 含容錯候選
            guard state.isComposing, all.indices.contains(index) else { return [] }
            return commit(all[index])
        case .returnKey:
            // 組字中按 Return 送出原始字母，不換行（FR-K12、TBD-17）
            guard state.isComposing else { return [.insert("\n")] }
            return commit(state.code)
        case .swipeUpSpace:
            guard spaceSwipeUpEnglish else { return [] }
            guard state.isComposing else { return [.insert(" ")] }
            return sendEnglish()
        case .selectEnglishOption:
            guard state.isComposing else { return [] }
            return sendEnglish()
        case .clearComposition:
            // 候選列清除鍵：丟掉字根，不送出（FR-U30）
            guard state.isComposing else { return [] }
            state = .idle
            return display == .inline ? [.clearMarked] : []
        case .contextChanged:
            // 游標移動或切換欄位：清除組字，不送出（FR-K14）
            guard state.isComposing else { return [] }
            state = .idle
            return display == .inline ? [.clearMarked] : []
        }
    }

    // MARK: - 事件處理

    /// 英文模式：按鍵直接輸出，不組字（FR-K08）。
    private mutating func handleEnglish(_ event: InputEvent) -> [OutputAction] {
        switch event {
        case .key(let character): return [.insert(String(character))]
        case .shiftedKey(let character): return [.insert(String(character).uppercased())]
        case .space: return idleSpace(mode: .english)
        case .swipeUpSpace: return [.insert(" ")]
        case .returnKey: return [.insert("\n")]
        case .backspace: return [.deleteBackward]
        case .selectCandidate, .selectEnglishOption, .contextChanged, .toggleInputMode, .clearComposition: return []
        }
    }

    /// 組字內容當英文時的文字：依設定套用自動大寫（FR-E07）。
    private var englishCode: String {
        var text = state.code
        if capitalizeEnglishSend, let first = text.first {
            text = first.uppercased() + text.dropFirst()
        }
        return text
    }

    /// 把組字內容當英文送出（FR-E01、E03、E04、E07）。
    private mutating func sendEnglish() -> [OutputAction] {
        var text = englishCode
        if appendSpaceAfterEnglish { text += " " }
        return commit(text)
    }

    private mutating func handleKey(_ character: Character) -> [OutputAction] {
        let key = character.lowercased().first ?? character
        guard codeKeys.contains(key) else {
            if state.isComposing {
                // 組字中遇到數字或符號：當成在打英文，送出字根（英文，依設定自動大寫）＋半形符號，不補空格（FR-K17）
                return commit(englishCode + String(character))
            }
            // 沒在組字：直接輸入；中文模式符號轉全形（FR-K09）
            let text = fullWidthPunctuation ? Punctuation.convert(character) : String(character)
            return [.insert(text)]
        }
        guard state.code.count < Self.maxBufferLength else { return [] }
        guard !isBlocked(key) else { return [] }  // FR-K16
        update(code: state.code + String(key))
        return markedAction()
    }

    /// 組字中，這個字根鍵接下去是否組不出任何字（FR-K16）；設定關閉、英文模式或沒在組字時都是 false。
    public func isBlocked(_ character: Character) -> Bool {
        let key = character.lowercased().first ?? character
        guard blockInvalidKeys, mode == .chinese, state.isComposing, codeKeys.contains(key) else { return false }
        return !source.hasCode(withPrefix: state.code + String(key))
    }

    /// 沒在組字時的空白：依雙空白句點規則決定輸出（FR-U08）。
    private func idleSpace(mode: InputMode) -> [OutputAction] {
        guard doubleSpacePeriod else { return [.insert(" ")] }
        switch DoubleSpace.result(textBeforeCursor: textBeforeCursor, mode: mode) {
        case .insertSpace:
            return [.insert(" ")]
        case .replace(let deleteCount, let text):
            return Array(repeating: OutputAction.deleteBackward, count: deleteCount) + [.insert(text)]
        }
    }

    private mutating func handleSpace() -> [OutputAction] {
        guard state.isComposing else { return idleSpace(mode: .chinese) }
        guard let first = state.candidates.first else {
            // 沒有候選（錯碼、尚未打完、超過碼長）：把字根當英文送出（FR-K07，2026-11-18 改）
            return sendEnglish()
        }
        return commit(first)
    }

    private mutating func handleBackspace() -> [OutputAction] {
        guard state.isComposing else { return [.deleteBackward] }
        let shorter = String(state.code.dropLast())
        if shorter.isEmpty {
            state = .idle
            return display == .inline ? [.setMarked("")] : []
        }
        update(code: shorter)
        return markedAction()
    }

    // MARK: - 共用

    private mutating func update(code: String) {
        let candidates = source.candidates(for: code)
        let status: ComposerState.Status
        if !candidates.isEmpty {
            status = .matched
        } else if code.count > source.maxCodeLength {
            status = .overLength
        } else if source.hasCode(withPrefix: code) {
            status = .incomplete
        } else {
            status = .invalid
        }
        // 查不到字時才容錯（FR-K15）：2 碼以上、未超過碼長；超過碼長多半是在打英文
        var fuzzy: [String] = []
        if fuzzyNeighborKeys, candidates.isEmpty, code.count >= 2, status != .overLength {
            fuzzy = NeighborKeys.candidates(for: code, source: source)
        }
        state = ComposerState(code: code, candidates: candidates, status: status, fuzzyCandidates: fuzzy)
    }

    private mutating func commit(_ text: String) -> [OutputAction] {
        lastCommittedCandidate = state.candidates.contains(text) ? text : nil
        state = .idle
        return [.insert(text)]
    }

    /// 遇到非字根輸入時，先把組字內容送出：有候選送第一候選，否則送原始字母。
    private mutating func commitForPassthrough() -> [OutputAction] {
        guard state.isComposing else { return [] }
        return commit(state.candidates.first ?? state.code)
    }

    private func markedAction() -> [OutputAction] {
        display == .inline ? [.setMarked(state.code)] : []
    }
}
