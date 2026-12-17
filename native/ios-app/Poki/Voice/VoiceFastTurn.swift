import Foundation
import PokiCore

/// Whole, owner-spoken utterances only. The scroll direction describes the
/// content the user wants to see, so the finger moves in the opposite direction.
enum VoiceNavigation: Equatable, Sendable {
    case home, down, up, launch(VoiceLaunchApp)

    static let calculator = Self.launch(.calculator)
    static let clock = Self.launch(.clock)

    private static let appNames: [String: VoiceLaunchApp] = [
        "计算器": .calculator, "计算机": .calculator, "calculator": .calculator,
        "时钟": .clock, "clock": .clock, "微信": .weChat, "wechat": .weChat,
        "备忘录": .notes, "notes": .notes, "日历": .calendar, "行事历": .calendar, "calendar": .calendar,
        "提醒事项": .reminders, "reminders": .reminders, "safari": .safari, "safari浏览器": .safari,
        "设置": .settings, "设定": .settings, "settings": .settings
    ]

    // An exact app name must consume the entire remainder. Never extract
    // a prefix from a request to message a contact, search, or edit data.
    private static func launchTarget(_ key: String) -> VoiceLaunchApp? {
        if key.hasPrefix("把"), key.hasSuffix("打开") {
            return appNames[String(key.dropFirst().dropLast(2))]
        }
        for prefix in ["打开一下", "打开", "启动", "切到", "open the ", "open "] where key.hasPrefix(prefix) {
            return appNames[String(key.dropFirst(prefix.count))]
        }
        return nil
    }

    init?(_ transcript: String) {
        guard transcript.utf8.count < 384 else { return nil }
        let key = PersonalCommands.request(transcript)
        guard let match = Self.simple(key) ?? Self.corrected(key) else { return nil }
        self = match
    }

    static func simple(_ key: String) -> Self? {
        switch key {
        case "回到主屏幕", "回主屏幕", "返回主屏幕", "回到主萤幕", "回主萤幕", "返回主萤幕", "回到桌面", "返回桌面", "回桌面", "回到主屏", "go home", "go to home screen": return .home
        case "向下滚动", "往下滚动", "向下翻页", "往下翻", "向下翻", "向下翻一页", "往下翻一页", "再往下翻一页", "往下滚", "下一页", "scroll down": return .down
        case "向上滚动", "往上滚动", "向上翻页", "往上翻", "向上翻", "向上翻一页", "往上翻一页", "再往上翻一页", "往上滚", "上一页", "scroll up": return .up
        default: return launchTarget(key).map(Self.launch)
        }
    }

    /// Resolve a correction only when both alternatives are known and the
    /// second is an explicit replacement, never merely a following step.
    static func corrected(_ key: String) -> Self? {
        let words = key.replacingOccurrences(of: ",", with: "，")
        for separator in ["，不对，", "，说错了，", "，不，", "，改成", "，换成", "不对改成", "说错了改成"] {
            let parts = words.components(separatedBy: separator)
            guard parts.count == 2, let old = simple(parts[0]) else { continue }
            var next = parts[1]
            if next.hasPrefix("改成") || next.hasPrefix("换成") || next.hasPrefix("还是") { next.removeFirst(2) }
            if let corrected = simple(next) { return corrected }
            if case .launch = old { return simple("打开" + next) }
        }
        for prefix in ["不要", "别", "先别"] where words.hasPrefix(prefix) {
            let parts = words.dropFirst(prefix.count).split(separator: "，", omittingEmptySubsequences: false)
            if parts.count == 2, let denied = simple(String(parts[0])), let wanted = simple(String(parts[1])), denied != wanted { return wanted }
        }
        return nil
    }

    var arguments: String {
        switch self {
        case .launch(let app): return #"{"actions":[{"launch":"\#(app.rawValue)"}]}"#
        case .home: return #"{"actions":[{"button":"home"}]}"#
        case .down: return #"{"actions":[{"swipe":"up"}]}"#
        case .up: return #"{"actions":[{"swipe":"down"}]}"#
        }
    }
}

/// Accumulates transcript deltas by speech item. Never authorizes device input.
/// A Chinese action prefix can qualify without a whitespace token boundary.
struct VoiceFastTurn {
    private var partial = ""
    private var item: String?
    private var prepared = false
    private var withdrawn = false
    private(set) var discardPreparation = false
    private(set) var stopRequested = false

