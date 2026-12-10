#include "quota.h"
#include "cJSON.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef ESP_PLATFORM
#include "esp_heap_caps.h"
#endif

static uint64_t hash(const char *text) {
    uint64_t h=14695981039346656037ULL;
    for (;*text;text++) { h^=(unsigned char)*text;h*=1099511628211ULL; }
    return h?h:1;
}
static bool ascii(const cJSON *o,const char *key,char *out,unsigned capacity) {
    const cJSON *j=cJSON_GetObjectItemCaseSensitive(o,key);
    if (!cJSON_IsString(j) || !j->valuestring[0] || strlen(j->valuestring)>=capacity) return false;
    for (const unsigned char *s=(const unsigned char *)j->valuestring;*s;s++) if (*s<32 || *s>126) return false;
    strcpy(out,j->valuestring);return true;
}
static bool number(const cJSON *o,const char *key,uint64_t low,uint64_t high,uint64_t *value) {
    const cJSON *j=cJSON_GetObjectItemCaseSensitive(o,key);
    if (!cJSON_IsNumber(j) || !isfinite(j->valuedouble) || floor(j->valuedouble)!=j->valuedouble ||
        j->valuedouble<(double)low || j->valuedouble>(double)high) return false;
    *value=(uint64_t)j->valuedouble;return true;
}
struct vibe_quota_batch {
    vibe_quota_card_t card;
    unsigned received;
    vibe_quota_metric_t overflow[];
};
/* A committed sample already has its header and first four metrics in cards.
 * Retain only overflow, plus the actual allocation size for shrink failures. */
struct vibe_quota_extra { size_t bytes;vibe_quota_metric_t metrics[]; };

static size_t batch_bytes(unsigned count) {
    return sizeof(struct vibe_quota_batch)+(count-V_QUOTA_METRICS)*sizeof(vibe_quota_metric_t);
}
static bool storage_available(const vibe_quota_store_t *store,size_t bytes) {
    size_t used=0;
    for (unsigned i=0;i<V_QUOTA_SLOTS;i++) {
        if (store->batches[i]) used+=store->batches[i]->bytes;
        if (store->pending[i]) used+=batch_bytes(store->pending[i]->card.count);
    }
    if (bytes>V_QUOTA_DYNAMIC_MAX || used>V_QUOTA_DYNAMIC_MAX-bytes) return false;
#ifdef ESP_PLATFORM
    /* On C3, RTC RAM also has DEFAULT/INTERNAL/8BIT capabilities. Require DMA
     * RAM here to protect ordinary DRAM needed by networking transients.
     * Check the peak, while the previous sample and request still exist. */
    unsigned caps=MALLOC_CAP_INTERNAL|MALLOC_CAP_DMA|MALLOC_CAP_8BIT;
    if (heap_caps_get_free_size(caps)<bytes+V_QUOTA_HEAP_RESERVE ||
        heap_caps_get_largest_free_block(caps)<bytes) return false;
#endif
    return true;
}

static bool read_metric(const cJSON *item,vibe_quota_metric_t *m,uint64_t now) {
    uint64_t kind,reset;
    if (!ascii(item,"label",m->label,sizeof(m->label)) || !number(item,"kind",1,2,&kind) ||
        !number(item,"reset_ms",0,366ULL*86400000,&reset)) return false;
    m->kind=(uint8_t)kind;m->reset_ms=reset?now+reset:0;
    if (kind==1) {
        uint64_t remaining,minutes;
        if (!number(item,"remaining",0,10000,&remaining) || !number(item,"minutes",0,527040,&minutes)) return false;
        m->remaining=(uint16_t)remaining;m->minutes=(uint32_t)minutes;
        return true;
    }
    if (!ascii(item,"amount",m->amount,sizeof(m->amount)) || !ascii(item,"currency",m->currency,sizeof(m->currency))) return false;
    unsigned digits=0,dots=0;
    for (const char *s=m->amount;*s;s++) {
        if (*s=='.') ++dots;
        else if (*s>='0' && *s<='9') ++digits;
        else return false;
    }
    if (!digits || dots>1 || m->amount[0]=='.' || m->amount[strlen(m->amount)-1]=='.') return false;
    for (const char *s=m->currency;*s;s++) if (*s<'A' || *s>'Z') return false;
    return true;
}

