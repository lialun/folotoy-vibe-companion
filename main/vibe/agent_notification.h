#pragma once
#include "agent_alert.h"
#include "trusted_computers.h"
#include "cJSON.h"
#include <math.h>
#include <stdio.h>
/* Pure bounded parsing; caller owns authentication, voice admission and lock. */
static inline bool vibe_agent_notification(vibe_agent_alert_t *alerts,const cJSON *o,
        const vibe_trusted_computer_t *computer,uint64_t now,double epoch) {
    static const char *const agents[]={"codex","claude","opencode","dsh","zcode","gemini","qwen"};
    static const char *const kinds[]={"completed","approval","input","failed"};
    const cJSON *id=cJSON_GetObjectItemCaseSensitive(o,"id"),*a=cJSON_GetObjectItemCaseSensitive(o,"agent"),
        *k=cJSON_GetObjectItemCaseSensitive(o,"kind"),*ttl=cJSON_GetObjectItemCaseSensitive(o,"ttl_ms"),
        *expires=cJSON_GetObjectItemCaseSensitive(o,"expires"),*name=cJSON_GetObjectItemCaseSensitive(o,"name");
    if(!cJSON_IsString(id) || !vibe_connect_identity(id->valuestring) || !cJSON_IsString(a) || !cJSON_IsString(k) ||
        !cJSON_IsNumber(ttl) || ttl->valuedouble<1 || ttl->valuedouble>120000 || floor(ttl->valuedouble)!=ttl->valuedouble ||
        !cJSON_IsNumber(expires) || !isfinite(expires->valuedouble))return false;
    unsigned agent=7,kind=4;
    for(unsigned i=0;i<7;i++)if(!strcmp(a->valuestring,agents[i]))agent=i;
    for(unsigned i=0;i<4;i++)if(!strcmp(k->valuestring,kinds[i]))kind=i;
    if(kind==4)return false;
    if(agent==7){
        const char *key=a->valuestring;if(strlen(key)!=16 || strncmp(key,"x-",2))return false;
        for(unsigned i=2;i<16;i++)if(!strchr("0123456789abcdef",key[i]))return false;
    }
    unsigned lifetime=(unsigned)ttl->valuedouble;
    if(epoch>=1700000000){
        double left=(expires->valuedouble-epoch)*1000;
        if(left<=0)return false;
        if(left<lifetime)lifetime=(unsigned)left;
        if(!lifetime)return false;
    }
    char label[25];const cJSON *supplied=cJSON_GetObjectItemCaseSensitive(o,"computerLabel");
    if(computer->label[0])strcpy(label,computer->label);
    else if(cJSON_IsString(supplied) && vibe_computer_label(supplied->valuestring))strcpy(label,supplied->valuestring);
    else snprintf(label,sizeof(label),"Mac %.4s",computer->client+32);
    char key[74];snprintf(key,sizeof(key),"%s/%s",computer->client,id->valuestring);
    return vibe_agent_push_from(alerts,vibe_agent_hash(key),agent,kind,cJSON_IsString(name)?name->valuestring:NULL,
                                vibe_agent_hash(computer->client),label,now,lifetime);
}
