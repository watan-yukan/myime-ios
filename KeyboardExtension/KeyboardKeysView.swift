import UIKit
import IMECore

/// 按鍵區：依版面引擎排列按鍵，並處理所有觸控與手勢。
///
/// - 多指快打、縫隙 / 邊緣歸屬最近鍵：交給 `TouchTracker`（IMECore，已有自動測試）
/// - 按下放大預覽（FR-U03）、空白鍵滑動 / 長按移動游標（FR-U04）、
///   ⌫ 長按連續刪除（FR-U09）、長按字母出替代字元（FR-U06）、下滑輸入小字（FR-U25）：在這裡依每根手指各自處理
final class KeyboardKeysView: UIView {

    // MARK: - 回呼

    /// 一個鍵確定按下；第二個參數代表因多指快打而提早送出。
    var onTap: ((LayoutKey, Bool) -> Void)?
    /// 手指按下一個鍵（觸覺回饋與按鍵音用）。
    var onKeyDown: ((LayoutKey) -> Void)?
    /// 下滑輸入上方小字（FR-U25）；和 `onTap` 分開，因為不解除單次 Shift。
    var onSecondary: ((String) -> Void)?
    var onBackspaceRepeat: ((Int) -> Void)?
    /// 觸控板模式：游標往右（正）或往左（負）移動幾個字元。
    var onTrackpadMove: ((Int) -> Void)?
    /// 空白鍵往上滑（FR-K16：停用鍵開啟時切換中 / 英）；`spaceSwipeUpEnabled` 為 false 時不偵測。
    var onSpaceSwipeUp: (() -> Void)?
    var spaceSwipeUpEnabled = false
    var onAlternateSelected: ((String) -> Void)?
    /// 下滑輸入跨過門檻（觸覺回饋用，FR-U25）。
    var onSecondaryArmed: (() -> Void)?
    var contentProvider: (LayoutKey) -> KeyContent = { _ in KeyContent() }
    var alternatesProvider: (LayoutKey) -> [String] = { _ in [] }
    /// 排版完成後通知（控制器用來把地球鍵按鈕對齊到版面中的地球鍵）。
    var onLayout: (() -> Void)?

    /// 版面中地球鍵的位置；沒有地球鍵（iPhone）時為 nil。
    var globeFrame: CGRect? {
        pageFrames.frames.first { $0.key.type == .globe }?.rect
    }

    /// 放大預覽可往上超出按鍵區的高度（候選列的高度）。
    var previewHeadroom: CGFloat = 44
    var showsPreview = true
    /// 字母鍵上方小字的輸入方式（FR-U25）：下滑、長按或關閉。
    /// 不是「下滑」時，在字母鍵上左右滑動就能移動游標（整個鍵盤都是觸控板，FR-U31）。
    var secondaryMode = SecondaryInput.flick

    private var flickEnabled: Bool { secondaryMode == .flick }
    private var keyboardTrackpadEnabled: Bool { secondaryMode != .flick }

    // MARK: - 版面狀態

    private(set) var pageFrames = PageFrames(frames: [], size: .zero, unit: 0)
    private var page: LayoutPage?
    private var metrics = OrientationMetrics(sideMargin: 6.5, keyGap: 6, rowGap: 11, keyHeight: 45)
    private var isLandscape = false
    private var needsRebuild = true
    private var caps: [KeyID: KeyCapView] = [:]
    private var palette: ThemePalette?
    private var themeMetrics = ThemeMetrics.standard

    private var tracker = TouchTracker(hitTester: KeyHitTester(frames: []))
    private var touchIDs: [ObjectIdentifier: Int] = [:]
    private var nextTouchID = 1
    private var locations: [Int: CGPoint] = [:]
    /// 每根手指按下的位置（手指滑到別的鍵時，判斷移動游標仍以這裡起算）。
    private var touchStarts: [Int: CGPoint] = [:]
    private var gestures: [Int: Gesture] = [:]
    private(set) var isTrackpadActive = false

    private let previewView = UIView()
    private let previewLabel = UILabel()
    /// 下滑輸入時，放大預覽裡從上方滑下來的小字（FR-U25）。
    private let previewSecondaryLabel = UILabel()

