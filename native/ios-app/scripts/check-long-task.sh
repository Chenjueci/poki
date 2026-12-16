#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
file=$(mktemp -d)
trap 'rm -rf "$file"' EXIT
cat Poki/Chat/LongTask.swift > "$file/main.swift"
cat >> "$file/main.swift" <<'SWIFT'

precondition(LongTask.limit(for: "/长任务 浏览", personal: true) == 1500)
precondition(LongTask.limit(for: "/long read", personal: true) == 1500)
precondition(LongTask.limit(for: "/long read", personal: false) == 500)
for message in ["/long", "/long  ", "say /long read", "/longer read", ""] {
    precondition(LongTask.limit(for: message, personal: true) == 500)
}
let watch = StallWatch()
for period in 1...5 {
    watch.reset(extended: true)
    let limit = period == 1 ? 6 : period * 4
    for i in 1...limit {
        let decision = watch.record(call: "look", screen: "page \(i % period)", navigation: true)
        precondition(decision == (i == limit ? .stop : i == 3 * period ? .redirect : .proceed))
    }
}
watch.reset()
for i in 1...1500 {
    watch.beginTurn(i)
    let note = watch.takeReminder()
    precondition((note != nil) == ((i < 1500 && i % 50 == 0) || i == 1490))
    precondition(watch.takeReminder() == nil)
    precondition(watch.record(call: "do", screen: "item \(i)", navigation: true) == .proceed)
}
for period in 1...2 {
    watch.reset(extended: false)
    let limit = period == 1 ? 6 : 8
    for i in 1...limit {
        precondition(watch.record(call: "\(i % period)", screen: "same", navigation: true) == (i == limit ? .stop : .proceed))
    }
}
watch.reset(extended: true)
for _ in 0..<10 {
    watch.reset()
    for _ in 0..<2 { precondition(watch.record(call: "look", screen: "same", navigation: true) == .proceed) }
}
print("Long task checks passed")
SWIFT
swift "$file/main.swift"
