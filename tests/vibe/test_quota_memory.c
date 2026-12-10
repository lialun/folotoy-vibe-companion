#include <assert.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "esp_heap_caps.h"

static size_t allocated,peak,usable=32768,largest=16384,race,largest_after_alloc;
static unsigned allocations;
static unsigned json_live;
static bool consume_before_allocate;
static bool fail_shrink;
static void *json_malloc(size_t bytes) {void *p=malloc(bytes);if (p) ++json_live;return p;}
static void json_free(void *p) {if (p) {assert(json_live);--json_live;}free(p);}
typedef union { max_align_t align;size_t bytes; } allocation_t;
static void *quota_calloc(size_t n,size_t size) {
    if (consume_before_allocate) assert(!json_live);
    allocation_t *p=calloc(1,sizeof(*p)+n*size);
    if (!p) return NULL;
    p->bytes=n*size;allocated+=p->bytes;++allocations;
    if (allocated>peak) peak=allocated;
    usable-=race;race=0;
    if (largest_after_alloc) {largest=largest_after_alloc;largest_after_alloc=0;}
    return p+1;
}
static void quota_free(void *value) {
    if (!value) return;
    allocation_t *p=(allocation_t *)value-1;allocated-=p->bytes;free(p);
}
static void *quota_realloc(void *value,size_t bytes) {
    allocation_t *p=(allocation_t *)value-1;size_t old=p->bytes;
    assert(bytes<=old);
    if (fail_shrink) return NULL;
    allocation_t *compact=realloc(p,sizeof(*p)+bytes);if (!compact) return NULL;
    compact->bytes=bytes;allocated=allocated-old+bytes;return compact+1;
}
size_t heap_caps_get_free_size(uint32_t caps) {
    assert(caps==(MALLOC_CAP_INTERNAL|MALLOC_CAP_DEFAULT|MALLOC_CAP_8BIT) ||
           caps==(MALLOC_CAP_INTERNAL|MALLOC_CAP_DMA|MALLOC_CAP_8BIT));
    /* ESP32-C3 RTC RAM also has DEFAULT/INTERNAL/8BIT capabilities. */
    size_t total=usable+((caps&MALLOC_CAP_DMA)?0:7680);
    return total>allocated?total-allocated:0;
}
size_t heap_caps_get_largest_free_block(uint32_t caps) {
    (void)heap_caps_get_free_size(caps);return (caps&MALLOC_CAP_DMA) || largest>=7680?largest:7680;
}
#define ESP_PLATFORM 1
#define calloc quota_calloc
#define free quota_free
#define realloc quota_realloc
#include "../../../main/vibe/quota.c"
#undef calloc
#undef free
#undef realloc