    private let longPressDelay: TimeInterval = 0.45
    /// 長按輸入次選字要按住多久（FR-U25）；依設定的長按速度調整（快 0.25／中 0.3／慢 0.4 秒）。
    var secondaryLongPressDelay: TimeInterval = 0.3
    /// 字母鍵上左右滑動超過這個距離（以手指按下的位置起算、橫向為主）就變成移動游標（FR-U31）。
    /// 比一個鍵寬略大：小幅滑到隔壁鍵仍是「改按隔壁鍵」。
    private let keyDragDistance: CGFloat = 36
    /// 長按次選字選單：手指移動超過這個距離才開始換選項。
    private let popupSelectSlop: CGFloat = 10
    private let backspaceDelay: TimeInterval = 0.4
    private let backspaceInterval: TimeInterval = 0.08
    /// 空白鍵上橫向移動超過這個距離就直接進入移動游標模式（不用長按）。
    private let spaceDragDistance: CGFloat = 10
    /// 空白鍵往上滑超過這個距離（且以垂直為主）算上滑。
    private let spaceSwipeUpDistance: CGFloat = 25
    /// 觸控板模式每移動多少 pt 游標走一個字（再依手指速度加速）；依設定的游標速度調整。
    var trackpadStep: CGFloat = 10
    /// 手指滑得快時最多加速幾倍（1 表示不加速）。
    var trackpadMaxAcceleration = 2

    // MARK: - 初始化

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear

        previewView.isHidden = true
        previewView.isUserInteractionEnabled = false
        previewView.layer.cornerRadius = 10
        previewView.layer.shadowOffset = CGSize(width: 0, height: 1)
        previewView.layer.shadowRadius = 3
        previewLabel.textAlignment = .center
        previewLabel.font = UIFont.systemFont(ofSize: 40)
        previewView.addSubview(previewLabel)
        previewSecondaryLabel.textAlignment = .center
        previewSecondaryLabel.font = UIFont.systemFont(ofSize: 40)
        previewSecondaryLabel.isHidden = true
        previewView.addSubview(previewSecondaryLabel)
        addSubview(previewView)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - 設定

    func configure(page: LayoutPage, metrics: OrientationMetrics, landscape: Bool) {
        self.page = page
        self.metrics = metrics
        self.isLandscape = landscape
        needsRebuild = true
        setNeedsLayout()
    }

    func applyTheme(palette: ThemePalette, metrics: ThemeMetrics) {
        self.palette = palette
        self.themeMetrics = metrics
        for cap in caps.values { cap.apply(palette: palette, metrics: metrics) }
        previewView.backgroundColor = palette[.popupBackground].uiColor
        previewView.layer.shadowColor = UIColor.black.cgColor
        previewView.layer.shadowOpacity = 0.25
        previewLabel.textColor = palette[.popupText].uiColor
        previewSecondaryLabel.textColor = palette[.popupText].uiColor
    }

    /// 狀態改變（Shift、中英模式、頁面）後更新鍵帽文字。
    func refreshContent() {
        for frame in pageFrames.frames {
            caps[frame.id]?.set(content: contentProvider(frame.key))
        }
    }

    /// 依寬度算出按鍵區需要的高度（控制器用來設定鍵盤總高度）。
    func requiredHeight(for page: LayoutPage, metrics: OrientationMetrics, width: CGFloat, landscape: Bool) -> CGFloat {
        LayoutEngine.frames(for: page, metrics: metrics, containerWidth: width, landscape: landscape).size.height
    }

    // MARK: - 排版

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let page, bounds.width > 0 else { return }
        let frames = LayoutEngine.frames(for: page, metrics: metrics, containerWidth: bounds.width, landscape: isLandscape)

