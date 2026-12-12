#pragma once
#include <stdbool.h>
#include <stdint.h>
/* Link procedures share the controller with DLE, PHY and encryption. Defer the
 * first parameter request; an accepted command is not a completed negotiation.
 * Timeout units below are the BLE-defined 10 ms units. No permanent timer. */
#define VIBE_BLE_PARAMETER_ATTEMPTS 4
#define VIBE_BLE_MIN_SUPERVISION 200
#define VIBE_BLE_SUPERVISION 600
#define VIBE_BLE_PARAMETER_WAIT_MS 5000
#define VIBE_BLE_STREAM_INTERVAL 12 /* 1.25 ms units: 15 ms. */
#define VIBE_BLE_IDLE_MIN_INTERVAL 12 /* 15 ms. */
#define VIBE_BLE_IDLE_MAX_INTERVAL 24 /* 30 ms. */
/* Blanked screen only. Do not skip events: the first press can start
 * transmitting before a shorter interval has been negotiated. */
#define VIBE_BLE_STANDBY_MIN_INTERVAL 24 /* 30 ms */
#define VIBE_BLE_STANDBY_MAX_INTERVAL 36 /* 45 ms */
#define VIBE_BLE_DUAL_MIN_INTERVAL 36 /* 45 ms */
#define VIBE_BLE_DUAL_MAX_INTERVAL 48 /* 60 ms */
#define VIBE_BLE_IDLE_LATENCY 0
#define VIBE_BLE_IDLE_HOLD_MS 1000
/* Apple-compatible bounds: max interval * (latency+1) <= 2 s and
 * 3 * that interval < supervision timeout. Streaming never uses latency. */
_Static_assert(VIBE_BLE_DUAL_MAX_INTERVAL*5*(VIBE_BLE_IDLE_LATENCY+1)<=8000,"Idle event spacing must remain bounded");
_Static_assert(VIBE_BLE_DUAL_MAX_INTERVAL*5*(VIBE_BLE_IDLE_LATENCY+1)*3<VIBE_BLE_SUPERVISION*40,"Supervision must cover peripheral latency");

typedef struct {
    uint64_t due,settle_until;
    uint8_t attempts;
    bool waiting,streaming,requested_streaming,relax,restore_idle;
    uint8_t standby,requested_standby;
} vibe_ble_parameters_t;
enum { V_BLE_VISIBLE=0,V_BLE_BLANK=1,V_BLE_QUIET_DUAL=2 };
/* A single atomic word carries the owner's handle and the newest intent
 * across the network / NimBLE boundary. Observers never inherit owner rates. */