static unsigned card_slot(const vibe_quota_store_t *store,const char *agent) {
    unsigned slot=0;
    for(unsigned i=0;i<V_QUOTA_SLOTS;i++) {
        if (!strcmp(store->cards[i].agent,agent)) return i;
        if (store->cards[i].expires<store->cards[slot].expires) slot=i;
    }
    return slot;
}
static unsigned pending_slot(const vibe_quota_store_t *store,const char *agent) {
    unsigned slot=0;uint64_t oldest=UINT64_MAX;
    for(unsigned i=0;i<V_QUOTA_SLOTS;i++) {
        const struct vibe_quota_batch *batch=store->pending[i];
        if (batch && !strcmp(batch->card.agent,agent)) return i;
        uint64_t expires=batch?batch->card.expires:0;
        if (expires<oldest) {slot=i;oldest=expires;}
    }
    return slot;
}
static void commit(vibe_quota_store_t *store,unsigned slot,const vibe_quota_card_t *card,struct vibe_quota_batch *batch) {
    free(store->batches[slot]);
    store->cards[slot]=*card;
    store->batches[slot]=NULL;
    if (batch) {
        unsigned count=store->cards[slot].count;
        size_t overflow=(count-V_QUOTA_METRICS)*sizeof(vibe_quota_metric_t);
        size_t bytes=sizeof(struct vibe_quota_extra)+overflow;
        struct vibe_quota_extra *extra=(void *)batch;
        memmove(extra->metrics,batch->overflow,overflow);
        extra->bytes=batch_bytes(count);
        /* ESP-IDF's allocator shrinks in place. Never grow or allocate a second
         * copy. If a platform declines shrinking, keep the original safely. */
        struct vibe_quota_extra *compact=realloc(extra,bytes);
        if (compact) {extra=compact;extra->bytes=bytes;}
        store->batches[slot]=extra;
    }
}

typedef struct { vibe_quota_card_t card;uint64_t version,offset,total; } quota_input_t;
static bool quota_decode(const cJSON *o,uint64_t now,quota_input_t *input) {
    vibe_quota_card_t *next=&input->card;char id[65],owner[65];uint64_t ttl,age,version;
    if (!number(o,"schema",1,2,&version) || !ascii(o,"agent",next->agent,sizeof(next->agent)) ||
        !ascii(o,"name",next->name,sizeof(next->name)) || !ascii(o,"sample",id,sizeof(id)) ||
        !ascii(o,"owner",owner,sizeof(owner)) || !number(o,"stamp",1,4102444800000ULL,&next->stamp) ||
        !number(o,"ttl_ms",1,V_QUOTA_TTL_MS,&ttl) || !number(o,"age_ms",0,V_QUOTA_TTL_MS-1,&age) ||
        ttl>V_QUOTA_TTL_MS-age) return false;
    next->sample=hash(id);next->owner=hash(owner);next->expires=now+ttl;
    const cJSON *items=cJSON_GetObjectItemCaseSensitive(o,"items");
    int count=cJSON_GetArraySize(items);
    if (!cJSON_IsArray(items) || count<0 || count>V_QUOTA_METRICS) return false;
    for (int i=0;i<count;i++) if (!read_metric(cJSON_GetArrayItem(items,i),&next->metrics[i],now)) return false;

    uint64_t offset=0,total=(unsigned)count;
    if (version==2 && (!number(o,"total",V_QUOTA_METRICS+1,V_QUOTA_MAX_ITEMS,&total) ||
        !number(o,"offset",0,total-1,&offset) || offset%V_QUOTA_METRICS!=0 ||
        (unsigned)count!=(total-offset>V_QUOTA_METRICS?V_QUOTA_METRICS:total-offset))) return false;
    next->count=(unsigned)total;

    input->version=version;input->offset=offset;input->total=total;return true;
}
static bool quota_apply(vibe_quota_store_t *store,const quota_input_t *input,uint64_t now) {
    const vibe_quota_card_t *next=&input->card;
    uint64_t version=input->version,offset=input->offset,total=input->total;
    unsigned count=(unsigned)(total-offset>V_QUOTA_METRICS?V_QUOTA_METRICS:total-offset);
    vibe_quota_expire(store,now);
    unsigned slot=card_slot(store,next->agent),staged=pending_slot(store,next->agent);
    vibe_quota_card_t *current=&store->cards[slot];
    if (!strcmp(current->agent,next->agent)) {
        if (next->stamp<current->stamp) return false;
        if (next->sample==current->sample) return next->owner==current->owner; /* No renewal on retry. */
    }
    struct vibe_quota_batch *batch=store->pending[staged];
    bool same_agent=batch && !strcmp(batch->card.agent,next->agent);
    if (same_agent && next->stamp<batch->card.stamp) return false;
    if (version==1) {
        if (same_agent) {free(batch);store->pending[staged]=NULL;}
        commit(store,slot,next,NULL);
        return true;
    }

    if (same_agent && next->sample==batch->card.sample) {
        if (next->stamp!=batch->card.stamp || next->owner!=batch->card.owner ||
            next->count!=batch->card.count || strcmp(next->name,batch->card.name)) return false;
    } else {
        size_t bytes=batch_bytes((unsigned)total);
        if (!storage_available(store,bytes)) return false;
        struct vibe_quota_batch *allocated=calloc(1,bytes);
        if (!allocated) return false; /* Keep the existing sample on allocation failure. */
#ifdef ESP_PLATFORM
        /* Another task can allocate between admission and calloc. */
        unsigned caps=MALLOC_CAP_INTERNAL|MALLOC_CAP_DMA|MALLOC_CAP_8BIT;
        if (heap_caps_get_free_size(caps)<V_QUOTA_HEAP_RESERVE ||
            heap_caps_get_largest_free_block(caps)<V_QUOTA_CONTROL_BLOCK_RESERVE) {
            free(allocated);return false;
        }
#endif
        allocated->card=*next;
        free(batch);
        store->pending[staged]=batch=allocated;
    }
    unsigned part=1U<<(offset/V_QUOTA_METRICS);
    if (batch->received&part) return true;
    if (next->expires<batch->card.expires) batch->card.expires=next->expires;
    vibe_quota_metric_t *dest=offset?batch->overflow+(offset-V_QUOTA_METRICS):batch->card.metrics;
    memcpy(dest,next->metrics,(unsigned)count*sizeof(*dest));
    batch->received|=part;
    unsigned expected=(1U<<((total+V_QUOTA_METRICS-1)/V_QUOTA_METRICS))-1;
    if (batch->received==expected) {
        store->pending[staged]=NULL;
        commit(store,slot,&batch->card,batch);
    }
    return true;
}