static cJSON *packet(unsigned agent,unsigned count,unsigned offset,unsigned generation) {
    cJSON *o=cJSON_CreateObject();char name[17],sample[17];
    snprintf(name,sizeof(name),"agent-%u",agent);snprintf(sample,sizeof(sample),"sample-%u",generation);
    cJSON_AddNumberToObject(o,"schema",count>4?2:1);
    cJSON_AddStringToObject(o,"agent",name);cJSON_AddStringToObject(o,"name",name);
    cJSON_AddStringToObject(o,"sample",sample);cJSON_AddStringToObject(o,"owner","test");
    cJSON_AddNumberToObject(o,"stamp",1000+generation);cJSON_AddNumberToObject(o,"age_ms",0);
    cJSON_AddNumberToObject(o,"ttl_ms",10000);
    if (count>4) {cJSON_AddNumberToObject(o,"total",count);cJSON_AddNumberToObject(o,"offset",offset);}
    cJSON *items=cJSON_AddArrayToObject(o,"items");
    for (unsigned i=offset;i<count && i<offset+4;i++) {
        cJSON *m=cJSON_CreateObject();cJSON_AddStringToObject(m,"label","window");
        cJSON_AddNumberToObject(m,"kind",1);cJSON_AddNumberToObject(m,"remaining",5000);
        cJSON_AddNumberToObject(m,"minutes",0);cJSON_AddNumberToObject(m,"reset_ms",0);
        cJSON_AddItemToArray(items,m);
    }
    return o;
}
static bool accept(vibe_quota_store_t *s,unsigned agent,unsigned count,unsigned offset,unsigned generation) {
    cJSON *p=packet(agent,count,offset,generation);bool ok=vibe_quota_accept(s,p,1000);cJSON_Delete(p);return ok;
}
int main(void) {
    vibe_quota_store_t s={0};
    for (unsigned i=0;i<V_QUOTA_SLOTS;i++) assert(accept(&s,i,4,0,1));
    assert(!allocated && vibe_quota_pages(&s,1000)==V_QUOTA_SLOTS);
    /* All live + pending batches count toward the peak, including replacements. */
    for (unsigned i=0;i<V_QUOTA_SLOTS;i++) {
        unsigned before=allocations;
        bool ok=accept(&s,i,32,0,2);
        assert(allocated<=V_QUOTA_DYNAMIC_MAX && vibe_quota_pages(&s,1000)==V_QUOTA_SLOTS);
        if (!ok) assert(before==allocations);
    }
    assert(peak<=V_QUOTA_DYNAMIC_MAX);
    vibe_quota_reset(&s);assert(!allocated);
    /* A failed update must keep the old visible sample and partial assembly. */
    assert(accept(&s,0,4,0,1));
    usable=V_QUOTA_HEAP_RESERVE+batch_bytes(32)-1;
    assert(!accept(&s,0,32,0,2) && !allocated && vibe_quota_pages(&s,1000)==1);
    usable=32768;largest=batch_bytes(32)-1;
    assert(!accept(&s,0,32,0,2) && !allocated);
    largest=16384;race=usable-V_QUOTA_HEAP_RESERVE;
    assert(!accept(&s,0,32,0,2) && !allocated); /* Lost heap after admission. */
    usable=32768;largest_after_alloc=1024;
    assert(!accept(&s,0,32,0,2) && !allocated); /* Keep a contiguous control block. */
    largest=16384;
    for (unsigned offset=0;offset<32;offset+=4) assert(accept(&s,0,32,offset,2));
    assert(vibe_quota_pages(&s,1000)==8);
    size_t committed=allocated;usable=allocated+V_QUOTA_HEAP_RESERVE;
    assert(!accept(&s,0,32,0,3) && allocated==committed && vibe_quota_pages(&s,1000)==8);
    usable=32768;
    assert(accept(&s,0,32,0,2) && allocated==committed); /* Deduplicated without renewal/allocation. */
    vibe_quota_expire(&s,11000);assert(!allocated);
    assert(accept(&s,1,32,0,3));vibe_quota_expire(&s,11000);assert(!allocated);
    vibe_quota_reset(&s);assert(!allocated);
    /* The production owned-request path must release every JSON allocation
     * before allocating cache storage. Four 16-item sources and replacements
     * fit the measured ~10 KiB DRAM baseline without consuming the reserve. */
    cJSON_InitHooks(&(cJSON_Hooks){.malloc_fn=json_malloc,.free_fn=json_free});
    usable=10000;largest=4096;peak=0;consume_before_allocate=true;
    for (unsigned generation=1;generation<=3;generation++) {
        for (unsigned agent=0;agent<4;agent++) {
            for (unsigned offset=0;offset<16;offset+=4) {
                cJSON *p=packet(agent,16,offset,generation);assert(json_live);
                assert(vibe_quota_accept_owned(&s,p,1000));assert(!json_live);
                assert(usable-allocated>=V_QUOTA_HEAP_RESERVE && allocated<=V_QUOTA_DYNAMIC_MAX);
            }
        }
        assert(vibe_quota_pages(&s,1000)==16);
        assert(allocated==4*(sizeof(struct vibe_quota_extra)+12*sizeof(vibe_quota_metric_t)));
    }
    assert(peak<=V_QUOTA_DYNAMIC_MAX);
    cJSON *invalid=packet(0,16,0,4);cJSON_DeleteItemFromObject(invalid,"sample");
    assert(!vibe_quota_accept_owned(&s,invalid,1000) && !json_live);
    vibe_quota_reset(&s);assert(!allocated);consume_before_allocate=false;cJSON_InitHooks(NULL);
    usable=32768;largest=16384;fail_shrink=true;
    for (unsigned offset=0;offset<16;offset+=4) assert(accept(&s,0,16,offset,1));
    assert(allocated==batch_bytes(16) && s.batches[0]->bytes==allocated);
    assert(vibe_quota_pages(&s,1000)==4);
    vibe_quota_card_t card;unsigned part,parts;
    assert(vibe_quota_page(&s,1000,3,&card,&part,&parts) && card.count==4 && parts==4);
    vibe_quota_reset(&s);assert(!allocated);fail_shrink=false;
    puts("Quota memory: aggregate peak cap, usable-heap reserve, fragmentation, allocation race and atomic fallback PASS");
}
