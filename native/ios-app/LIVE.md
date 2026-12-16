# iPhone Live preview

This branch adds two ways to follow a changing screen. It includes the long-task and speed changes from `6bb3c80`. Build this checkout using [the iPhone build instructions](README.md#build) with Xcode 27.1 or later and regenerate the project. A stock Poki download will not contain these changes.

## ChatGPT sign-in on iOS 27 and later

1. Select ChatGPT as the live voice account in Poki and start a call from the waveform in chat. The controls appear after the microphone and subscription connection are ready. Stop any app-audio sharing session first.
2. Tap **Share Screen**, read the disclosure, then use the iOS display picker. Display capture can include notifications, the keyboard and other apps. Try Calculator first with notifications hidden.
3. Switch to Calculator, ask Poki to read the current number, enter another digit, and promptly ask what changed compared with two seconds ago.
4. Tap **Pause Actions** to block further phone steps and clear sharing. **Resume Actions** allows new requests. Share the screen again if needed. **Stop Sharing** alone leaves the voice call and ordinary phone tools available. **End** ends the call and cancels pending ChatGPT steps. An action already sent can still have taken effect. Verify before retrying.

ScreenCaptureKit supplies display frames on the phone. Poki samples complete frames at roughly one per second and keeps up to six JPEGs in volatile memory, each at most 192 KiB and at most 800 pixels on its longer side. The buffer is separate from Screen History. Locking or blanking the screen, ending the call or stopping sharing invalidates it. The screen recording indicator belongs to iOS. Existing idle and background limits still apply.

The ChatGPT voice executor can ask for `look({"recent_seconds":2})` while sharing. It receives at most one earlier image, labeled separately, alongside a successful current read. Available ages are 1–5 seconds. An image expires after six seconds even if a request is still pending. A missing frame is reported as unavailable. Display frames are never pushed continuously to the provider. Clearing the buffer cannot retract an image already sent. Existing read and action tools can still send the current screen without sharing enabled.

## Voice improvements in the fusion branch

This version builds on `587ac58`. The approach draws on [Stardive's voice loop](https://github.com/DanielOu1208/stardive/tree/8fa7fbeda4468e36faa2881e6a627a3ad63b00f9/Core/AgentLoop), licensed under Apache 2.0. Poki uses its existing voice account, approval system and automation driver. There is no additional speech provider, runner or API key to set up.

- **Read ahead during sharing.** A partial Chinese or English instruction can start one speculative screen read while the existing automation session is idle. Chinese prefixes do not require spaces between words. This read cannot start automation, unlock the phone, assign controls or send a tool result. It can hold one local PNG of up to 8 MiB and its element list for up to 700 ms, separate from the rolling display buffer. A real voice look always requests a new picture. Reuse requires identical image bytes, the same app, runner and input generation, an unlocked screen, and a valid sharing ticket. Missing, changed or expired data leads to a regular read. On changing pages a miss can cost extra time.
- **Local navigation.** During a ChatGPT microphone call, try a standalone “向下滚动”, “向上滚动”, “回到主屏幕”, “打开计算器” or “打开时钟”. After the final transcript, Poki can perform one gesture locally without waiting for a model action. Speech still goes through the existing provider. Screen sharing is optional for shortcuts. Compound requests, questions and negations use normal voice processing. A local gesture reserves that command so that a second backend action cannot repeat it. For a scroll, Poki reads and checks the current app first. Only Apple Calculator and Clock are eligible for direct launch. The app must be installed and allowed. Use Pause Actions to block new gestures.
- **Streamed tools.** ChatGPT's bridge sends complete tool calls. Poki starts the first as it arrives and serializes later requests in arrival order. It rejects incomplete JSON, tracks the last 128 request identities per call to avoid repeating a turn’s input, and discards queued work on pause, interruption, failed delivery or a failed step. An explicit partial stop phrase such as “别动” or “暂停操作” can interrupt the queue before the transcript is complete. “停止” alone waits for the final transcript because “停止播报” asks for silence while actions continue. A gesture already delivered may finish.
- **Calculator.** With Quick Read enabled and the in-process runner, a single owner-voice `do` containing 2–6 numbered Calculator key taps can use one touch request. The keys must be unambiguous and the foreground app and accessibility tree must still match. Only digits, basic arithmetic operators, the decimal point and equals qualify. When the displayed result changes, two matching readings can shorten the 450 ms settle pause. The result needs visual verification. If delivery is uncertain, recheck the display before retrying. Once submitted, the operating system can finish the entire group before stopping. External MCP clients do not use this path.

### On-device comparisons

Install both this build and the Live baseline in turn on the same iPhone. Use the same account, network and language. Repeat each case at least ten times, including a cold session. Compare successful completions, unintended actions, median and 95th percentile time from the end of speech to the first verified change. Keep simulator timings separate from device results.

1. On an unlocked, stable Settings list, say “向下滚动” once. Confirm one scroll. Try “不要向下滚动” and check that no shortcut fires. Check pause, resume and a second identical command with a new speech item.
2. Share the display, ask about the visible page and switch pages while speaking. Check that the reply names the latest page. Repeat with sharing stopped and with a locked phone.
3. Open Calculator, clear it and request 12 × 12. Expect 144. Check that the result is unchanged after a duplicate backend event. Verify interruptions, rotation, a system alert and a change of app before sending. A model may split its actions into separate calls.
4. Open Clock with “打开时钟”. Follow with “先停手” during a longer operation. Verify that queued actions do not execute. Repeat with “停止播报” and confirm that only speech stops.
5. The core test `testSlowSourceIsOffTheCriticalPathForOneValidatedLook` injects 120 ms of source latency and times only the look after preparation. Its assertions concern the number of source reads. It does not measure the end-to-end voice experience.

## Following a page through MCP

A compatible client, including Muse if its connector supports this server, can ask for the next screen change. Use Poki's dedicated connector address only in the client's private credential field. Keep its embedded secret out of transcripts, screenshots and logs.

1. Initialize the MCP session, keep the returned session ID and check that `tools/list` includes `follow_ms` under `look`.
2. Call `look` with `{}` while Calculator is open and unlocked.
3. In that same session call `look` with `{"follow_ms":4000}` and press a digit on the phone. Two matching layout probes that differ from the prior read trigger an early return. Check the fresh number in the result. No tap is generated by following.
4. To interrupt the wait, send `notifications/cancelled` with the exact request ID on that session, or close the MCP session. Client support for cancellation varies.

The wait is bounded to 0–4000 ms per call, plus normal device and transport overhead. It uses visible controls, so video or canvas changes alone may go undetected. Use an immediate look for visual verification. A new app, lock, handoff or guarded screen can stop the wait. MCP cannot retrieve the local ChatGPT screen buffer. This feature does not log into Meta AI or add a voice transport to Muse.

## Verification

From the repository root, run the focused core tests with Swift 6.2.

```sh
swift test --package-path native/ios/PokiCore --filter 'VoiceFusion|ScreenFollow|MCPTests|ReadBackoff|WaitUntil|Paste|SettledTree|QuickRead|testOnDeviceVoice|testStoppedUnlock|testOwnerLaunch|testACancelledCall|testEarlyUnlock'
python3 native/ios-app/scripts/benchmark-voice-fusion.py --rounds 20
node --test test/string-catalog.test.mjs
bash native/ios-app/scripts/check-long-task.sh
```

On macOS, run PokiTests including VoiceFastTurnTests, VoiceScreenWindowTests and VoiceModelTests. On a device, check both orientations, denied capture, Stop Sharing during a pending read, locking, action pause, a new call without sharing and cancellation during a wait. Validate a real connector separately from the simulated MCP client.
