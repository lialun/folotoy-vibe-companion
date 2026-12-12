#pragma once
#include "cJSON.h"
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

/* Only compare the current Mac status format, after normal authentication
 * and route renewal. Unknown/legacy shapes keep both complete replies. */
typedef struct {
    uint32_t epoch;
    int16_t tz;
    uint8_t heartbeat,formats,flags;
} vibe_status_stamp_t;

static inline bool vibe_status_number(const cJSON *object,const char *key,int64_t low,int64_t high,int64_t *out) {
    const cJSON *v=cJSON_GetObjectItemCaseSensitive(object,key);
    if (!cJSON_IsNumber(v) || !(v->valuedouble>=low && v->valuedouble<=high)) return false;
    *out=(int64_t)v->valuedouble;
    return (double)*out==v->valuedouble;
}

static inline bool vibe_status_stamp(const cJSON *o,vibe_status_stamp_t *stamp) {
    static const char *const versions[]={"voiceV2","voiceRepair","voiceReady","voiceInterleave","voiceFeedback"};
    const cJSON *primary=cJSON_GetObjectItemCaseSensitive(o,"primaryTransport");
    const cJSON *audio=cJSON_GetObjectItemCaseSensitive(o,"audioReady");
    const cJSON *key=cJSON_GetObjectItemCaseSensitive(o,"hotkeyReady");
    int64_t epoch,tz,heartbeat,formats,version;
    if (!cJSON_IsString(primary) || (strcmp(primary->valuestring,"wifi") && strcmp(primary->valuestring,"bluetooth")) ||
        !cJSON_IsBool(audio) || !cJSON_IsBool(key) || !cJSON_IsTrue(cJSON_GetObjectItemCaseSensitive(o,"computerSwitch")) ||
        !vibe_status_number(o,"epoch",1700000000,4102444800LL,&epoch) ||
        !vibe_status_number(o,"tz",-720,840,&tz) ||
        !vibe_status_number(o,"idleHeartbeat",5,30,&heartbeat) ||
        !vibe_status_number(o,"radioFormats",0,255,&formats)) return false;
    for (unsigned i=0;i<sizeof(versions)/sizeof(versions[0]);i++)
        if (!vibe_status_number(o,versions[i],1,1,&version)) return false;
    *stamp=(vibe_status_stamp_t){.epoch=(uint32_t)epoch,.tz=(int16_t)tz,
        .heartbeat=(uint8_t)heartbeat,.formats=(uint8_t)formats,
        .flags=(uint8_t)((cJSON_IsTrue(audio)?1:0)|(cJSON_IsTrue(key)?2:0)|
                         (!strcmp(primary->valuestring,"bluetooth")?4:0))};
    return true;
}

/* Network worker only. No stored credentials, packets or extra timer. One
 * complete hello per round, and refresh both paths periodically, even if
 * the same transport always arrives second. */
typedef struct {
    uint64_t first_ms,full_ms[2];
    uint32_t owner,revision;
    vibe_status_stamp_t stamp;
    bool first_ble,pending;
} vibe_status_pair_t;

static inline bool vibe_status_mirror(vibe_status_pair_t *pair,vibe_status_stamp_t stamp,
        uint32_t owner,uint32_t revision,bool ble,uint64_t now) {
    if (pair->owner!=owner || pair->revision!=revision)
        *pair=(vibe_status_pair_t){.owner=owner,.revision=revision};
    bool match=pair->pending && pair->first_ble!=ble && now>=pair->first_ms && now-pair->first_ms<=750 &&
        pair->stamp.epoch==stamp.epoch && pair->stamp.tz==stamp.tz && pair->stamp.formats==stamp.formats &&
        pair->stamp.heartbeat==stamp.heartbeat && pair->stamp.flags==stamp.flags;
    pair->pending=false;
    return match;
}
