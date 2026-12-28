#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

/* Controller-owned. Requests are authenticated and bound to a boot/owner
 * generation before they reach this table. Only remember UUIDs and replies,
 * never a request containing a token. Protect writes from read/stream churn. */
enum {
    V_CONTROL_PROTECTED=12, V_CONTROL_SLOTS=20,
    V_CONTROL_TTL=30000, V_CONTROL_CACHE=2304
};
typedef enum {
    V_CTL_NONE, V_CTL_CONFIG_SET, V_CTL_UNPAIR, V_CTL_POWER_RESET,
    V_CTL_COMPUTERS_SET, V_CTL_COMPUTERS_REMOVE, V_CTL_COMPUTERS_IDENTIFY,
    V_CTL_RADIO_BEGIN, V_CTL_RADIO_COMMIT, V_CTL_RADIO_ABORT,
    V_CTL_CONFIG_GET, V_CTL_COMPUTERS_GET, V_CTL_POWER_GET,
    V_CTL_RADIO_GET, V_CTL_RADIO_PUT, V_CTL_QUOTA_GET, V_CTL_QUOTA_CACHE,
    V_CTL_QUOTA_CLEAR, V_CTL_WEATHER, V_CTL_FIRMWARE
} vibe_control_op_t;

static inline vibe_control_op_t vibe_control_op(const char *type) {
    static const char *const names[]={
        NULL,"config.set","pc.unpair","power.reset",
        "computers.set","computers.remove","computers.identify",
        "radio.begin","radio.commit","radio.abort",
        "config.get","computers.get","power.get",
        "radio.get","radio.put","quota.get","quota.cache",
        "quota.clear","weather.cache","firmware.result"
    };
    if (type) for (unsigned i=1;i<sizeof(names)/sizeof(names[0]);i++)
        if (!strcmp(type,names[i])) return (vibe_control_op_t)i;
    return V_CTL_NONE;
}
static inline const char *vibe_control_event(vibe_control_op_t op) {
    switch(op) {
    case V_CTL_CONFIG_SET:case V_CTL_CONFIG_GET:case V_CTL_UNPAIR:return "config.reply";
    case V_CTL_POWER_GET:case V_CTL_POWER_RESET:return "power.reply";
    case V_CTL_COMPUTERS_SET:case V_CTL_COMPUTERS_GET:
    case V_CTL_COMPUTERS_IDENTIFY:case V_CTL_COMPUTERS_REMOVE:return "computers.reply";
    case V_CTL_RADIO_BEGIN:case V_CTL_RADIO_PUT:case V_CTL_RADIO_GET:
    case V_CTL_RADIO_COMMIT:case V_CTL_RADIO_ABORT:return "radio.reply";
    case V_CTL_QUOTA_CACHE:case V_CTL_QUOTA_CLEAR:case V_CTL_QUOTA_GET:return "quota.reply";
    case V_CTL_WEATHER:return "weather.reply";
    case V_CTL_FIRMWARE:return "firmware.reply";
    default:return NULL;
    }
}
static inline bool vibe_control_uuid(const char *s,uint8_t out[16]) {
    if (!s || strlen(s)!=36) return false;
    unsigned digits=0;
    for (unsigned i=0;i<36;i++) {
        if (i==8 || i==13 || i==18 || i==23) { if (s[i]!='-') return false;continue; }
        unsigned v=(uint8_t)s[i];
        if (v>='0' && v<='9') v-='0';
        else if (v>='A' && v<='F') v=v-'A'+10;
        else if (v>='a' && v<='f') v=v-'a'+10;
        else return false;
        if (digits&1) out[digits/2]|=(uint8_t)v;
        else out[digits/2]=(uint8_t)(v<<4);
        digits++;
    }
    return true;
}
typedef struct {
    uint8_t key[16];
    uint32_t at;
    vibe_control_op_t op;
    char *reply;
} vibe_control_entry_t;
typedef struct {
    vibe_control_entry_t slots[V_CONTROL_SLOTS];
    uint32_t owner;
    size_t bytes;
} vibe_control_t;
static inline void vibe_control_free(vibe_control_t *state,vibe_control_entry_t *entry) {
    if (entry->reply) {
        state->bytes-=strlen(entry->reply)+1;
        free(entry->reply);entry->reply=NULL;
    }
}
static inline void vibe_control_expire(vibe_control_t *state,uint32_t owner,uint32_t now) {
    for (unsigned i=0;i<V_CONTROL_SLOTS;i++) {
        vibe_control_entry_t *entry=&state->slots[i];
        if (entry->op && (state->owner!=owner || now-entry->at>=V_CONTROL_TTL)) {
            vibe_control_free(state,entry);
            entry->op=V_CTL_NONE;
        }
    }
    state->owner=owner;
}
/* NULL means reject without executing. A replay whose response was evicted
 * must still never repeat a reset, NVS write or destructive operation. */
static inline vibe_control_entry_t *vibe_control_begin(vibe_control_t *state,uint32_t owner,
        uint32_t now,vibe_control_op_t op,const char *id,bool *duplicate) {
    uint8_t key[16];
    *duplicate=false;
    if (!owner || !op || !vibe_control_uuid(id,key)) return NULL;
    vibe_control_expire(state,owner,now);
    bool protect=op<=V_CTL_RADIO_ABORT;
    vibe_control_entry_t *slot=NULL;
    for (unsigned i=0;i<V_CONTROL_SLOTS;i++) {
        vibe_control_entry_t *entry=&state->slots[i];
        if (entry->op && !memcmp(entry->key,key,sizeof(key))) {
            *duplicate=true;
            return entry->op==op?entry:NULL;
        }
        if ((i<V_CONTROL_PROTECTED)!=protect) continue;
        if (!entry->op || (!protect && (!slot || (slot->op && now-entry->at>now-slot->at)))) slot=entry;
    }
    if (!slot) return NULL;
    vibe_control_free(state,slot);
    memcpy(slot->key,key,sizeof(key));slot->at=now;slot->op=op;
    return slot;
}
static inline void vibe_control_remember(vibe_control_t *state,vibe_control_entry_t *entry,const char *reply) {
    if (!entry || !reply || entry->reply) return;
    size_t size=strlen(reply)+1;
    if (size>V_CONTROL_CACHE) return;
    while (size+state->bytes>V_CONTROL_CACHE) {
        vibe_control_entry_t *oldest=NULL;
        for (unsigned i=0;i<V_CONTROL_SLOTS;i++) {
            vibe_control_entry_t *e=&state->slots[i];
            if (e->reply && (!oldest || entry->at-e->at>entry->at-oldest->at)) oldest=e;
        }
        if (!oldest) return;
        vibe_control_free(state,oldest);
    }
    entry->reply=malloc(size);
    if (entry->reply) { memcpy(entry->reply,reply,size);state->bytes+=size; }
}
