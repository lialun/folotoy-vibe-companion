#include "update.h"
#include <stdio.h>
#include <string.h>

int update_version(const char *v) {
    int value=0;
    for (unsigned i=0;i<3;i++) {
        unsigned part=0;
        const char *start=v;
        while (*v>='0' && *v<='9') {
            if (v-start>=3) return -1;
            part=part*10+(*v++-'0');
        }
        if (v==start || (v-start>1 && *start=='0') || *v!=(i==2?'\0':'.')) return -1;
        value=value*1000+(int)part;
        ++v;
    }
    return value;
}

bool update_header(const uint8_t *h,size_t size,char version[V_UPDATE_VERSION]) {
    /* ESP32-C3 image + first segment + esp_app_desc_t, little endian. */
    if (size<V_UPDATE_HEADER || h[0]!=0xe9 || !h[1] || h[1]>16 || h[12]!=5 || h[13] ||
        memcmp(h+32,"\x32\x54\xcd\xab",4) || memcmp(h+80,"FoloToy-AI-Passport",sizeof("FoloToy-AI-Passport")) ||
        !memchr(h+48,0,V_UPDATE_VERSION) || update_version((const char *)h+48)<0) return false;
    memcpy(version,h+48,V_UPDATE_VERSION);
    return true;
}

void update_request(vibe_update_session_t *session,vibe_update_view_t *u,uint32_t nonce,uint64_t now) {
    if (!nonce || update_busy(u->phase)) return;
    session->nonce=nonce;
    session->deadline=now+30000;
    u->error=UPDATE_OK;
    u->retries=0;
    u->phase=UPDATE_CHECKING;
}
void update_timeout(vibe_update_session_t *session,vibe_update_view_t *u,uint64_t now) {
    if (session->nonce && now>=session->deadline) {
        session->nonce=0;
        u->phase=UPDATE_CHECK_FAILED;
    }
}
bool update_result(vibe_update_session_t *session,vibe_update_view_t *u,uint32_t nonce,
                   const char *version,const char *sha,uint32_t size) {
    // No network packet can authorize installation or replace a confirmation.
    if (nonce!=session->nonce || update_busy(u->phase) || u->phase==UPDATE_CONFIRM) return false;
    // BLE reattachment triggers a fresh Mac check. Preserve the installation
    // outcome until the user explicitly checks again or retries.
    if (!nonce && (u->phase==UPDATE_FAILED || u->phase==UPDATE_LOW || u->phase==UPDATE_ROLLBACK))
        return false;
    session->nonce=0;
    if (!version || !sha || update_version(version)<0 || update_version(u->current)<0 ||
        strlen(sha)!=64 || strspn(sha,"0123456789abcdef")!=64 ||
        size<V_UPDATE_APP+V_UPDATE_HEADER || size>0x800000) {
        u->phase=UPDATE_CHECK_FAILED;
        return false;
    }
    u->latest[0]=0;
    if (update_version(version)<=update_version(u->current)) u->phase=UPDATE_CURRENT;
    else if (size!=V_UPDATE_FULL) u->phase=UPDATE_INCOMPATIBLE;
    else {
        u->phase=UPDATE_AVAILABLE;
        strcpy(u->latest,version);
        memcpy(session->offer.sha,sha,65);
        session->offer.size=size;
    }
    return true;
}

bool update_slots(uint32_t running,uint32_t target,uint32_t capacity,uint32_t size) {
    const uint32_t a=V_UPDATE_APP,b=0x360000;
    return ((running==a && target==b) || (running==b && target==a)) &&
        capacity==V_UPDATE_SLOT && size==V_UPDATE_FULL;
}
bool update_digest(const vibe_package_t *p,const uint8_t digest[32]) {
    const char *hex="0123456789abcdef";
    for (unsigned i=0;i<32;i++)
        if (p->sha[i*2]!=hex[digest[i]>>4] || p->sha[i*2+1]!=hex[digest[i]&15]) return false;
    return true;
}
vibe_update_phase_t update_decide(const vibe_update_view_t *u,bool ready,int battery) {
    if ((u->phase!=UPDATE_AVAILABLE && u->phase!=UPDATE_CONFIRM &&
         u->phase!=UPDATE_FAILED && u->phase!=UPDATE_LOW) || !u->latest[0] ||
        update_version(u->current)<0 || update_version(u->latest)<=update_version(u->current))
        return u->phase;
    if (!ready) return UPDATE_FAILED;
    if (!update_power_ok(battery)) return UPDATE_LOW;
    return u->phase==UPDATE_CONFIRM?UPDATE_INSTALLING:UPDATE_CONFIRM;
}

vibe_block_t update_block(unsigned pos,const uint8_t *data,size_t len,
                          const uint8_t *table,const char *expected) {
    if (len!=V_UPDATE_BLOCK || pos%V_UPDATE_BLOCK || pos>=V_UPDATE_FULL) return BLOCK_REJECT;
    if (pos==0x8000 && memcmp(data,table,V_UPDATE_TABLE)) return BLOCK_REJECT;
    // The source bootloader, partition table, NVS and OTA selector are hash
    // inputs only. Only the ota_0 payload ever reaches the inactive slot.
    if (pos<V_UPDATE_APP || pos>=V_UPDATE_DATA) return BLOCK_SKIP;
    if (pos==V_UPDATE_APP) {
        char incoming[V_UPDATE_VERSION];
        if (!update_header(data,len,incoming) || strcmp(incoming,expected)) return BLOCK_REJECT;
        return BLOCK_START;
    }
    return BLOCK_WRITE;
}

bool update_range_ok(const char *value,uint32_t offset,uint32_t total) {
    if (!value || !offset || offset>=total) return false;
    char expected[48];
    snprintf(expected,sizeof(expected),"bytes %lu-%lu/%lu",
        (unsigned long)offset,(unsigned long)total-1,(unsigned long)total);
    return !strcmp(value,expected);
}
