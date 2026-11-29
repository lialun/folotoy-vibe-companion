#include "agent_alert.h"
#include "trusted_computers.h"
#include "cJSON.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
static vibe_trusted_computers_t v_computers;
static struct {bool recording;} v_model;
static struct {bool audio_busy,provisioning;char token[65];vibe_agent_alert_t agent_alert;} v_status;
static bool tail,fail_save,released;
static unsigned saves;
static char reply[1537];
static bool vibe_network_voice_active(void){return tail;}
static bool save_computers(const vibe_trusted_computers_t *next){++saves;if(fail_save)return false;v_computers=*next;return true;}
static void vibe_network_release(void){released=true;}
static void send_object(cJSON *o){char *s=cJSON_PrintUnformatted(o);assert(s && strlen(s)<sizeof(reply));strcpy(reply,s);free(s);cJSON_Delete(o);}
#include "../../main/vibe/computer_management.inc"
static void command(const char *type,const char *target,const char *revision,const char *name,bool alerts) {
    cJSON *o=cJSON_CreateObject();cJSON_AddStringToObject(o,"target",target);cJSON_AddStringToObject(o,"revision",revision);
    cJSON_AddStringToObject(o,"name",name);cJSON_AddStringToObject(o,"label","Work Mac");cJSON_AddBoolToObject(o,"alerts",alerts);
    computers_command(o,type,"request");cJSON_Delete(o);
}
static void revision(char *out){snprintf(out,17,"%016llx",(unsigned long long)vibe_trusted_revision(&v_computers));}
int main(void) {
    const char *a="11111111-1111-1111-1111-111111111111",*b="22222222-2222-2222-2222-222222222222";
    char ta[65],tb[65],rev[17];memset(ta,'a',64);ta[64]=0;memset(tb,'b',64);tb[64]=0;
    assert(vibe_trusted_put(&v_computers,a,ta) && vibe_trusted_put(&v_computers,b,tb));strcpy(v_status.token,ta);
    computers_reply("request",NULL);assert(!strstr(reply,ta) && !strstr(reply,tb) && strstr(reply,"computers"));
    revision(rev);v_model.recording=true;computers_command(NULL,"computers.get","request");assert(!strstr(reply,"computers\":"));command("computers.set",b,rev,"Work",true);assert(!saves);v_model.recording=false;
    tail=true;command("computers.set",b,rev,"Work",true);assert(!saves);tail=false;
    command("computers.set",b,"0000000000000000","Work",true);assert(!saves);
    fail_save=true;command("computers.set",b,rev,"Work",true);assert(!v_computers.entries[1].name[0]);fail_save=false;
    assert(vibe_agent_push_from(&v_status.agent_alert,50,0,0,NULL,vibe_agent_hash(b),"Work",0,120000));
    command("computers.set",b,rev,"工作 Mac",false);assert(!v_status.agent_alert.count);assert(!strcmp(v_computers.entries[1].name,"工作 Mac") && v_computers.entries[1].alerts_disabled);
    command("computers.remove",b,rev,"",true);assert(v_computers.count==2); /* stale list cannot remove a changed row */
    revision(rev);command("computers.remove",b,rev,"",true);assert(v_computers.count==1 && !released && !strcmp(v_status.token,ta));
    revision(rev);command("computers.remove",a,rev,"",true);assert(!v_computers.count && released);
    puts("Computer management: private lists, revision conflicts, voice/tail exclusion, persistence rollback, peer/self removal PASS");
}
