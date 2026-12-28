/* Exercise ownership when producer buffers change, queues fill, or RAM runs out. */
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "messages.h"
static unsigned allocations;
static bool fail_allocate,full;
static vibe_msg_t queued;
static vibe_outbound_t outbound;
static void *queued_ble;
static void *allocate(size_t size) {
    if (fail_allocate) return NULL;
    void *p=malloc(size);if (p) ++allocations;return p;
}
static void release(void *p) { if (p) { assert(allocations);--allocations;free(p); } }
#define malloc allocate
#define free release
#include "../../main/vibe/messages.c"
#include "ble_ingress.h"
#undef malloc
#undef free
int xQueueSend(QueueHandle_t queue,const void *message,unsigned timeout) {
    assert((queue==(void *)1 || queue==(void *)2 || queue==(void *)3) && timeout==0);
    if (queue==(void *)3) {if(full)return 0;outbound=*(const vibe_outbound_t *)message;return pdTRUE;}
    if (queue==(void *)2) { if (full) return 0;queued_ble=*(void *const *)message;return pdTRUE; }
    if (full) return 0;
    queued=*(const vibe_msg_t *)message;return pdTRUE;
}
static vibe_ble_ingress_t *assemble(const uint8_t *bytes,size_t n) {
    uint8_t frame[7+VIBE_BLE_PACKET_MAX]={0x56,2,3,(uint8_t)n,(uint8_t)(n>>8)};
    assert(n<=VIBE_BLE_PACKET_MAX);
    memcpy(frame+7,bytes,n);
    vibe_ble_frame_t state={0};
    return vibe_ble_frame_feed(&state,frame,n+7,1000);
}
static bool post(QueueHandle_t queue,uint16_t handle,uint32_t generation,const void *bytes,size_t length) {
    if (length>VIBE_BLE_PACKET_MAX) return false;
    vibe_ble_ingress_t *packet=assemble(bytes,length);
    bool accepted=vibe_ble_ingress_take(queue,handle,generation,packet);
    if (accepted) assert(queued_ble==packet);
    return accepted;
}
int main(void) {
    /* Twelve key slots no longer permanently consume about 18 KiB of JSON RAM. */
    assert(sizeof(vibe_msg_t)<=24);
    vibe_msg_t edge={.type=V_MSG_KEY,.key=1,.event=1|V_KEY_SCREEN_VISIBLE,
        .link_generation=6,.ui_frame=123,.key_at_ms=UINT64_C(0x100000001)};
    assert(xQueueSend((void *)1,&edge,0)==pdTRUE);
    assert(queued.key==1 && queued.event==(1|V_KEY_SCREEN_VISIBLE));
    assert(queued.link_generation==6 && queued.ui_frame==123 &&
           queued.key_at_ms==UINT64_C(0x100000001));
    char input[]="{\"value\":123}";
    assert(vibe_message_post_json((void *)1,input,strlen(input)));
    assert(allocations==1 && queued.type==V_MSG_JSON);
    input[2]='X';assert(!strcmp(queued.json,"{\"value\":123}"));
    vibe_message_release(&queued);assert(!allocations && !queued.json);
    vibe_message_release(&queued);assert(!allocations);
    assert(vibe_message_post_link_json((void *)1,"{}",2,42));assert(queued.link_generation==42);vibe_message_release(&queued);
    full=true;assert(!vibe_message_post_json((void *)1,"{}",2) && !allocations);full=false;
    fail_allocate=true;assert(!vibe_message_post_json((void *)1,"{}",2) && !allocations);fail_allocate=false;
    assert(!vibe_message_post_json(NULL,"{}",2));
    assert(!vibe_message_post_json((void *)1,NULL,2));
    assert(!vibe_message_post_json((void *)1,"{}",0));
    assert(!vibe_message_post_json((void *)1,"\0{}",3));
    char maximum[VIBE_JSON_MAX+1];memset(maximum,'x',sizeof(maximum));
    assert(!vibe_message_post_json((void *)1,maximum,sizeof(maximum)));
    assert(vibe_message_post_json((void *)1,maximum,VIBE_JSON_MAX));
    assert(strlen(queued.json)==VIBE_JSON_MAX);vibe_message_release(&queued);
    vibe_msg_t key={.type=V_MSG_KEY,.json=(void *)1};vibe_message_release(&key);
    assert(key.json==(void *)1 && !allocations);
    uint8_t ble[]={2,'{','}'};
    assert(post((void *)2,7,42,ble,sizeof(ble)) && allocations==1);
    ble[1]='X';vibe_ble_ingress_t *rx=queued_ble;
    assert(rx->handle==7 && rx->generation==42 && rx->length==3 && rx->bytes[1]=='{');release(rx);assert(!allocations);
    full=true;assert(!post((void *)2,7,42,ble,sizeof(ble)) && !allocations);full=false;
    fail_allocate=true;assert(!post((void *)2,7,42,ble,sizeof(ble)) && !allocations);fail_allocate=false;
    assert(!post(NULL,7,42,ble,sizeof(ble)));
    assert(!post((void *)2,UINT16_MAX,42,ble,sizeof(ble)));
    assert(!post((void *)2,7,42,ble,1));
    assert(!post((void *)2,7,42,maximum,VIBE_JSON_MAX+2));
    assert(!allocations);
    uint8_t relay[1037]={8};
    assert(post((void *)2,7,42,relay,sizeof(relay)) && allocations==1);
    release(queued_ble);
    assert(post((void *)2,7,42,relay,14) && allocations==1);release(queued_ble);
    assert(!post((void *)2,7,42,relay,13) && !post((void *)2,7,42,relay,sizeof(relay)-1) && !allocations);
    uint8_t radio[818]={5};
    assert(post((void *)2,7,42,radio,sizeof(radio)) && allocations==1);
    release(queued_ble);assert(!allocations);
    full=true;assert(!post((void *)2,7,42,radio,sizeof(radio)) && !allocations);full=false;
    ble[0]=1;assert(!post((void *)2,7,42,ble,sizeof(ble)));
    uint8_t feedback[V_VOICE_FEEDBACK_BYTES]={V_VOICE_FEEDBACK_TYPE,1};
    assert(post((void *)2,7,42,feedback,sizeof(feedback)) && allocations==1);
    rx=queued_ble;assert(rx->length==sizeof(feedback) && rx->bytes[0]==V_VOICE_FEEDBACK_TYPE);release(rx);
    assert(!post((void *)2,7,42,feedback,sizeof(feedback)-1) && !allocations);
    full=true;assert(!post((void *)2,7,42,feedback,sizeof(feedback)) && !allocations);full=false;
    assert(vibe_outbound_post((void *)3,"{\"event\":\"voice.start\"}",7,V_DELIVERY_CRITICAL) && allocations==1);
    assert(outbound.owner==7 && vibe_outbound_current(&outbound,7,false));
    assert(!vibe_outbound_current(&outbound,8,false) && !vibe_outbound_current(&outbound,7,true));
    release(outbound.json);
    assert(vibe_outbound_post((void *)3,"{}",0,V_DELIVERY_PRIMARY));
    assert(vibe_outbound_current(&outbound,8,true));release(outbound.json);
    full=true;assert(!vibe_outbound_post((void *)3,"{}",7,V_DELIVERY_BOTH) && !allocations);full=false;
    fail_allocate=true;assert(!vibe_outbound_post((void *)3,"{}",7,V_DELIVERY_BOTH) && !allocations);fail_allocate=false;
    char *owned=allocate(3);memcpy(owned,"{}",3);fail_allocate=true;
    assert(vibe_outbound_take((void *)3,owned,7,V_DELIVERY_BOTH));
    assert(outbound.json==owned && allocations==1);release(outbound.json);fail_allocate=false;
    owned=allocate(3);memcpy(owned,"{}",3);full=true;
    assert(!vibe_outbound_take((void *)3,owned,7,V_DELIVERY_BOTH) && !allocations);full=false;
    owned=allocate(3);memcpy(owned,"{}",3);
    assert(!vibe_outbound_take(NULL,owned,7,V_DELIVERY_BOTH) && !allocations);
    owned=allocate(1);owned[0]=0;
    assert(!vibe_outbound_take((void *)3,owned,7,V_DELIVERY_BOTH) && !allocations);
    puts("BLE callback ingress: ownership transfer, source, bounds, full queue and allocation rollback PASS");
    puts("Compact message queue: ownership, bounds, full queue and allocation failure PASS");
}
