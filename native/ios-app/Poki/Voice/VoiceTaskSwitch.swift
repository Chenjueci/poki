import Foundation

/// Switch only on an explicit owner command at the start of a final utterance.
/// Keep the payload intact, including case and spaces in contact names.
enum VoiceTaskCue: Equatable {
    case interrupt(String)
    case back

    init?(_ text: String) {
        guard text.utf8.count <= 4096 else { return nil }
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = ["插个队", "插個隊", "插个任务", "插個任務", "先做另一件事儿", "先做另一件事",
                        "先处理另一件事", "先處理另一件事", "先帮我", "先幫我", "先替我",
                        "do this first,", "do this first:"]
        let lower = raw.lowercased()
        if let prefix = prefixes.first(where: lower.hasPrefix) {
            let task = String(raw.dropFirst(prefix.count)).trimmingCharacters(
                in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,:：。")))
            guard !task.isEmpty, VoiceBehaviorClassifier.classify(text: task) == .command,
                  !PersonalCommands.observationOnly(task),
                  !VoiceTaskRelationClassifier.isStopUtterance(task) else { return nil }
            if prefix.hasSuffix("我") {
                guard ["打开", "打開", "查", "看", "搜索", "搜一下", "找一下", "算一下", "用微信", "去微信"].contains(where: task.hasPrefix) else { return nil }
            }
            self = .interrupt(task)
        } else if ["回到上一个任务", "返回上一个任务", "继续上一个任务", "接着做上一个任务",
                   "回到之前的任务", "回到刚才的任务", "resume the previous task", "back to the previous task"]
            .contains(PersonalCommands.request(raw)) {
            self = .back
        } else {
            return nil
        }
    }
}

enum VoiceTaskChange: Equatable, Sendable {
    case parked(VoiceGoalID)
    case restored
    case refused(String)
}

/// A lookup belongs to one task. Never carry numbered targets or authorization
/// to send across an interruption, even if the title happens to be identical.
struct VoiceTaskContacts {
    var current: WeChatLookup?
    private var parked: [VoiceGoalID: WeChatLookup] = [:]

    mutating func apply(_ record: VoiceUtteranceRecord, defaults: UserDefaults) {
        guard record.source == .ownerMicrophone else { return }
        if record.relation == .stop {
            self = Self()
            return
        }
        switch record.taskChange {
        case .parked(let id):
            current?.invalidateAfterSwitch()
            parked[id] = current
            current = WeChatLookup(record.text, defaults: defaults)
        case .restored:
            current = record.goalID.flatMap { parked.removeValue(forKey: $0) }
        case .refused:
            break
        case nil:
            if record.relation != .chitchat, record.relation != .continueTask,
               current?.supplement(record.text) != true {
                current = WeChatLookup(record.text, defaults: defaults)
            }
        }
    }
}
