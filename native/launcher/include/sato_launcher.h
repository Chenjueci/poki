// SatoLauncher: gets the WebDriverAgent runner up on this phone and keeps it up; pairs the phone with
// itself (iOS 27). docs/ios-core.md §3. Every string passed in is UTF-8 and only read during the call;
// event strings are valid only during the callback, which runs on a launcher thread.
#ifndef SATO_LAUNCHER_H
#define SATO_LAUNCHER_H

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct SatoLauncher SatoLauncher;
typedef struct SatoPairing SatoPairing;
typedef void (*sato_event_cb)(void *context, const char *event_json);

// config_json: {"device_address": "10.7.0.1", "pairing_file": "...", "host_name": "Sato",
//   "ddi_dir": "...", "runner_bundle": null, "wda_host": "127.0.0.1", "wda_port": 8100}
// Events: {"state": "idle|connecting|pairing|mounting_ddi|launching|running|waiting_network|failed",
//   "attempt": n, "since_ms": n, "pairing": "remote|lockdown", "ios": "...", "runner": "...",
//   "detail": "...", "fix": "..."}
SatoLauncher *sato_launcher_new(const char *config_json, sato_event_cb cb, void *context);
int32_t sato_launcher_start(SatoLauncher *launcher);
void sato_launcher_restart(SatoLauncher *launcher);
void sato_launcher_stop(SatoLauncher *launcher);
char *sato_launcher_status(SatoLauncher *launcher);
void sato_launcher_free(SatoLauncher *launcher);
void sato_string_free(char *text);
// The phone's remote pairing port, as found in Bonjour (_remotepairing._tcp): iOS moves the service
// off 49152 when it starts it again. Every later connection goes there. 0 means 49152.
void sato_set_remote_pairing_port(uint16_t port);
// true while the app looks for a moved remote pairing port in Bonjour: only then is a refused
// connection reported as a moved port (code "pairing_port"). false: handled as before.
void sato_set_pairing_port_search(bool searching);

// config_json: {"host_name": "Sato", "out_path": "...", "identity_path": "..."}
// Events: {"event": "advertise", "service_type": "_remotepairing-pairable-host._tcp", "instance": "...",
//   "port": n, "txt": {...}} (publish it with Bonjour), {"event": "pin", "pin": "123456"},
//   {"event": "paired", "path": "..."}, {"event": "failed", "detail": "..."}
SatoPairing *sato_pair_start(const char *config_json, sato_event_cb cb, void *context);
void sato_pair_cancel(SatoPairing *pairing);

// Sato keeps its own signing (native/launcher/src/signer.rs, Sato Setup's core). The vault is the
// app's Keychain: get returns a malloc'd base64 string (freed by the library) or NULL; set and
// delete return 0 on success. Install it once at launch, before the first call.
typedef char *(*sato_vault_get_cb)(void *context, const char *name);
typedef int32_t (*sato_vault_set_cb)(void *context, const char *name, const char *value_base64);
typedef int32_t (*sato_vault_delete_cb)(void *context, const char *name);
int32_t sato_signer_set_vault(sato_vault_get_cb get, sato_vault_set_cb set, sato_vault_delete_cb del, void *context);

// request_json: {"op": "configure|status|sign_in|finish_sign_in|sign_out|teams|choose_team|
//   set_anisette|set_channel|import_identity|check_update|udid|prepare|install", ...}.
// Events: {"event": "progress", "progress": {...}} while it runs, then one
// {"event": "result", "ok": true, "value": ...} or {"event": "result", "ok": false, "error": "...", "code": "..."}.
// Returns -1 when the request is unreadable (no events follow), else 0.
int32_t sato_signer_call(const char *request_json, sato_event_cb cb, void *context);

// iPhone History tests (native/launcher/src/history.rs): the screen read as text through the
// accessibility audit service, on a tunnel of its own and with no XCTest session.
// request_json: {"op": "read_once", "device_address": "10.7.0.1", "pairing_file": "...",
//   "host_name": "Sato", "include_text": false} or {"op": "run", ..., "interval_ms": 30000,
//   "duration_s": 1800}. Use "continuous": true to read until canceled.
// Events: {"event": "progress", "progress": {"n", "at_s", "ok", "ms", "elements", "app", "changed"}}
// for every round of a run (with "look": "same" or "skipped" when the round found the app in
// front and read no screen, and "cost_ms": what the round asked of the phone), then one {"event": "result", "ok": true, "value": {...}} or
// {"event": "result", "ok": false, "error": "...", "fix": "...", "code": "..."}.
// With "direct_points" and "watch": true a run listens to the phone's own notices of the app in
// front and to its frame counts, and they say when a round is made: its line then carries "due"
// ("arrived", "woke", "pace", "safety" or "blind"), and progress lines {"event": "watch", ...} and
// {"event": "frames", ...} say what the phone sends.
// Returns -1 when the request is unreadable (no events follow), else 0.
int32_t sato_history_call(const char *request_json, sato_event_cb cb, void *context);
// Ends the run in progress; it answers with what it measured so far.
void sato_history_cancel(void);
/* Says which apps' screens the history run reads: {"skip": [bundle ids never kept], "only": [the
   only bundle ids kept, or null for every app not skipped]}. A screen that would not be kept is
   not read at all. Holds for the run in progress and the runs to come. -1 when unreadable. */
int32_t sato_history_policy(const char *lists_json);
/// Holds (true) or lets go (false) the reads of the history run in progress; its tunnel stays open.
void sato_history_pause(bool on);
/* Makes the history run try its tunnel five times a second for the coming seconds, while it has none. */
void sato_history_hurry(uint32_t seconds);
/* Asks the history run to look at its tunnel now. The run answers with one progress line that
   carries the number returned here as "check" and "event": "alive", "dead" or "none". With
   replace, a tunnel that does not answer is given up and a new one tried at once. A run also
   sends {"event": "open", "ms", "tries", "after_ms"} when its tunnel opens and
   {"event": "lost", "error"} when it gives one up. */
uint64_t sato_history_check(bool replace);

#ifdef __cplusplus
}
#endif

#endif