        let newIDs = frames.frames.map { $0.id }
        let oldIDs = pageFrames.frames.map { $0.id }
        if needsRebuild || newIDs != oldIDs {
            pageFrames = frames
            rebuildCaps()
            resetTouches()
        } else if frames != pageFrames {
            pageFrames = frames
            for frame in frames.frames { caps[frame.id]?.frame = frame.rect }
            resetTouches()
        }
        needsRebuild = false
        onLayout?()
    }

    private func rebuildCaps() {
        for cap in caps.values { cap.removeFromSuperview() }
        caps.removeAll()
        for frame in pageFrames.frames {
            let cap = KeyCapView()
            cap.frame = frame.rect
            if let palette { cap.apply(palette: palette, metrics: themeMetrics) }
            cap.set(content: contentProvider(frame.key))
            insertSubview(cap, belowSubview: previewView)
            caps[frame.id] = cap
        }
        isTrackpadActive = false
    }

    private func resetTouches() {
        for gesture in gestures.values { gesture.cancel() }
        gestures.removeAll()
        touchIDs.removeAll()
        locations.removeAll()
        touchStarts.removeAll()
        for cap in caps.values {
            cap.setPressed(false)
            cap.setFlickProgress(0)
        }
        previewView.isHidden = true
        tracker = TouchTracker(hitTester: pageFrames.hitTester())
    }

    /// 截圖測試用：模擬手指按住某個鍵（顯示按下效果與放大預覽），不送出。
    func simulatePress(ofKeyWithOutput output: String) {
        guard let frame = pageFrames.frames.first(where: { $0.key.output == output }) else { return }
        beginPress(frame, touch: 9_999)
    }

    /// 鍵盤消失時取消所有進行中的觸控（不送出）。
    func cancelAllTouches() {
        _ = tracker.reset()
        resetTouches()
        setTrackpadMode(false)
    }

    // MARK: - 觸控

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = nextTouchID
            nextTouchID += 1
            touchIDs[ObjectIdentifier(touch)] = id
            let point = touch.location(in: self)
            locations[id] = point
            touchStarts[id] = point
            apply(tracker.began(id: id, at: point))
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let id = touchIDs[ObjectIdentifier(touch)] else { continue }
            let point = touch.location(in: self)
            locations[id] = point
            if let gesture = gestures[id] {
                if let start = touchStarts[id] { startKeyTrackpadIfNeeded(gesture, touchStart: start, point: point) }
                handleMove(gesture, to: point)
                if gesture.locksKey { continue }  // 空白、⌫、替代字元選單：手指移動不改變目標鍵
            }
            apply(tracker.moved(id: id, to: point))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let id = touchIDs.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            apply(tracker.ended(id: id))
            locations[id] = nil
            touchStarts[id] = nil
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let id = touchIDs.removeValue(forKey: ObjectIdentifier(touch)) else { continue }
            apply(tracker.cancelled(id: id))
            locations[id] = nil
            touchStarts[id] = nil
        }
    }

    private func apply(_ actions: [TouchAction]) {
        for action in actions {
            switch action {
            case .highlight(let frame, let touch):
                beginPress(frame, touch: touch)
            case .unhighlight(let frame, let touch):
                endPress(frame, touch: touch, committed: false, byRollover: false)
            case .commit(let frame, let touch, let byRollover):
                endPress(frame, touch: touch, committed: true, byRollover: byRollover)
            }
        }
    }

    // MARK: - 單根手指的按下與手勢

    private final class Gesture {
        let frame: KeyFrame
        let start: CGPoint
        var last: CGPoint
        var consumed = false
        var repeatCount = 0
        var work: DispatchWorkItem?
        var timer: Timer?
        var trackpadAnchor: CGFloat = 0
        var isTrackpad = false
        var alternates: AlternatesPopupView?
        /// 往下為主的移動：鎖定在這個鍵，不換到下面那一列的鍵。
        var flickLock = false
        /// 已跨過下滑門檻，放開時輸入上方小字。
        var flicked = false
        /// 長按選單裡排第一個的次選字（FR-U25）。
        var secondaryInPopup: String?
        /// 選單出現時手指的位置；移動超過 `popupSelectSlop` 前固定選第一個（次選字）。
        var popupAnchorX: CGFloat?
        /// 觸控板加速：上一次移動的位置與時間。
        var lastMoveX: CGFloat = 0
        var lastMoveTime: TimeInterval = 0

        init(frame: KeyFrame, start: CGPoint) {
            self.frame = frame
            self.start = start
            self.last = start
        }

        var locksKey: Bool {
            frame.key.type == .space || frame.key.type == .backspace || alternates != nil || flickLock || isTrackpad
        }

        func cancelTimers() {
            work?.cancel()
            work = nil
            timer?.invalidate()
            timer = nil
        }

        func cancel() {
            cancelTimers()
            alternates?.removeFromSuperview()
            alternates = nil
        }
    }

    private func beginPress(_ frame: KeyFrame, touch: Int) {
        gestures[touch]?.cancel()
        let gesture = Gesture(frame: frame, start: locations[touch] ?? CGPoint(x: frame.rect.midX, y: frame.rect.midY))
        gestures[touch] = gesture

        caps[frame.id]?.setPressed(true)
        showPreview(for: frame)
        onKeyDown?(frame.key)

        switch frame.key.type {
        case .backspace:
            schedule(gesture, after: backspaceDelay) { [weak self] in self?.startBackspaceRepeat(gesture) }
        case .space:
            schedule(gesture, after: longPressDelay) { [weak self] in self?.startTrackpad(gesture) }
        case .char where secondaryMode == .longPress && contentProvider(frame.key).secondary != nil:
            // 長按輸入次選字（FR-U25）；有替代字元的鍵改成選單，次選字排第一個
            schedule(gesture, after: secondaryLongPressDelay) { [weak self] in self?.armSecondaryByLongPress(gesture) }
        case .char where !alternatesProvider(frame.key).isEmpty:
            schedule(gesture, after: longPressDelay) { [weak self] in self?.showAlternates(gesture) }
        default:
            break
        }
    }

    private func endPress(_ frame: KeyFrame, touch: Int, committed: Bool, byRollover: Bool) {
        guard let gesture = gestures.removeValue(forKey: touch) else { return }
        gesture.cancelTimers()
        previewView.isHidden = true

        if !gestures.values.contains(where: { $0.frame.id == frame.id }) {
            caps[frame.id]?.setPressed(false)
            caps[frame.id]?.setFlickProgress(0)
        }
        if gesture.isTrackpad { setTrackpadMode(false) }

        if let popup = gesture.alternates {
            let selected = popup.selectedOption
            popup.removeFromSuperview()
            gesture.alternates = nil
            guard committed, let selected else { return }
            if selected == gesture.secondaryInPopup {
                onSecondary?(selected)  // 次選字照下滑輸入的規則處理（組字、全形、不解除 Shift）
            } else {
                onAlternateSelected?(selected)
            }
            return
        }
        if committed, !gesture.consumed {
            if gesture.flicked, let secondary = contentProvider(frame.key).secondary {  // Shift 時是另一組
                onSecondary?(secondary)
            } else {
                onTap?(frame.key, byRollover)
            }
        }
    }

    private func schedule(_ gesture: Gesture, after delay: TimeInterval, _ block: @escaping () -> Void) {
        let item = DispatchWorkItem(block: block)
        gesture.work = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func handleMove(_ gesture: Gesture, to point: CGPoint) {
        gesture.last = point
        if gesture.isTrackpad {
            moveTrackpad(gesture, to: point)
            return
        }
        switch gesture.frame.key.type {
        case .space:
            if spaceSwipeUpEnabled, !gesture.consumed, gesture.start.y - point.y > spaceSwipeUpDistance,
                      gesture.start.y - point.y > abs(point.x - gesture.start.x) {
                // 往上滑：切換中 / 英，放開時不再輸入空白（FR-K16）
                gesture.cancelTimers()
                gesture.consumed = true
                onSpaceSwipeUp?()
            } else if !gesture.consumed, abs(point.x - gesture.start.x) > spaceDragDistance {
                // 不用長按：在空白鍵上左右滑動就直接移動游標（FR-U04）。
                // 錨點設在起點，跨過門檻前移動的距離也算進去，游標不會慢半拍
                gesture.cancelTimers()
                startTrackpad(gesture, anchor: gesture.start.x)
                let steps = Int(((point.x - gesture.trackpadAnchor) / trackpadStep).rounded(.towardZero))
                if steps != 0 {
                    gesture.trackpadAnchor += CGFloat(steps) * trackpadStep
                    onTrackpadMove?(steps)  // 第一段不加速
                }
                gesture.lastMoveX = point.x
            }
        case .char:
            if let popup = gesture.alternates {
                if let anchor = gesture.popupAnchorX {
                    // 長按次選字的選單：手指晃動不到 popupSelectSlop 不換選項，避免跳離預設的次選字
                    guard abs(point.x - anchor) > popupSelectSlop else { break }
                    gesture.popupAnchorX = nil
                }
                popup.updateSelection(atX: point.x)
            } else if flickEnabled {
                handleFlick(gesture, to: point)
            }
        default:
            break
        }
    }

    /// 觸控板模式的移動：手指速度決定倍率，慢慢移一次一個字，快速滑動一次跳 2～3 個字。
    private func moveTrackpad(_ gesture: Gesture, to point: CGPoint) {
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = max(now - gesture.lastMoveTime, 0.001)
        let speed = abs(point.x - gesture.lastMoveX) / CGFloat(elapsed)
        gesture.lastMoveX = point.x
        gesture.lastMoveTime = now
        let steps = Int(((point.x - gesture.trackpadAnchor) / trackpadStep).rounded(.towardZero))
        if steps != 0 {
            gesture.trackpadAnchor += CGFloat(steps) * trackpadStep
            let factor = min(speed > 700 ? 3 : (speed > 350 ? 2 : 1), trackpadMaxAcceleration)
            onTrackpadMove?(steps * factor)
        }
    }

    /// 整個鍵盤當觸控板（FR-U31，次選字不是「下滑」時）：在字母或符號鍵上以橫向為主滑動超過
    /// `keyDragDistance`，就改成移動游標，放開時不輸入任何字。錨點設在超過門檻的位置，游標從這裡開始走。
    private func startKeyTrackpadIfNeeded(_ gesture: Gesture, touchStart: CGPoint, point: CGPoint) {
        guard keyboardTrackpadEnabled, gesture.frame.key.type == .char, !gesture.isTrackpad, !gesture.consumed,
              !gesture.flicked, gesture.alternates == nil else { return }
        let dx = point.x - touchStart.x
        let dy = point.y - touchStart.y
        guard abs(dx) > keyDragDistance, abs(dx) > abs(dy) * 1.5 else { return }
        gesture.cancelTimers()
        previewView.isHidden = true
        caps[gesture.frame.id]?.setPressed(false)
        startTrackpad(gesture, anchor: point.x)
    }

    /// 長按到時間（FR-U25）：沒有替代字元的鍵，放大預覽換成次選字並震一下，放開就輸入；
    /// 有替代字元的鍵（英文字母的重音字、符號鍵）跳出選單，次選字排第一個並預設選中。
    private func armSecondaryByLongPress(_ gesture: Gesture) {
        guard gestures.values.contains(where: { $0 === gesture }), !gesture.isTrackpad,
              let secondary = contentProvider(gesture.frame.key).secondary else { return }
        let alternates = alternatesProvider(gesture.frame.key).filter { $0 != secondary }
        if !alternates.isEmpty {
            gesture.secondaryInPopup = secondary
            showAlternates(gesture, options: [secondary] + alternates)
            return
        }
        gesture.flicked = true
        gesture.flickLock = true  // 之後手指移動不再換鍵
        if showsPreview {
            setPreviewFlickProgress(1)
        } else {
            caps[gesture.frame.id]?.setFlickProgress(1)
        }
        onSecondaryArmed?()
    }

    /// 往下滑輸入上方小字（FR-U25）：往下為主時鎖定在原鍵；超過半個鍵高才算數，滑回去可取消。
    private func handleFlick(_ gesture: Gesture, to point: CGPoint) {
        guard flickEnabled, contentProvider(gesture.frame.key).secondary != nil else { return }
        let dx = point.x - gesture.start.x
        let dy = point.y - gesture.start.y
        if !gesture.flickLock {
            // 橫向滑動維持原本「滑到別的鍵」的行為
            guard dy > 6, dy >= abs(dx) else { return }
            gesture.flickLock = true
            gesture.work?.cancel()  // 不再等長按的替代字元選單
        }
        let threshold = max(18, gesture.frame.rect.height * 0.5)
        // 小字跟著手指往下移、放大，字母淡出（比照 iPad 原生）
        let progress = min(max(dy / threshold, 0), 1)
        // iPhone：動畫只在放大預覽裡；iPad 沒有放大預覽，動畫在鍵帽上
        if showsPreview {
            setPreviewFlickProgress(progress)
        } else {
            caps[gesture.frame.id]?.setFlickProgress(progress)
        }
        let armed = dy >= threshold
        guard armed != gesture.flicked else { return }
        gesture.flicked = armed
        if armed { onSecondaryArmed?() }
    }

    private func startBackspaceRepeat(_ gesture: Gesture) {
        guard gestures.values.contains(where: { $0 === gesture }) else { return }
        gesture.consumed = true
        gesture.repeatCount = 1
        onBackspaceRepeat?(1)
        gesture.timer = Timer.scheduledTimer(withTimeInterval: backspaceInterval, repeats: true) { [weak self, weak gesture] _ in
            guard let self, let gesture else { return }
            gesture.repeatCount += 1
            self.onBackspaceRepeat?(gesture.repeatCount)
        }
    }

    private func startTrackpad(_ gesture: Gesture, anchor: CGFloat? = nil) {
        guard gestures.values.contains(where: { $0 === gesture }) else { return }
        gesture.isTrackpad = true
        gesture.consumed = true
        gesture.trackpadAnchor = anchor ?? gesture.last.x
        gesture.lastMoveX = anchor ?? gesture.last.x
        gesture.lastMoveTime = ProcessInfo.processInfo.systemUptime
        setTrackpadMode(true)
    }

    private func setTrackpadMode(_ on: Bool) {
        guard on != isTrackpadActive else { return }
        isTrackpadActive = on
        for cap in caps.values { cap.setLabelsHidden(on) }
    }

    // MARK: - 放大預覽與替代字元

    private func showPreview(for frame: KeyFrame, text override: String? = nil) {
        guard showsPreview, frame.key.type == .char,
              override != nil || !contentProvider(frame.key).isDimmed,  // 停用的鍵不顯示預覽
              let text = override ?? contentProvider(frame.key).text, !text.isEmpty else {
            previewView.isHidden = true
            return
        }
        let rect = frame.rect
        let width = max(rect.width * 1.65, 40)
        let x = min(max(rect.midX - width / 2, 0), max(bounds.width - width, 0))
        // 預覽高度所有列一致：以第一列能往上伸展的極限為準（不能超出鍵盤範圍）
        let bottom = rect.minY + 2
        let height: CGFloat = 62
        let top = max(bottom - height, -previewHeadroom + 2)
        guard bottom - top >= 36 else {
            previewView.isHidden = true
            return
        }
        previewView.frame = CGRect(x: x, y: top, width: width, height: bottom - top)
        // 先清掉上一次下滑動畫的 transform，再設定大小
        previewLabel.transform = .identity
        previewLabel.alpha = 1
        previewSecondaryLabel.transform = .identity
        previewSecondaryLabel.isHidden = true
        previewLabel.frame = previewView.bounds
        previewSecondaryLabel.frame = previewView.bounds
        previewLabel.text = text
        previewSecondaryLabel.text = secondaryMode == .off ? nil : contentProvider(frame.key).secondary
        previewView.isHidden = false
        bringSubviewToFront(previewView)
    }

    /// 放大預覽裡的下滑動畫（與鍵帽同步，FR-U25）：小字從預覽上方縮小的位置往下移到中央並放大，
    /// 字母同時往下淡出；`progress` 到 1 時小字取代字母。
    private func setPreviewFlickProgress(_ progress: CGFloat) {
        guard !previewView.isHidden, previewSecondaryLabel.text != nil else { return }
        let p = min(max(progress, 0), 1)
        let height = previewView.bounds.height
        if p == 0 {
            previewLabel.transform = .identity
            previewLabel.alpha = 1
            previewSecondaryLabel.transform = .identity
            previewSecondaryLabel.isHidden = true
            return
        }
        previewSecondaryLabel.isHidden = false
        let scale = 0.45 + 0.55 * p
        // 起點在預覽上方約 3 成處（仍在預覽框內，不需要裁切），終點在中央
        previewSecondaryLabel.transform = CGAffineTransform(translationX: 0, y: -height * 0.3 * (1 - p))
            .scaledBy(x: scale, y: scale)
        previewSecondaryLabel.alpha = 0.5 + 0.5 * p
        previewLabel.transform = CGAffineTransform(translationX: 0, y: height * 0.2 * p)  // 移動距離不大，淡出時不會跑到預覽框外太多
        previewLabel.alpha = 1 - p
    }

    private func showAlternates(_ gesture: Gesture, options given: [String]? = nil) {
        guard gestures.values.contains(where: { $0 === gesture }), !gesture.isTrackpad else { return }
        let options = given ?? alternatesProvider(gesture.frame.key)
        guard !options.isEmpty else { return }

        previewView.isHidden = true
        let popup = AlternatesPopupView(options: options, palette: palette)
        let size = popup.preferredSize
        let rect = gesture.frame.rect
        let secondaryFirst = gesture.secondaryInPopup != nil
        // 次選字排第一格時，讓第一格對準手指（往右滑選其他字元）；其他情況對著按鍵置中
        var x = secondaryFirst ? gesture.last.x - 4 - popup.cellWidth / 2 : rect.midX - size.width / 2
        x = min(max(x, 0), max(bounds.width - size.width, 0))  // 靠邊的鍵放不下時往內挪
        popup.frame = CGRect(x: x, y: max(rect.minY - 4 - size.height, -previewHeadroom + 2), width: size.width, height: size.height)
        addSubview(popup)
        gesture.alternates = popup
        gesture.consumed = true
        if secondaryFirst {
            // 預設選中次選字：按住後直接放開就是它；手指移動超過一點距離才開始換選項
            popup.select(index: 0)
            gesture.popupAnchorX = gesture.last.x
        } else {
            popup.updateSelection(atX: gesture.last.x)
        }
    }
}