bool vibe_quota_accept(vibe_quota_store_t *store,const cJSON *o,uint64_t now) {
    quota_input_t input={0};
    return quota_decode(o,now,&input) && quota_apply(store,&input,now);
}
bool vibe_quota_accept_owned(vibe_quota_store_t *store,cJSON *o,uint64_t now) {
    quota_input_t input={0};bool valid=quota_decode(o,now,&input);
    cJSON_Delete(o); /* Free the command tree before admitting cache storage. */
    return valid && quota_apply(store,&input,now);
}

bool vibe_quota_clear(vibe_quota_store_t *store,const cJSON *o) {
    char agent[17],id[65],owner[65];
    if(!ascii(o,"agent",agent,sizeof(agent)) || !ascii(o,"sample",id,sizeof(id)) || !ascii(o,"owner",owner,sizeof(owner)))return false;
    uint64_t sample=hash(id),account=hash(owner);
    unsigned staged=pending_slot(store,agent),slot=card_slot(store,agent);
    struct vibe_quota_batch *batch=store->pending[staged];
    if (batch && !strcmp(batch->card.agent,agent) && batch->card.sample==sample && batch->card.owner==account) {
        free(batch);store->pending[staged]=NULL;
    }
    vibe_quota_card_t *card=&store->cards[slot];
    if (!strcmp(card->agent,agent)) {
        if (card->sample!=sample || card->owner!=account) return false;
        free(store->batches[slot]);store->batches[slot]=NULL;card->count=0;card->expires=0;
    }
    return true;
}

void vibe_quota_expire(vibe_quota_store_t *store,uint64_t now) {
    for(unsigned i=0;i<V_QUOTA_SLOTS;i++) {
        if (store->pending[i] && store->pending[i]->card.expires<=now) {
            free(store->pending[i]);store->pending[i]=NULL;
        }
        if (store->cards[i].count && store->cards[i].expires<=now) {
            free(store->batches[i]);store->batches[i]=NULL;
            store->cards[i].count=0;store->cards[i].expires=0;
        }
    }
}
void vibe_quota_reset(vibe_quota_store_t *store) {
    for(unsigned i=0;i<V_QUOTA_SLOTS;i++) {
        free(store->batches[i]);free(store->pending[i]);
    }
    memset(store,0,sizeof(*store));
}

