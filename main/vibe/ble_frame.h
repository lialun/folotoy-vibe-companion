#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>
#define VIBE_BLE_PACKET_MAX 1537
#define VIBE_BLE_HEADER 7
#define VIBE_BLE_FRAME_TIMEOUT_MS 2000u

/* One allocation per packet, owned first by the assembler and then by the
 * network queue. Never let the next write reuse queued payload storage. */
typedef struct vibe_ble_ingress {
    uint16_t handle,length;
    uint32_t generation;
    uint8_t bytes[];
} vibe_ble_ingress_t;
typedef struct {
    uint64_t at;
    vibe_ble_ingress_t *packet;
    uint16_t used;
    uint8_t id;
} vibe_ble_frame_t;

static inline void vibe_ble_frame_clear(vibe_ble_frame_t *s) {
    free(s->packet);
    *s=(vibe_ble_frame_t){0};
}
static inline void vibe_ble_frame_expire(vibe_ble_frame_t *s,uint64_t now) {
    if (s->packet && (now<s->at || now-s->at>VIBE_BLE_FRAME_TIMEOUT_MS)) vibe_ble_frame_clear(s);
}
static inline uint64_t vibe_ble_frame_due(const vibe_ble_frame_t *s) {
    return s->packet ? s->at+VIBE_BLE_FRAME_TIMEOUT_MS+1 : UINT64_MAX;
}
/* Returns ownership of a complete packet, or NULL for incomplete/invalid input. */
static inline vibe_ble_ingress_t *vibe_ble_frame_feed(vibe_ble_frame_t *s,const uint8_t *p,size_t n,uint64_t now) {
    if (!p || n<=VIBE_BLE_HEADER || n>VIBE_BLE_HEADER+VIBE_BLE_PACKET_MAX ||
        p[0]!=0x56 || (p[2]&~3)) goto invalid;
    unsigned total=p[3]|(p[4]<<8),offset=p[5]|(p[6]<<8);
    size_t payload=n-VIBE_BLE_HEADER;
    if (!total || total>VIBE_BLE_PACKET_MAX || offset+payload>total ||
        ((p[2]&1) && offset) || ((p[2]&2)!=0)!=(offset+payload==total)) goto invalid;
    if (p[2]&1) {
        vibe_ble_frame_clear(s);
        s->packet=malloc(sizeof(*s->packet)+total);
        if (!s->packet) return NULL;
        s->packet->length=(uint16_t)total;
        s->id=p[1];s->at=now;
    }
    if (!s->packet || s->id!=p[1] || s->packet->length!=total || offset!=s->used ||
        now<s->at || now-s->at>VIBE_BLE_FRAME_TIMEOUT_MS) goto invalid;
    memcpy(s->packet->bytes+offset,p+VIBE_BLE_HEADER,payload);
    s->used+=(uint16_t)payload;
    if (!(p[2]&2)) return NULL;
    vibe_ble_ingress_t *complete=s->packet;
    *s=(vibe_ble_frame_t){0};
    return complete;
invalid:
    vibe_ble_frame_clear(s);
    return NULL;
}
