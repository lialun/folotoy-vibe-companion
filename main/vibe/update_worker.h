#pragma once
#include "update.h"
#include "esp_err.h"

// Controller, before starting other tasks, then after rendering the main UI.
void vibe_update_boot(void);
void vibe_update_health(bool services_ready,bool rendered);
// True reserves the transfer budget. Only legacy direct HTTPS needs BLE teardown.
bool vibe_update_poll(esp_err_t (*pause_ble)(void),bool *restore_ble);
// Controller under v_mutex. Only the physical settings page dispatches actions.
void vibe_update_action(unsigned actions);
void vibe_update_tick(uint64_t now);
bool vibe_update_receive(uint32_t nonce,const char *version,const char *sha,uint32_t size,bool relay);
// Only from an authenticated endpoint after the network locks are released.
void vibe_update_chunk(const uint8_t *packet,size_t n,uint32_t generation);
bool vibe_weather_active_locked(void);
