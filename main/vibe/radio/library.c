#include "library.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>
size_t vibe_station_list_bytes(unsigned count) {
    return count<=VIBE_STATION_MAX ? sizeof(vibe_station_list_t)+count*sizeof(vibe_station_t) : 0;
}
_Static_assert(sizeof(vibe_station_list_t)==12 && sizeof(vibe_station_t)==306,"NVS layout");

vibe_station_list_t *vibe_station_list_create(unsigned count) {
    if (count>VIBE_STATION_MAX) return NULL;
    /* Empty name/URL pairs keep out-of-order uploads indexable. */
    vibe_station_list_t *list=calloc(1,sizeof(*list)+2*count);
    if (list) {list->version=2;list->revision=1;list->count=count;}
    return list;
}

static const char *after(const char *s) {return s+strlen(s)+1;}
static const char *entry(const vibe_station_list_t *list,unsigned index) {
    const char *p=list->data;
    while(index--) p=after(after(p));
    return p;
}
const char *vibe_station_name(const vibe_station_list_t *list,unsigned index) {
    return list && index<list->count ? entry(list,index) : "";
}
const char *vibe_station_url(const vibe_station_list_t *list,unsigned index) {
    return list && index<list->count ? after(entry(list,index)) : "";
}
static size_t packed_bytes(const vibe_station_list_t *list) {
    return sizeof(*list)+(size_t)(entry(list,list->count)-list->data);
}
bool vibe_station_put(vibe_station_list_t **slot,unsigned index,const vibe_station_t *station) {
    if (!slot || !*slot || index>=(*slot)->count || !vibe_station_valid(station)) return false;
    vibe_station_list_t *list=*slot;
    const char *old=entry(list,index);
    size_t offset=(size_t)(old-list->data),old_len=(size_t)(after(after(old))-old);
    size_t name=strlen(station->name)+1,url=strlen(station->url)+1;
    size_t used=packed_bytes(list),needed=used-old_len+name+url;
    if (needed>used) {
        vibe_station_list_t *larger=realloc(list,needed);
        if (!larger) return false;
        *slot=list=larger;
    }
    char *dest=list->data+offset;
    memmove(dest+name+url,dest+old_len,used-sizeof(*list)-offset-old_len);
    memcpy(dest,station->name,name);memcpy(dest+name,station->url,url);
    if (needed<used) {
        vibe_station_list_t *smaller=realloc(list,needed);
        if (smaller) *slot=smaller;
    }
    return true;
}
size_t vibe_station_list_storage_bytes(const vibe_station_list_t *list) {
    return vibe_station_list_valid(list)?packed_bytes(list):0;
}
bool vibe_station_list_encode(const vibe_station_list_t *list,void *bytes,size_t size) {
    if (!bytes || !size || size!=vibe_station_list_storage_bytes(list)) return false;
    memcpy(bytes,list,size);
    return true;
}

/* Validate every boundary before using any unbounded string accessor.
 * Legacy records compact leftwards in their original allocation. */
static bool normalize(vibe_station_list_t *list,size_t size,size_t *used) {
    if (!list || size<sizeof(*list) || !list->revision || list->count>VIBE_STATION_MAX) return false;
    size_t maximum=vibe_station_list_bytes(list->count);
    char *p=list->data;
    if (list->version==1) {
        if (size<maximum || (size!=maximum && size!=vibe_station_list_bytes(16))) return false;
        for (unsigned i=0;i<list->count;i++) {
            vibe_station_t station;
            memcpy(&station,list->data+i*sizeof(station),sizeof(station));
            if (!vibe_station_valid(&station)) return false;
            size_t n=strlen(station.name)+1;memcpy(p,station.name,n);p+=n;
            n=strlen(station.url)+1;memcpy(p,station.url,n);p+=n;
        }
        list->version=2;
    } else if (list->version==2) {
        if (size>maximum) return false;
        const char *end=list->data+(size-sizeof(*list));
        for (unsigned i=0;i<2*list->count;i++) {
            char *zero=memchr(p,0,(size_t)(end-p));
            if (!zero || zero-p>(i%2?256:48)) return false;
            p=zero+1;
        }
        if (p!=end) return false;
    } else return false;
    *used=sizeof(*list)+(size_t)(p-list->data);
    return vibe_station_list_valid(list);
}

