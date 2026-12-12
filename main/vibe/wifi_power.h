#pragma once
#include <stdbool.h>
#include <stdint.h>

typedef enum {
    V_WIFI_POWER_UNCHANGED, V_WIFI_POWER_MODEM, V_WIFI_POWER_AWAKE, V_WIFI_POWER_STANDBY
} vibe_wifi_power_action_t;
typedef struct {
    vibe_wifi_power_action_t mode;
    bool access_point;
} vibe_wifi_power_t;

#define VIBE_WIFI_STANDBY_FRESH_MS 4500u

/* Only extend the listen interval for an authenticated unicast path. Fall
 * back to DTIM reception for discovery and when the peer goes quiet. */
static inline bool vibe_wifi_standby(bool blank,bool connected,uint64_t now,uint64_t seen) {
    return blank && connected && seen && now>=seen && now-seen<VIBE_WIFI_STANDBY_FRESH_MS;
}

/* Recheck DTIM fallback before the six-second link expiry, even when
 * there is no incoming traffic to wake the network worker. */
static inline unsigned vibe_wifi_idle_wait(unsigned wait_ms,uint64_t now,uint64_t seen) {
    if (!vibe_wifi_standby(true,true,now,seen)) return wait_ms;
    unsigned remaining=VIBE_WIFI_STANDBY_FRESH_MS-(unsigned)(now-seen);
    return remaining<wait_ms?remaining:wait_ms;
}

/* Use the slower owner interval only after an uninterrupted, healthy
 * dual-link standby. The worker checks this on existing traffic only. */
typedef struct {
    uint64_t since;
    uint32_t generation;
    uint16_t handle;
} vibe_dual_idle_t;

static inline bool vibe_dual_idle_ready(vibe_dual_idle_t *s,bool eligible,uint64_t now,
                                        uint32_t generation,uint16_t handle) {
    if (!eligible || !generation || handle==UINT16_MAX) {
        s->since=0;
        return false;
    }
    if (!s->since || now<s->since || s->generation!=generation || s->handle!=handle)
        *s=(vibe_dual_idle_t){now,generation,handle};
    return now-s->since>=30000;
}

/* Coexistence scheduling is separate from Wi-Fi modem sleep. A degraded
 * second path must never change the connection, lease or media ownership. */
typedef struct {
    uint64_t retry_at,hold_until;
    bool known,enabled,failed_target;
} vibe_coex_power_t;

static inline bool vibe_coex_target(vibe_coex_power_t *s,uint64_t now,bool standby,
                                    bool dual_fresh) {
    if (s->enabled && !dual_fresh && now>=s->hold_until) s->hold_until=now+60000;
    return standby && dual_fresh && now>=s->hold_until;
}
static inline bool vibe_coex_due(const vibe_coex_power_t *s,uint64_t now,bool target) {
    if (s->known && s->enabled==target) return false;
    return target!=s->failed_target || now>=s->retry_at;
}
static inline void vibe_coex_result(vibe_coex_power_t *s,uint64_t now,bool target,bool ok) {
    if (ok) {
        s->known=true;s->enabled=target;s->retry_at=0;
    } else {
        /* A failed enable must not postpone a subsequent media restore. */
        s->known=false;s->failed_target=target;s->retry_at=now+(target?30000:2000);
        if (target) s->hold_until=now+30000;
    }
}

/* The voice repair tail and radio can overlap. Neither can downgrade the
 * other. The caller only commits a transition after SDK acknowledgement. */
static inline vibe_wifi_power_action_t vibe_wifi_power_next(vibe_wifi_power_t *state,
        bool started,bool access_point,bool voice,bool radio,bool standby) {
    if (!started) {state->mode=V_WIFI_POWER_UNCHANGED;return V_WIFI_POWER_UNCHANGED;}
    vibe_wifi_power_action_t mode=voice || radio ? V_WIFI_POWER_AWAKE :
        standby && !access_point ? V_WIFI_POWER_STANDBY : V_WIFI_POWER_MODEM;
    if (state->mode==mode && state->access_point==access_point) return V_WIFI_POWER_UNCHANGED;
    *state=(vibe_wifi_power_t){.mode=mode,.access_point=access_point};
    return mode;
}
