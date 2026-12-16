# Long tasks on iPhone

Based on JosssphZhou/poki at 5d37f720f30e091bc5b706adba455b40791a378f. This experimental source build uses the on-device Pi chat loop. Follow native/ios-app/README.md to build this checkout with Xcode and sign it for your iPhone. An upstream prebuilt app will not include these changes.

In personal chat, start one message with /long or /长任务 followed by whitespace and the request. For example, send “/长任务 浏览这份列表，按月份汇总，标明没有核实的项目。” This selects Pi even when the experimental direct engine is configured. Normal messages retain the 500-turn limit. The extended ceiling of 1,500 model turns can increase model charges, battery use and heat. Use Stop to end a task early. Approval and unlock requirements still apply.

The model gets a progress reminder every 50 turns via the next tool result and a final warning with ten turns left. These prompts cannot guarantee accurate reporting or recovery after termination. The loop compares exact calls and screen signatures for repeated navigation sequences of up to five steps. Three cycles prompt a change of approach, four stop the task. Identical single calls still stop at six. Legitimate repeated navigation can trigger a stop. Dynamic screen content may mask loops. This does not extend iOS background privileges or signing validity.

Run bash native/ios-app/scripts/check-long-task.sh with Swift 6.2. On macOS also run the PokiTests target including PiLoopContextTests. Before relying on this build, compare normal and extended tasks on the same phone and model with a read-only list, verify the expected item count, try Stop during navigation, and check approval refusal and manual unlock on a test account.

## Faster screen response

The existing Read When the Screen Settles option (enabled by default) also controls early checks for text appearance and paste confirmation. Intervals start at 50 ms, then 100, 200 and 250 ms. Reads taking at least 150 ms restore the regular cadence. Earlier probes may increase energy use and can detect transient text. Disappearance and stability waits keep the original cadence. The layout comparison reuses filtering within each observation, never across different actions.

Run swift test --package-path native/ios/PokiCore --filter 'ReadBackoff|WaitUntil|Paste|SettledTree|QuickRead' with Swift 6.2. All 17 selected tests passed on Linux. With the FakeWDA fixture in testEarlyTextOnSecondRead, extending the timeout to 1000 ms and recording five wait_until results per setting gave 252, 252, 251, 252, 251 ms with quick reading disabled and 51, 52, 51, 51, 51 ms enabled. The target was available on the second read. These are simulated local waits only. Validate with real app transitions, paste permission prompts and long lists on device before deployment.
