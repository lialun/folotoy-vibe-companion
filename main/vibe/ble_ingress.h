#pragma once
#include "messages.h"
#include "voice_feedback.h"
#include <stdlib.h>
#include <string.h>
#include "ble_frame.h"
_Static_assert(VIBE_BLE_PACKET_MAX==VIBE_JSON_MAX+1,"BLE ingress wire budget");

/* Consumes the assembler allocation on every path. The worker frees it
 * after processing or on stale generation / shutdown. */
static inline bool vibe_ble_ingress_take(QueueHandle_t queue,uint16_t handle,uint32_t generation,vibe_ble_ingress_t *rx) {
    if (!rx) return false;
    size_t n=rx->length;
    if (queue && handle!=UINT16_MAX && n>=2 && n<=VIBE_BLE_PACKET_MAX) {
        unsigned type=rx->bytes[0];
        if (type==2 || type==3 || type==5 || (type==V_VOICE_FEEDBACK_TYPE && n==V_VOICE_FEEDBACK_BYTES)) {
            rx->handle=handle;rx->generation=generation;
            if (xQueueSend(queue,&rx,0)==pdTRUE) return true;
        }
    }
    free(rx);
    return false;
}

static inline bool vibe_ble_ingress_disconnect(QueueHandle_t queue,uint16_t handle) {
    if (!queue || handle==UINT16_MAX) return false;
    vibe_ble_ingress_t *rx=malloc(sizeof(*rx));if (!rx) return false;
    memset(rx,0,sizeof(*rx));
    rx->handle=handle;
    if (xQueueSend(queue,&rx,0)!=pdTRUE) { free(rx);return false; }
    return true;
}