    mutating func resume() { stopRequested = false }
    mutating func stop() { stopRequested = true }
    private(set) var navigationID: UUID?
    private var modelSentInput = false
    private var recentItems: [String] = []
    private var lastLaunch: (app: VoiceLaunchApp, at: UInt64)?

    /// A launch replaces the foreground. Preparing a view of the old app can
    /// compete for the same automation queue without helping the new screen.
    var preparingOldApp: Bool {
        let key = PersonalCommands.request(partial)
        if ["打开", "打开一下", "启动", "切到", "open", "open the"].contains(key) { return true }
        if case .launch = VoiceNavigation.simple(key) { return true }
        return false
    }

    /// Some recognizers replace the whole hypothesis. Never concatenate a
    /// replacement or use a predicted next word to authorize phone input.
    mutating func append(_ delta: String, itemID: String, replacing: Bool = false, confidence: Double? = nil) -> Bool {
        discardPreparation = false
        if item != itemID {
            discardPreparation = prepared
            withdrawn = false
            item = itemID
            partial = ""
            prepared = false
            modelSentInput = false
        }
        if replacing {
            if prepared && !delta.hasPrefix(partial) {
                discardPreparation = true
                withdrawn = true
            }
            partial = ""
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
        let reliable = confidence.map { (0.90...1).contains($0) } ?? true
        if !reliable || ["不对", "说错了", "說錯了", "算了", "不要", "别打开", "別打開", "actually", "never mind", "do not ", "don't "].contains(where: text.contains) {
            if prepared { discardPreparation = true; withdrawn = true }
            return false
        }
        guard !prepared, !withdrawn, !stopRequested else { return false }
        let prefixes = ["打开", "打開", "看看", "看一下", "帮我看", "幫我看", "屏幕", "螢幕", "计算", "計算", "向下", "向上", "往下", "往上", "查找", "搜索", "点击", "點擊", "现在", "現在"]
        let english = ["open ", "look ", "what ", "scroll ", "read ", "show ", "tap ", "find "]
        let key = compact.hasPrefix("请") || compact.hasPrefix("請") || compact.hasPrefix("麻烦") || compact.hasPrefix("帮我") ? PersonalCommands.request(compact) : compact
        let spoken = text.hasPrefix("please ") ? String(text.dropFirst(7)) : text
        prepared = prefixes.contains(where: key.hasPrefix) || prefixes.contains(where: compact.hasPrefix)
            || key.hasPrefix("微信") || english.contains(where: spoken.hasPrefix)
        return prepared
    }

    mutating func noteModelInput() { modelSentInput = true }

    mutating func finish(_ text: String, itemID: String?, eligible: Bool, busy: Bool = false,
                         nowMS: UInt64 = DispatchTime.now().uptimeNanoseconds / 1_000_000) -> (VoiceNavigation, UUID)? {
        let duplicate = itemID.map(recentItems.contains) ?? false
        if let itemID, !duplicate {
            recentItems.append(itemID)
            if recentItems.count > 32 { recentItems.removeFirst() }
        }
        let alreadySent = modelSentInput
        let finalOnly = itemID == nil && item == nil
        item = nil
        partial = ""
        prepared = false
        modelSentInput = false
        guard !duplicate else { return nil }
        guard eligible else { lastLaunch = nil; return nil }
        let navigation = VoiceNavigation(text)
        // Some providers repeat the final transcript without an item ID.
        // Keep the original claim so a late model request cannot repeat it.
        if finalOnly, case .launch(let app) = navigation, let lastLaunch,
           app == lastLaunch.app, nowMS >= lastLaunch.at, nowMS - lastLaunch.at < 1200 {
            return nil
        }
        lastLaunch = nil
        navigationID = nil
        stopRequested = false
        guard !busy, !alreadySent, let command = navigation else { return nil }
        if case .launch(let app) = command { lastLaunch = (app, nowMS) }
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
    private var retiredTurns = Set<String>()

    func retireTask() {
        discardPending()
        retiredTurns = Set(recent.compactMap(\.turn))
    }

    /// RPC IDs are scoped to this call and turn. Keep a small replay window
    /// without retaining transcripts, actions, or their screen responses.
    func accept(id: Any, turn: String?) -> Bool {
        if let turn, retiredTurns.contains(turn) { return false }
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