vibe_station_list_t *vibe_station_list_adopt(void *bytes,size_t size) {
    size_t used;
    if (!normalize(bytes,size,&used)) {free(bytes);return NULL;}
    if (used<size) {
        void *smaller=realloc(bytes,used);
        if (smaller) return smaller;
    }
    return bytes;
}
vibe_station_list_t *vibe_station_list_decode(const void *bytes,size_t size) {
    if (!bytes || size<sizeof(vibe_station_list_t) || size>vibe_station_list_bytes(VIBE_STATION_MAX)) return NULL;
    void *copy=calloc(1,size);
    if (!copy) return NULL;
    memcpy(copy,bytes,size);
    return vibe_station_list_adopt(copy,size);
}
void vibe_library_clear(vibe_library_t *l) {
    free(l->active);free(l->staged);memset(l,0,sizeof(*l));
}
static bool bounded(const char *s,size_t capacity) {
    for (size_t i=0;i<capacity;i++) {
        unsigned char c=(unsigned char)s[i];
        if (!c) return i!=0;
        if (c<32 || c==127) return false;
    }
    return false;
}
static bool valid_pair(const char *name,const char *url) {
    if (!bounded(name,49) || !bounded(url,257)) return false;
    const char *host=!strncmp(url,"http://",7)?url+7:!strncmp(url,"https://",8)?url+8:NULL;
    if (!host || !*host || *host=='/' || *host=='?' || *host=='#') return false;
    const char *end=host+strcspn(host,"/?#");
    if (host==end || memchr(host,'@',end-host)) return false;
    for (const char *p=url;*p;p++) if ((unsigned char)*p<=32 || (unsigned char)*p>=127 || *p=='\\') return false;
    return true;
}
bool vibe_station_valid(const vibe_station_t *s) {
    return s && valid_pair(s->name,s->url);
}
bool vibe_station_list_valid(const vibe_station_list_t *list) {
    if (!list || list->version!=2 || !list->revision || list->count>VIBE_STATION_MAX) return false;
    const char *name=list->data;
    for (unsigned i=0;i<list->count;i++) {
        const char *url=after(name);
        if (!valid_pair(name,url)) return false;
        const char *prior=list->data;
        for (unsigned j=0;j<i;j++) {
            const char *other=after(prior);
            if (!strcmp(other,url)) return false;
            prior=after(other);
        }
        name=after(url);
    }
    return true;
}
static void discard(vibe_library_t *l) { free(l->staged);l->staged=NULL;l->received=0;l->transaction[0]=0; }
void vibe_library_abort(vibe_library_t *l) { discard(l); }
void vibe_library_expire(vibe_library_t *l,uint64_t now) { if (l->staged && now>=l->expires) discard(l); }
static bool integer(const cJSON *o,const char *key,uint32_t low,uint32_t high,uint32_t *value) {
    const cJSON *j=cJSON_GetObjectItemCaseSensitive(o,key);
    if (!cJSON_IsNumber(j) || !isfinite(j->valuedouble) || floor(j->valuedouble)!=j->valuedouble || j->valuedouble<low || j->valuedouble>high) return false;
    *value=(uint32_t)j->valuedouble;return true;
}
static const char *string(const cJSON *o,const char *key) {
    const cJSON *j=cJSON_GetObjectItemCaseSensitive(o,key);return cJSON_IsString(j)?j->valuestring:"";
}
static bool transaction_id(const char *s) {
    size_t n=strlen(s);if (!n || n>36) return false;
    for (size_t i=0;i<n;i++) if (!strchr("0123456789abcdefABCDEF-",s[i])) return false;
    return true;
}
cJSON *vibe_library_handle(vibe_library_t *l,const cJSON *request,uint64_t now,vibe_library_save_t save,void *context) {
    vibe_library_expire(l,now);
    const char *type=string(request,"type"),*tid=string(request,"transaction"),*error=NULL;
    uint32_t index=0,count=0,revision=0;
    cJSON *reply=cJSON_CreateObject();if (!reply) return NULL;
    cJSON_AddStringToObject(reply,"event","radio.reply");cJSON_AddStringToObject(reply,"id",string(request,"id"));
    if (!l->active) error="设备电台列表暂不可用";
    else if (!strcmp(type,"radio.get")) {
        if (!l->active->count) { /* Empty lists have a valid header and no station. */ }
        else if (!integer(request,"index",0,l->active->count-1,&index)) error="电台索引无效";
        else if (cJSON_HasObjectItem(request,"revision") && (!integer(request,"revision",1,UINT32_MAX,&revision) || revision!=l->active->revision)) error="列表已更改，请重新读取";
        else {
            cJSON_AddNumberToObject(reply,"index",index);
            cJSON *station=cJSON_AddObjectToObject(reply,"station");
            cJSON_AddStringToObject(station,"name",vibe_station_name(l->active,index));
            cJSON_AddStringToObject(station,"url",vibe_station_url(l->active,index));
        }
    } else if (!transaction_id(tid)) error="同步标识无效";
    else if (!strcmp(type,"radio.begin")) {
        if (!integer(request,"count",0,VIBE_STATION_MAX,&count) || !integer(request,"revision",1,UINT32_MAX,&revision) || revision!=l->active->revision) error="列表已更改，请重新读取";
        else if (l->staged && !strcmp(tid,l->transaction) && l->staged->count==count) { /* Lost begin reply: retain received entries. */ }
        else if (l->staged) error="另一次电台同步尚未完成";
        else {
            l->staged=vibe_station_list_create(count);
            if (!l->staged) error="设备内存不足，请稍后重试";
            else { l->staged->revision=revision;strcpy(l->transaction,tid);l->expires=now+60000; }
        }
    } else if (!strcmp(type,"radio.commit") && !strcmp(tid,l->committed)) { /* Idempotent retry after lost commit reply. */ }
    else if (!l->staged || strcmp(tid,l->transaction)) error="同步已过期，请重试";
    else if (!strcmp(type,"radio.put")) {
        const cJSON *item=cJSON_GetObjectItemCaseSensitive(request,"station");
        const char *name=string(item,"name"),*url=string(item,"url");vibe_station_t station={0};
        if (!l->staged->count || !integer(request,"index",0,l->staged->count-1,&index) || strlen(name)>=sizeof(station.name) || strlen(url)>=sizeof(station.url)) error="电台格式无效";
        else {
            strcpy(station.name,name);strcpy(station.url,url);
            if (!vibe_station_valid(&station)) error="电台名称或地址无效";
            else if (!vibe_station_put(&l->staged,index,&station)) error="设备内存不足，请稍后重试";
            else {l->received|=UINT64_C(1)<<index;l->expires=now+60000; }
        }
    } else if (!strcmp(type,"radio.commit")) {
        if (l->received!=(UINT64_C(1)<<l->staged->count)-1 || !vibe_station_list_valid(l->staged)) error="列表未收齐或电台重复";
        else {
            size_t staged_size=packed_bytes(l->staged);
            bool changed=l->active->count!=l->staged->count || packed_bytes(l->active)!=staged_size ||
                memcmp(l->active->data,l->staged->data,staged_size-sizeof(*l->staged));
            l->staged->revision=changed?(l->active->revision==UINT32_MAX?1:l->active->revision+1):l->active->revision;
            if (changed && (!save || !save(l->staged,context))) error="电台列表保存失败，请重试";
            else {
                if (changed) { free(l->active);l->active=l->staged;l->staged=NULL; }
                strcpy(l->committed,tid);discard(l);
            }
        }
    } else if (!strcmp(type,"radio.abort")) discard(l);
    else error="未知电台操作";
    cJSON_AddBoolToObject(reply,"ok",!error);
    cJSON_AddNumberToObject(reply,"revision",l->active?l->active->revision:0);cJSON_AddNumberToObject(reply,"count",l->active?l->active->count:0);
    cJSON_AddNumberToObject(reply,"capacity",VIBE_STATION_MAX);
    if (error) cJSON_AddStringToObject(reply,"error",error);
    return reply;
}