static const vibe_quota_metric_t *metric_at(const vibe_quota_store_t *s,unsigned slot,unsigned index) {
    return index<V_QUOTA_METRICS?&s->cards[slot].metrics[index]:&s->batches[slot]->metrics[index-V_QUOTA_METRICS];
}
static bool metric_live(const vibe_quota_metric_t *m,uint64_t now) {
    return !m->reset_ms || m->reset_ms>now;
}
static unsigned live_count(const vibe_quota_store_t *s,unsigned slot,uint64_t now) {
    const vibe_quota_card_t *card=&s->cards[slot];
    if(card->expires<=now)return 0;
    unsigned count=0;
    for(unsigned i=0;i<card->count;i++) count+=metric_live(metric_at(s,slot,i),now);
    return count;
}
static unsigned page_count(unsigned metrics) { return (metrics+V_QUOTA_METRICS-1)/V_QUOTA_METRICS; }
unsigned vibe_quota_pages(const vibe_quota_store_t *s,uint64_t now) {
    unsigned pages=0;
    for (unsigned i=0;i<V_QUOTA_SLOTS;i++) pages+=page_count(live_count(s,i,now));
    return pages;
}
bool vibe_quota_select(unsigned selection,unsigned weather,unsigned quota,unsigned *index) {
    unsigned total=weather+quota;
    selection=total?selection%total:0;
    if(selection<quota){*index=selection;return true;}
    *index=selection-quota;return false;
}
bool vibe_quota_page(const vibe_quota_store_t *s,uint64_t now,unsigned page,vibe_quota_card_t *out,unsigned *part,unsigned *parts) {
    for (unsigned slot=0;slot<V_QUOTA_SLOTS;slot++) {
        unsigned count=live_count(s,slot,now),pages=page_count(count);
        if (page>=pages) {page-=pages;continue;}
        unsigned base=count/pages,extra=count%pages;
        unsigned skip=page*base+(page<extra?page:extra), take=base+(page<extra);
        *out=s->cards[slot];out->count=0;
        for(unsigned i=0;i<s->cards[slot].count && out->count<take;i++) {
            const vibe_quota_metric_t *m=metric_at(s,slot,i);
            if (!metric_live(m,now)) continue;
            if (skip) {skip--;continue;}
            out->metrics[out->count++]=*m;
        }
        *part=page+1;*parts=pages;return true;
    }
    return false;
}
const char *vibe_quota_label(const vibe_quota_metric_t *m,char *s,unsigned size) {
    if (m->minutes==43200) return "每月";
    if (m->minutes==10080) return "每周";
    if (m->minutes==1440) return "每日";
    if (m->minutes && m->minutes%60==0 && m->minutes<1440) { snprintf(s,size,"%u 小时",(unsigned)m->minutes/60);return s; }
    return m->label;
}
void vibe_quota_reset_text(uint64_t deadline,uint64_t now,char *s,unsigned size) {
    if (!deadline || deadline<=now) { s[0]=0;return; }
    uint64_t minutes=(deadline-now+59999)/60000;
    if (minutes>=1440) {
        if(minutes%1440/60)snprintf(s,size,"%u天%u小时后重置",(unsigned)(minutes/1440),(unsigned)(minutes%1440/60));
        else snprintf(s,size,"%u天后重置",(unsigned)(minutes/1440));
    } else if (minutes>=60) {
        if(minutes%60)snprintf(s,size,"%u小时%u分后重置",(unsigned)(minutes/60),(unsigned)(minutes%60));
        else snprintf(s,size,"%u小时后重置",(unsigned)(minutes/60));
    }
    else snprintf(s,size,"%u分钟后重置",(unsigned)minutes);
}
const char *vibe_quota_amount(const char *amount,char *s,unsigned size) {
    if(strlen(amount)<=8)return amount;
    double value=strtod(amount,NULL);
    if(value>=1000000000)snprintf(s,size,"~%.1fB",value/1000000000);
    else if(value>=1000000)snprintf(s,size,"~%.1fM",value/1000000);
    else snprintf(s,size,"~%.1fk",value/1000);
    return s;
}