/// 長按字母時的替代字元選單：左右滑動選取，放開輸入（FR-U06）。
final class AlternatesPopupView: UIView {
    private let options: [String]
    private var labels: [UILabel] = []
    private let palette: ThemePalette?
    private(set) var selectedIndex = 0

    let cellWidth: CGFloat = 38
    private let cellHeight: CGFloat = 52

    var preferredSize: CGSize {
        CGSize(width: cellWidth * CGFloat(options.count) + 8, height: cellHeight)
    }

    var selectedOption: String? {
        options.indices.contains(selectedIndex) ? options[selectedIndex] : nil
    }

    init(options: [String], palette: ThemePalette?) {
        self.options = options
        self.palette = palette
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.cornerRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowRadius = 3
        layer.shadowOpacity = 0.25
        backgroundColor = palette?[.popupBackground].uiColor ?? .secondarySystemBackground

        for option in options {
            let label = UILabel()
            label.text = option
            label.textAlignment = .center
            label.font = UIFont.systemFont(ofSize: 26)
            label.textColor = palette?[.popupText].uiColor ?? .label
            label.layer.cornerRadius = 6
            label.layer.masksToBounds = true
            addSubview(label)
            labels.append(label)
        }
        updateHighlight()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for (index, label) in labels.enumerated() {
            label.frame = CGRect(x: 4 + cellWidth * CGFloat(index), y: 4, width: cellWidth, height: bounds.height - 8)
        }
    }

    /// 直接選中第 `index` 個選項（長按次選字時預設選第一個）。
    func select(index: Int) {
        selectedIndex = min(max(index, 0), options.count - 1)
        updateHighlight()
    }

    /// `x` 是按鍵區座標；換算成選項編號並高亮。
    func updateSelection(atX x: CGFloat) {
        let local = x - frame.minX - 4
        let index = Int((local / cellWidth).rounded(.down))
        selectedIndex = min(max(index, 0), options.count - 1)
        updateHighlight()
    }

    private func updateHighlight() {
        for (index, label) in labels.enumerated() {
            let selected = index == selectedIndex
            label.backgroundColor = selected ? (palette?[.actionKeyBackground].uiColor ?? .systemBlue) : .clear
            label.textColor = selected
                ? (palette?[.actionKeyText].uiColor ?? .white)
                : (palette?[.popupText].uiColor ?? .label)
        }
    }
}
