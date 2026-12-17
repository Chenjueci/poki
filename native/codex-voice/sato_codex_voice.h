#ifndef SATO_CODEX_VOICE_H
#define SATO_CODEX_VOICE_H

#include <stdbool.h>

typedef void (*SatoCodexEvent)(const char *message);

bool sato_codex_start(const char *home, SatoCodexEvent event);
bool sato_codex_send(const char *message);

#endif
