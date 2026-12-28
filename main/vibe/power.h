#pragma once
#include "esp_err.h"
#include <stdbool.h>
#include <stdint.h>
esp_err_t vibe_power_init(void);
void vibe_power_screen(bool awake);
void vibe_power_voice(uint64_t began_ms, uint64_t captured_ms);
void vibe_power_radio(bool active);
/* Caller frees the bounded JSON string. Reading/resetting never writes Flash. */
char *vibe_power_reply(const char *id,bool reset,uint32_t boot,uint32_t owner);
