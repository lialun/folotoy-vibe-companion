#pragma once
#include "ble_frame.h"
#include "radio/stream.h"

/* Radio and control each own an independent assembly, even when writes
 * interleave on the same link. The completed radio packet is 818 bytes. */
static inline vibe_ble_ingress_t *vibe_ble_media_feed(vibe_ble_frame_t *media,uint8_t *packet,size_t n,uint64_t now) {
    if (!packet || n<=VIBE_BLE_HEADER || packet[0]!=0x56 || (packet[2]&~7) ||
        !(packet[2]&4) || (packet[3]|(packet[4]<<8))!=V_RADIO_PACKET ||
        ((packet[2]&1) && (packet[7]!=5 || (n>20 && packet[20]!=V_RADIO_FORMAT)))) {
        vibe_ble_frame_clear(media);
        return NULL;
    }
    packet[2]&=(uint8_t)~4;
    return vibe_ble_frame_feed(media,packet,n,now);
}
