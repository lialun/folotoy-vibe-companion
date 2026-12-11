/* Production Swift vectors -> production C parsers, without installing Agents. */
#include "agent_notification.h"
#include "quota.h"
#include <assert.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
static cJSON *load(const char *directory,const char *agent,const char *kind) {
    char path[1024];int n=snprintf(path,sizeof(path),"%s/%s-%s.json",directory,agent,kind);
    assert(n>0 && (size_t)n<sizeof(path));FILE *file=fopen(path,"rb");assert(file);
    char bytes[8193];size_t count=fread(bytes,1,sizeof(bytes),file);assert(count>0 && count<sizeof(bytes));assert(feof(file));fclose(file);
    cJSON *value=cJSON_ParseWithLength(bytes,count);assert(value);return value;
}
int main(int argc,char **argv) {
    assert(argc==2);vibe_quota_store_t quotas={0};
    const char *agents[]={"cursor","kimi"},*names[]={"Cursor","Kimi Code"};
    for(unsigned i=0;i<2;i++) {
        vibe_trusted_computer_t computer={0};strcpy(computer.client,"12345678-1234-1234-1234-123456789abc");strcpy(computer.label,"Fixture");
        vibe_agent_alert_t alerts={0};cJSON *notice=load(argv[1],agents[i],"notification");
        assert(vibe_agent_notification(&alerts,notice,&computer,1000,1893456000));
        assert(vibe_agent_tick(&alerts,1000,false));assert(!strcmp(alerts.active.name,names[i]));assert(alerts.active.kind==i);cJSON_Delete(notice);
        cJSON *quota=load(argv[1],agents[i],"quota");assert(vibe_quota_accept(&quotas,quota,1000));cJSON_Delete(quota);
    }
    assert(vibe_quota_pages(&quotas,1000)==2);
    for(unsigned i=0;i<2;i++) {vibe_quota_card_t card;unsigned part,parts;assert(vibe_quota_page(&quotas,1000,i,&card,&part,&parts));assert(card.count==3 && part==1 && parts==1);assert(!strcmp(card.name,names[i]));}
    vibe_quota_reset(&quotas);puts("Cursor/Kimi Swift -> existing firmware: named alerts, event kinds, quota identities and pages PASS");
}