#define V_BLE_STREAM_FLAG (1u<<16)
#define V_BLE_BLANK_FLAG (1u<<17)
#define V_BLE_DUAL_FLAG (1u<<18)
static inline unsigned vibe_ble_intent(bool active,uint16_t handle,bool blank,bool dual) {
    if (active) return V_BLE_STREAM_FLAG|handle;
    if (!blank) return UINT16_MAX;
    if (dual && handle!=UINT16_MAX) return V_BLE_BLANK_FLAG|V_BLE_DUAL_FLAG|handle;
    return V_BLE_BLANK_FLAG|UINT16_MAX;
}
static inline uint16_t vibe_ble_interval_min(const vibe_ble_parameters_t *p) {
    if (p->streaming) return VIBE_BLE_STREAM_INTERVAL;
    if (p->standby==V_BLE_QUIET_DUAL) return VIBE_BLE_DUAL_MIN_INTERVAL;
    return p->standby ? VIBE_BLE_STANDBY_MIN_INTERVAL : VIBE_BLE_IDLE_MIN_INTERVAL;
}
static inline uint16_t vibe_ble_interval_max(const vibe_ble_parameters_t *p) {
    if (p->streaming) return VIBE_BLE_STREAM_INTERVAL;
    if (p->standby==V_BLE_QUIET_DUAL) return VIBE_BLE_DUAL_MAX_INTERVAL;
    return p->standby ? VIBE_BLE_STANDBY_MAX_INTERVAL : VIBE_BLE_IDLE_MAX_INTERVAL;
}
static inline void vibe_ble_parameters_start(vibe_ble_parameters_t *s,uint64_t now) {
    *s=(vibe_ble_parameters_t){.due=now+1000,.settle_until=now+1000,.relax=true};
}
static inline void vibe_ble_parameters_mode(vibe_ble_parameters_t *s,uint64_t now,bool active,uint8_t standby) {
    if(active)standby=V_BLE_VISIBLE;
    if(s->streaming==active && s->standby==standby)return;
    /* Retain the upper bound across busy retries when leaving standby. */
    s->restore_idle=s->standby && !active && !standby;
    s->streaming=active;s->standby=standby;s->relax=!active;s->attempts=0;
    /* An accepted procedure must finish before the newest intent is issued. */
    if(!s->waiting) {
        s->due=now+(active?1:VIBE_BLE_IDLE_HOLD_MS);
        if(s->due<s->settle_until)s->due=s->settle_until;
    }
}
static inline void vibe_ble_apply_intent(vibe_ble_parameters_t *p,uint64_t now,uint16_t handle,unsigned intent) {
    bool owner=handle==(uint16_t)intent;
    uint8_t standby=owner && (intent&V_BLE_DUAL_FLAG) ? V_BLE_QUIET_DUAL :
        (intent&V_BLE_BLANK_FLAG) ? V_BLE_BLANK : V_BLE_VISIBLE;
    vibe_ble_parameters_mode(p,now,owner && (intent&V_BLE_STREAM_FLAG),standby);
}
static inline bool vibe_ble_parameters_changed(const vibe_ble_parameters_t *s) {
    return s->requested_streaming!=s->streaming || s->requested_standby!=s->standby;
}
static inline void vibe_ble_parameters_observe(vibe_ble_parameters_t *s,uint64_t now,int status,uint16_t timeout) {
    /* An unsolicited update cannot acknowledge an intent still queued after
     * a busy result. The next due check can adopt its actual parameters. */
    if(!s->waiting && s->due)return;
    s->waiting=false;
    if(vibe_ble_parameters_changed(s)) {
        s->attempts=0;s->due=now+(s->streaming?1:VIBE_BLE_IDLE_HOLD_MS);
        if(s->due<s->settle_until)s->due=s->settle_until;
        return;
    }
    /* A valid central-selected fallback is final, even if it kept 30 ms.
     * Do not fight its power policy or reconnect to force the requested rate. */
    if ((!status && timeout>=VIBE_BLE_MIN_SUPERVISION) || s->attempts>=VIBE_BLE_PARAMETER_ATTEMPTS) {
        s->relax=false;s->due=0;return;
    }
    unsigned shift=s->attempts?s->attempts-1:0;
    s->due=now+(1000u<<shift);
}
static inline bool vibe_ble_parameters_due(vibe_ble_parameters_t *s,uint64_t now,uint16_t interval,uint16_t latency,uint16_t timeout) {
    if (!s->due || now<s->due) return false;
    s->waiting=false;
    if(vibe_ble_parameters_changed(s))s->attempts=0;
    bool suitable;
    if (s->streaming) suitable=interval>0 && interval<=VIBE_BLE_STREAM_INTERVAL && latency==0;
    else if (s->standby) suitable=interval==vibe_ble_interval_max(s) && latency==VIBE_BLE_IDLE_LATENCY;
    else if (s->restore_idle) suitable=interval>=VIBE_BLE_IDLE_MIN_INTERVAL &&
        interval<=VIBE_BLE_IDLE_MAX_INTERVAL && latency==VIBE_BLE_IDLE_LATENCY;
    else suitable=!s->relax || (interval>=VIBE_BLE_IDLE_MAX_INTERVAL && latency==VIBE_BLE_IDLE_LATENCY);
    s->requested_streaming=s->streaming;s->requested_standby=s->standby;
    if(suitable && timeout>=VIBE_BLE_MIN_SUPERVISION){s->relax=false;s->due=0;return false;}
    if (s->attempts>=VIBE_BLE_PARAMETER_ATTEMPTS) {s->due=0;return false;}
    ++s->attempts;s->waiting=true;
    s->due=now+VIBE_BLE_PARAMETER_WAIT_MS;return true;
}
