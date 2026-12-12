#pragma once
#include "wifi_profiles.h"
#include <string.h>

typedef struct {
    bool pending,round_done;
    unsigned attempt,round;
    uint64_t due,started,quiet_due;
} vibe_wifi_retry_t;
static inline void vibe_wifi_retry_reset(vibe_wifi_retry_t *r,uint64_t now) {
    *r=(vibe_wifi_retry_t){.due=now};
}
static inline void vibe_wifi_retry_failed(vibe_wifi_retry_t *r,uint64_t now,unsigned count) {
    r->pending=false;r->quiet_due=0;
    if (++r->attempt>=count) {
        r->attempt=0;r->round_done=true;
        r->due=now+vibe_wifi_retry_delay_ms(r->round);
        if (r->round<4) r->round++;
        else r->quiet_due=now+180000;
    } else r->due=now+500;
}
static inline bool vibe_wifi_retry_timeout(const vibe_wifi_retry_t *r,uint64_t now,bool associated) {
    /* Association and DHCP are separate phases. Keep an associated AP long
     * enough for a slow DHCP server, while bounding a dead lease attempt. */
    return r->pending && now>=r->started && now-r->started>=(associated?45000u:15000u);
}
/* Delay only a new scan round while BLE already reaches the owner. Keep
 * the original deadline so waking or losing BLE cancels the extra wait. */
static inline uint64_t vibe_wifi_retry_at(const vibe_wifi_retry_t *r,bool quiet_ble) {
    return quiet_ble && r->quiet_due>r->due ? r->quiet_due : r->due;
}
static inline bool vibe_wifi_retry_due(const vibe_wifi_retry_t *r,uint64_t now,unsigned count,bool quiet_ble) {
    return count && !r->pending && now>=vibe_wifi_retry_at(r,quiet_ble);
}
static inline unsigned vibe_wifi_retry_wait(const vibe_wifi_retry_t *r,uint64_t now,bool quiet_ble,unsigned wait) {
    if (r->pending) return wait>1000?1000:wait;
    uint64_t due=vibe_wifi_retry_at(r,quiet_ble);
    if (due<=now) return 1;
    return due-now<wait?(unsigned)(due-now):wait;
}
static inline void vibe_wifi_retry_started(vibe_wifi_retry_t *r,uint64_t now) {
    r->pending=true;r->started=now;
}
/* Delayed events from the previous SSID cannot invalidate a newer link. */
static inline bool vibe_wifi_disconnect_relevant(const char *target,const uint8_t *ssid,
                                                size_t length,bool associated) {
    if (associated) return false;
    if (!ssid || !length) return true; /* Driver did not identify the failed AP. */
    return length<=32 && strlen(target)==length && !memcmp(target,ssid,length);
}
