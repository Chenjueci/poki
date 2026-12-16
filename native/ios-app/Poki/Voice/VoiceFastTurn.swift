import Foundation

/// Whole, owner-spoken utterances only. The scroll direction describes the
/// content the user wants to see, so the finger moves in the opposite direction.
enum VoiceNavigation: Equatable {
    case home, down, up, calculator, clock

    init?(_ transcript: String) {
        let text = transcript.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".。!！")))
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        // Keep questions, quoted phrases, negations and compound requests out.
        let key = text.contains(where: { $0.isIdeographic }) ? text.replacingOccurrences(of: " ", with: "") : text
        switch key {
        case "打开计算器", "打開計算器", "打開計算機", "open calculator", "open the calculator": self = .calculator
        case "打开时钟", "打開時鐘", "open clock", "open the clock": self = .clock
        case "回到主屏幕", "回主屏幕", "返回主屏幕", "回到主螢幕", "回主螢幕", "返回主螢幕", "回到桌面", "返回桌面", "go home", "go to home screen": self = .home
        case "向下滚动", "往下滚动", "向下滾動", "往下滾動", "向下翻页", "向下翻頁", "scroll down": self = .down
        case "向上滚动", "往上滚动", "向上滾動", "往上滾動", "向上翻页", "向上翻頁", "scroll up": self = .up
        default: return nil
        }
    }

    var arguments: String {
        switch self {
        case .calculator: return #"{"actions":[{"launch":"com.apple.calculator"}]}"#
        case .clock: return #"{"actions":[{"launch":"com.apple.mobiletimer"}]}"#
        case .home: return #"{"actions":[{"button":"home"}]}"#
        case .down: return #"{"actions":[{"swipe":"up"}]}"#
        case .up: return #"{"actions":[{"swipe":"down"}]}"#
        }
    }
}

private extension Character {
    var isIdeographic: Bool { unicodeScalars.first?.properties.isIdeographic == true }
}

/// Accumulates transcript deltas by speech item. Never authorizes device input.
/// A Chinese action prefix can qualify without a whitespace token boundary.
struct VoiceFastTurn {
    private var partial = ""
    private var item: String?
    private var prepared = false
    private(set) var stopRequested = false

    mutating func resume() { stopRequested = false }
    mutating func stop() { stopRequested = true }
    private(set) var navigationID: UUID?
    private var modelSentInput = false
    private var recentItems: [String] = []

    mutating func append(_ delta: String, itemID: String) -> Bool {
        if item != itemID {
            item = itemID
            partial = ""
            prepared = false
            modelSentInput = false
        }
        guard !delta.isEmpty else { return false }
        partial.append(contentsOf: delta.prefix(max(0, 100 - partial.count)))
        let text = partial.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let compact = text.replacingOccurrences(of: " ", with: "")
        // "停止" could still turn into "停止播报" (quiet, keep working).
        // Only an explicit request to stop acting may interrupt a partial turn.
        let urgent: Set<String> = ["别动", "別動", "别做了", "別做了", "先停手", "暂停操作", "暫停操作", "暂停执行", "暫停執行"]
        let clean = compact.trimmingCharacters(in: CharacterSet(charactersIn: "。!！"))
        if urgent.contains(clean) || ["stop acting", "pause actions", "pause execution"].contains(text) {
            stopRequested = true
        }
        guard !prepared, !stopRequested else { return false }
        let prefixes = ["打开", "打開", "看看", "看一下", "帮我看", "幫我看", "屏幕", "螢幕", "计算", "計算", "向下", "向上", "往下", "往上", "查找", "搜索", "点击", "點擊", "现在", "現在"]
        let english = ["open ", "look ", "what ", "scroll ", "read ", "show ", "tap ", "find "]
        prepared = prefixes.contains(where: compact.hasPrefix) || english.contains(where: text.hasPrefix)
        return prepared
    }

    mutating func noteModelInput() { modelSentInput = true }

    mutating func finish(_ text: String, itemID: String?, eligible: Bool, busy: Bool = false) -> (VoiceNavigation, UUID)? {
        let duplicate = itemID.map(recentItems.contains) ?? false
        if let itemID, !duplicate {
            recentItems.append(itemID)
            if recentItems.count > 32 { recentItems.removeFirst() }
        }
        let alreadySent = modelSentInput
        item = nil
        partial = ""
        prepared = false
        modelSentInput = false
        guard eligible, !duplicate else { return nil }
        navigationID = nil
        stopRequested = false
        guard !busy, !alreadySent, let command = VoiceNavigation(text) else { return nil }
        let id = UUID()
        navigationID = id
        return (command, id)
    }
}

/// Consume complete tool requests in arrival order. Never parse assistant
/// speech, prose or unfinished JSON as device input. Pending requests from
/// a cancelled batch still receive replies, but cannot enter the phone tools.
@MainActor
final class VoiceToolStream {
    private var generation = UUID()
    private var tail: Task<Void, Never>?
    private var last: UUID?
    private struct Request: Hashable {
        let turn: String?
        let id: Data
    }
    private var recent: [Request] = []

    /// RPC IDs are scoped to this call and turn. Keep a small replay window
    /// without retaining transcripts, actions, or their screen responses.
    func accept(id: Any, turn: String?) -> Bool {
        guard id is String || id is NSNumber,
              let bytes = try? JSONSerialization.data(withJSONObject: [id]), bytes.count <= 1024 else { return false }
        let request = Request(turn: turn, id: bytes)
        guard !recent.contains(request) else { return false }
        recent.append(request)
        if recent.count > 128 { recent.removeFirst() }
        return true
    }

    nonisolated static func completeArguments(_ arguments: String) -> Bool {
        guard let value = try? JSONSerialization.jsonObject(with: Data(arguments.utf8)) else { return false }
        return value is [String: Any]
    }

    func discardPending() { generation = UUID() }

    func submit(_ work: @escaping @MainActor (Bool) async -> Void) {
        let predecessor = tail
        let epoch = generation
        let id = UUID()
        last = id
        tail = Task { @MainActor [self] in
            await predecessor?.value
            await work(epoch == generation)
            if last == id {
                tail = nil
                last = nil
            }
        }
    }
}
