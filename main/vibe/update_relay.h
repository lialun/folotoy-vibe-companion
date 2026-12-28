#pragma once
#include "update.h"
#include <string.h>

// One receiver-driven window, allocated only after physical confirmation.
// Requests name missing blocks. Both links feed exactly the same assembly.
#define V_RELAY_BLOCKS 4u
#define V_RELAY_WINDOW (V_RELAY_BLOCKS * V_UPDATE_BLOCK)
#define V_RELAY_HEADER 13u
#define V_RELAY_TYPE 8u
#define V_RELAY_RETRY_MS 600u
_Static_assert(V_UPDATE_FULL % V_RELAY_WINDOW == 0, "OTA window alignment");

typedef struct {
    uint64_t session;
    uint32_t owner, base, next;
    uint8_t mask;
    vibe_update_error_t error;
    uint8_t blocks[V_RELAY_BLOCKS][V_UPDATE_BLOCK];
} vibe_relay_t;

static inline void update_relay_start(vibe_relay_t *r,uint64_t session,uint32_t owner) {
    r->session=session;
    r->owner=owner;
    r->base=0;r->next=0;
    r->mask=(1u<<V_RELAY_BLOCKS)-1;
    r->error=UPDATE_OK;
}

static inline bool update_relay_accept(vibe_relay_t *r,const uint8_t *p,size_t n,uint32_t owner) {
    if (!r || !owner || r->owner!=owner || !r->session || r->error!=UPDATE_OK || !p ||
        (n!=V_RELAY_HEADER+V_UPDATE_BLOCK && n!=V_RELAY_HEADER+1) ||
        p[0]!=V_RELAY_TYPE || r->base>=V_UPDATE_FULL) return false;
    uint64_t session=0;
    uint32_t offset=0;
    for (unsigned i=0;i<8;i++) session|=(uint64_t)p[i+1]<<(8*i);
    for (unsigned i=0;i<4;i++) offset|=(uint32_t)p[i+9]<<(8*i);
    if (session!=r->session) return false;
    if (n==V_RELAY_HEADER+1) {
        if (offset) return false;
        switch (p[V_RELAY_HEADER]) {
        case 1: r->error=UPDATE_RELAY_FETCH;break;
        case 2: r->error=UPDATE_HASH;break;
        case 3: r->error=UPDATE_RELAY_STALE;break;
        default: return false;
        }
        return true;
    }
    if (offset<r->base || offset-r->base>=V_RELAY_WINDOW || offset%V_UPDATE_BLOCK) return false;
    unsigned index=(offset-r->base)/V_UPDATE_BLOCK;
    if (!(r->mask&(1u<<index))) return false;
    memcpy(r->blocks[index],p+V_RELAY_HEADER,V_UPDATE_BLOCK);
    r->mask&=~(1u<<index);
    return true;
}

// Never let a delayed duplicate overwrite data the worker already hashed.
static inline bool update_relay_read(vibe_relay_t *r,uint32_t offset,uint8_t *out) {
    if (!r || !out || offset!=r->next || r->error!=UPDATE_OK || offset>=V_UPDATE_FULL || offset%V_UPDATE_BLOCK ||
        offset<r->base || offset-r->base>=V_RELAY_WINDOW) return false;
    unsigned index=(offset-r->base)/V_UPDATE_BLOCK;
    if (r->mask&(1u<<index)) return false;
    memcpy(out,r->blocks[index],V_UPDATE_BLOCK);
    r->next+=V_UPDATE_BLOCK;
    if (index+1==V_RELAY_BLOCKS) {
        r->base+=V_RELAY_WINDOW;
        r->mask=(1u<<V_RELAY_BLOCKS)-1;
    }
    return true;
}
