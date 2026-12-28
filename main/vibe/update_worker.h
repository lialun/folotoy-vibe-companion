#pragma once
#include "update.h"
#include "esp_err.h"

// Controller, before starting other tasks, then after rendering the main UI.
void vibe_update_boot(void);
void vibe_update_health(bool services_ready,bool rendered);
// Network task owns BLE teardown and restoration. True means TLS owns the radio budget.
bool vibe_update_poll(esp_err_t (*pause_ble)(void),bool *restore_ble);
// Controller under v_mutex. Only the physical settings page dispatches actions.
void vibe_update_action(unsigned actions);
void vibe_update_tick(uint64_t now);
void vibe_update_receive(uint32_t nonce,const char *version,const char *sha,uint32_t size);
bool vibe_weather_active_locked(void);
