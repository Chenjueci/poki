# iPhone Live preview

This branch adds two ways to follow a changing screen. It includes the long-task and speed changes from `6bb3c80`. Build this checkout using [the iPhone build instructions](README.md#build) with Xcode 27.1 or later and regenerate the project. A stock Sato download will not contain these changes.

## ChatGPT sign-in on iOS 27 and later

1. Select ChatGPT as the live voice account in Sato and start a call from the waveform in chat. The controls appear after the microphone and subscription connection are ready. Stop any app-audio sharing session first.
2. Tap **Share Screen**, read the disclosure, then use the iOS display picker. Display capture can include notifications, the keyboard and other apps. Try Calculator first with notifications hidden.
3. Switch to Calculator, ask Sato to read the current number, enter another digit, and promptly ask what changed compared with two seconds ago.
4. Tap **Pause Actions** to block further phone steps and clear sharing. **Resume Actions** allows new requests. Share the screen again if needed. **Stop Sharing** alone leaves the voice call and ordinary phone tools available. **End** ends the call and cancels pending ChatGPT steps. An action already sent can still have taken effect. Verify before retrying.
5. Tap the timer under the action controls to keep the microphone open during complete background silence for **1, 5 or 15 minutes**. The choice applies only to this call. The next call starts at 1 minute. Screen sharing can also continue while waiting if already enabled. A pending server response still times out after 30 seconds of silence in the background. Network loss, system suspension and the provider can end a call sooner.

ScreenCaptureKit supplies display frames on the phone. Sato samples complete frames roughly once per second. For two seconds after sharing starts, a read-ahead request or a phone tool starts, it can sample up to four times a second. Low Power Mode and serious or critical thermal pressure disable bursts. The six-second history has a total JPEG budget of 1,152 KiB, with up to 24 images at 192 KiB each and a maximum long edge of 800 pixels. Under memory pressure from larger JPEGs, Sato drops intermediate frames first. The buffer is separate from Screen History. Locking or blanking the screen, ending the call or stopping sharing invalidates it. The screen recording indicator belongs to iOS.

The ChatGPT voice executor can ask for `look({"recent_seconds":2})` while sharing. It receives at most one earlier image, labeled separately, alongside a successful current read. Available ages are 1–5 seconds. An image expires after six seconds even if a request is still pending. A missing frame is reported as unavailable. Display frames are never pushed continuously to the provider. Clearing the buffer cannot retract an image already sent. Existing read and action tools can still send the current screen without sharing enabled.

## Voice improvements in the fusion branch

This version builds on `587ac58`. The approach draws on [Stardive's voice loop](https://github.com/DanielOu1208/stardive/tree/8fa7fbeda4468e36faa2881e6a627a3ad63b00f9/Core/AgentLoop), licensed under Apache 2.0. Sato uses its existing voice account, approval system and automation driver. There is no additional speech provider, runner or API key to set up.

- **Read ahead during sharing.** A partial Chinese or English instruction can start one speculative screen read while the existing automation session is idle. Chinese prefixes do not require spaces between words. This read cannot start automation, unlock the phone, assign controls or send a tool result. It can hold one local PNG of up to 8 MiB and its element list for up to 700 ms, separate from the rolling display buffer. A real voice look always requests a new picture. Reuse requires identical image bytes, the same app, runner and input generation, an unlocked screen, and a valid sharing ticket. Missing, changed or expired data leads to a regular read. On changing pages a miss can cost extra time.
- **Local navigation.** During a ChatGPT microphone call, try a standalone “向下滚动”, “向上滚动”, “回到主屏幕”, “打开计算器” or “打开时钟”. After the final transcript, Sato can perform one gesture locally without waiting for a model action. Speech still goes through the existing provider. Screen sharing is optional for shortcuts. Compound requests, questions and negations use normal voice processing. A local gesture reserves that command so that a second backend action cannot repeat it. For a scroll, Sato reads and checks the current app first. Eligible targets include Calculator, Clock, WeChat, Notes, Calendar, Reminders, Safari and Settings. A standalone “打开微信” can launch the app. “打开微信给老婆发消息” still follows the contact and task checks. A repeated app launch without a new speech item within 1.2 seconds keeps the existing claim. The app must be installed and allowed. Use Pause Actions to block new gestures.
- **Streamed tools.** ChatGPT's bridge sends complete tool calls. Sato starts the first as it arrives and serializes later requests in arrival order. It rejects incomplete JSON, tracks the last 128 request identities per call to avoid repeating a turn’s input, and discards queued work on pause, interruption, failed delivery or a failed step. An explicit partial stop phrase such as “别动” or “暂停操作” can interrupt the queue before the transcript is complete. “停止” alone waits for the final transcript because “停止播报” asks for silence while actions continue. A gesture already delivered may finish.
- **Calculator.** With Quick Read enabled and the in-process runner, a single owner-voice `do` containing 2–6 numbered Calculator key taps measures the time for a fresh preflight check. Fast reads favor separate taps with intervening screen checks when action protection is enabled. Slower reads favor a single grouped gesture with a 50 ms gap between keys. The choice is made before sending any touch. The keys must be unambiguous and the foreground app and accessibility tree must still match. Only digits, basic arithmetic operators, the decimal point and equals qualify. When the displayed result changes, two matching readings can shorten the 450 ms settle pause. The result needs visual verification. If delivery is uncertain, recheck the display before retrying. Once submitted, the operating system can finish the entire group before stopping. External MCP clients do not use this path.

- **Spoken controls.** The owner can pause with “请你暂时别操作手机”, resume with “咱们接着弄吧”, silence speech with “先别念给我听”, cancel with “这件事不用做了” and check progress with “现在忙到哪一步啦”. The new patterns match a complete utterance. “继续？” leaves the action gate paused. Dictating one of these phrases as a WeChat message must leave the gate unchanged.

### Voice response timing

During a ChatGPT microphone call, expand **Transcript to first input** after a phone action. This measures time from receipt of the final transcript to the first checked input submitted to the driver. The panel separates time before tool dispatch, local checks, and waiting for the tool result. It clears on the next command and at disconnect. Submission can fail or be interrupted. Check the current screen before retrying.

When opening audio is available, the app can also show an approximate interval from microphone activity to the final transcript. It reuses the peak already calculated in the existing audio callback. Four hundred milliseconds of quiet separates activity clusters. Short spikes, stale signals and clusters already used by a previous turn are ignored. Noise, pauses, speaker playback and transport buffering affect this estimate. No extra audio is saved by the timer. The signal never triggers a phone action or cuts off speech.

The subscription path registers phone tools only, so it skips paired Mac discovery. If the call already has opening capture, the first WebRTC offer can be built locally during account and thread preparation. The app waits for successful preparation before applying the offer, starting ICE and exchanging SDP. A retry creates a fresh connection. Other voice account routes keep their tool discovery behavior.

The existing `voice-timing` log includes three events for this path. All stage durations are monotonic milliseconds.

| Event | How to interpret it |
| --- | --- |
| `voice_connected` | Compare `configuration_ms` and `connect_ms` on the first attempt. Retries include additional work. |
| `transcript_final` | `origin` identifies estimated microphone activity, the first partial transcript or final-only timing. Missing stages are omitted. `partial_to_final_ms` includes speech still being spoken. |
| `phone_step` | `final_to_tool_ms` includes any model wait and earlier steps. `tool_to_input_ms` includes checks and queueing. `input_to_ack_ms` ends at the first successful driver receipt. `ack_to_result_ms` can include further inputs and screen checks. `confirmed` uses the existing independent target check. A read-only call can have zero input attempts. |

For each route compare the same app, device temperature and network, separating cold calls from calls already connected. Record time to first input, the first independently verified screen, refusals and duplicate inputs. Test an unpaired phone and an unreachable paired Mac. Try switching apps during a request and ending a call while the account is being prepared.

### On-device comparisons

Install both this build and the Live baseline in turn on the same iPhone. Use the same account, network and language. Repeat each case at least ten times, including a cold session. Compare successful completions, unintended actions, median and 95th percentile time from the end of speech to the first verified change. Keep simulator timings separate from device results.

1. On an unlocked, stable Settings list, say “向下滚动” once. Confirm one scroll. Try “不要向下滚动” and check that no shortcut fires. Check pause, resume and a second identical command with a new speech item.
2. Share the display, ask about the visible page and switch pages while speaking. Check that the reply names the latest page. Repeat with sharing stopped and with a locked phone.
3. Open Calculator, clear it and request 12 × 12. Expect 144. Check that the result is unchanged after a duplicate backend event. Verify interruptions, rotation, a system alert and a change of app before sending. A model may split its actions into separate calls.
4. Open Clock with “打开时钟”. Follow with “先停手” during a longer operation. Verify that queued actions do not execute. Repeat with “停止播报” and confirm that only speech stops.
5. Select 5 minutes, switch away and wait 61 seconds while idle. Check the microphone indicator and return to the app. End the call. Start another call, confirm the default shows 1 minute and verify it closes after complete background silence. Repeat with 15 minutes, recording any system interruptions.
6. With screen sharing enabled, request a previous view of a changing stopwatch during active use, then repeat with Low Power Mode. Compare reported frame ages and inspect CPU, memory and thermal state in Instruments. A request still receives at most one historical frame.
7. The core test `testSlowSourceIsOffTheCriticalPathForOneValidatedLook` injects 120 ms of source latency and times only the look after preparation. Its assertions concern the number of source reads. The separate grouped keypad benchmark injects 45 ms per tree read to exercise the slower path. It does not measure the end-to-end voice experience.

## Following a page through MCP

A compatible client, including Muse if its connector supports this server, can ask for the next screen change. Use Sato's dedicated connector address only in the client's private credential field. Keep its embedded secret out of transcripts, screenshots and logs.

1. Initialize the MCP session, keep the returned session ID and check that `tools/list` includes `follow_ms` under `look`.
2. Call `look` with `{}` while Calculator is open and unlocked.
3. In that same session call `look` with `{"follow_ms":4000}` and press a digit on the phone. Two matching layout probes that differ from the prior read trigger an early return. Check the fresh number in the result. No tap is generated by following.
4. To interrupt the wait, send `notifications/cancelled` with the exact request ID on that session, or close the MCP session. Client support for cancellation varies.

The wait is bounded to 0–4000 ms per call, plus normal device and transport overhead. It uses visible controls, so video or canvas changes alone may go undetected. Use an immediate look for visual verification. A new app, lock, handoff or guarded screen can stop the wait. MCP cannot retrieve the local ChatGPT screen buffer. This feature does not log into Meta AI or add a voice transport to Muse.

## Verification

From the repository root, run the focused core tests with Swift 6.2.

```sh
swift test --package-path native/ios/SatoCore --filter 'VoiceFusion|ScreenFollow|MCPTests|ReadBackoff|WaitUntil|Paste|SettledTree|QuickRead|testOnDeviceVoice|testStoppedUnlock|testOwnerLaunch|testACancelledCall|testEarlyUnlock'
python3 native/ios-app/scripts/benchmark-voice-fusion.py --rounds 20
node --test test/string-catalog.test.mjs
bash native/ios-app/scripts/check-long-task.sh
```

On macOS, run SatoTests including VoiceFastTurnTests, VoiceScreenWindowTests and VoiceModelTests. On a device, check both orientations, denied capture, Stop Sharing during a pending read, locking, action pause, a new call without sharing and cancellation during a wait. Validate a real connector separately from the simulated MCP client.

## Personal commands and WeChat lookup

The home page has shortcuts for live voice and **WeChat names**. The same name editor is available under Settings. This is an on-device preference for Chinese owner requests in chat or voice. It does not import Contacts, infer relationships from private messages, or expose a new external MCP tool. Names are stored in this app's local preferences. A matching search name may appear in a model request, a screenshot, WeChat, or task history. Removing a preference cannot erase earlier copies.

1. Give the intended individual a distinct WeChat remark. Enter the exact chat title in the matching row, including emoji and spaces. Each row describes one person. The default terms are search suggestions and are never evidence of a person's identity.
2. Say “打开微信给老婆发消息”. The phone tool guides the model through WeChat search and checks numbered targets. Without a saved name it tries the requested label and up to two related labels, including “女朋友”. If needed, say “备注是小满” to clarify the name for the current lookup. Only the settings editor saves a name.
3. If no body was provided, give one with “就说明天见”. Include “先别发送” to keep a draft. The local lookup requires a matching title and an explicit name before composing. An unconfirmed recipient, multiple contacts, stale results, or an unreadable text field can stop the task. A send requires the typed draft to appear in the current input and a separate numbered send button. Existing approvals still apply. No automatic retry follows a send attempt.
4. Test negation, a corrected shortcut (“打开时钟，不对，改成计算器”), a quoted command, and a two-step request. Normal model processing handles compound tasks. A search on a particular WeChat version depends on its accessible controls. Test both light and dark mode, real screen changes and network interruptions with a test account before relying on it.

## Predictive speech evaluation

[Earlybird-29M](https://huggingface.co/sahilmahendrakar/Earlybird-29M) is an English ASR model with a custom 4-bit loader. The app does not embed its weights or route Chinese speech through it. The ChatGPT transcript handler accepts optional whole-hypothesis replacement and confidence fields when supplied. Low-confidence hypotheses cannot start a speculative screen read. Rewrites can revoke it. Normal providers may omit these fields. Voice navigation requires a final owner utterance, and explicit stop phrases can still interrupt a task.

The optional offline evaluation uses 12 synthetic English phrases. It requires FFmpeg with flite, CPU PyTorch, Transformers and SoundFile. The script checks the reference loader and weights by SHA-256. No phone, user recordings or account are involved.

```sh
hf download sahilmahendrakar/Earlybird-29M --revision b24d6bd6b92ab2a0ef31e438b775662d495c0860 --local-dir /tmp/earlybird-model
python3 native/ios-app/scripts/benchmark-earlybird.py /tmp/earlybird-model > earlybird-results.json
```

Run PersonalCommandTests, VoiceFastTurnTests, VoiceScreenWindowTests, VoiceUtteranceGoalTests and VoiceModelTests in the iOS test host. Test with and without a saved remark, including duplicate names and a failed read before sending.

## Interrupt a voice task and come back

Sato remembers two interrupted tasks during the call. The [NaivePilot demo](https://x.com/naiveailab/status/2133075433205948916) illustrates two nested interruptions. This implementation uses Sato's own voice task tracker and phone tools. Returning to an earlier task requires an explicit owner request.

1. Start a draft with “打开微信给老婆发消息说晚安，先别发送”.
2. Say “插个队，打开计算器”, then “先帮我打开时钟”. On the iOS 27 ChatGPT call controls, the paused task count should reach two.
3. Say “回到上一个任务” to return to Calculator. Repeat to return to the WeChat draft. “继续” stays on the current task. “别做了” drops the return list. Ending the call also clears the list.
4. Check that pending approval blocks a switch and that a third interruption does not displace a paused task. The explicit English equivalents are “do this first, open Calculator” and “back to the previous task”.

After a switch, the model must request a fresh screen. Verify the foreground app, read again after reopening the target, and recheck the WeChat title. The previous screen's numbered elements cannot authorize the next input. An in-flight write may already have reached the phone. An interrupted write stays uncertain and must not be replayed. Switching retains the original draft constraints and an explicit remark supplied for that task. Test with VoiceTaskSwitchTests and repeat on a phone with a test account before relying on the behavior.
