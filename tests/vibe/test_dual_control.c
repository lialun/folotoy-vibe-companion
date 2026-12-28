#include "dual_control.h"
#include "update.h"
#include "cJSON.h"
#include <assert.h>
#include <stdio.h>

static uint32_t owner=7;
static uint64_t now=100;
static char sent[1537];
static unsigned mirrors,finals;
static struct { bool recording; } v_model;
static struct { vibe_update_view_t update; } v_status;
enum { V_DELIVERY_BOTH };
static uint64_t vibe_now(void) {return now;}
static uint32_t vibe_network_generation(void) {return owner;}
static void capture(const char *wire) {
    assert(wire && strlen(wire)<sizeof(sent));strcpy(sent,wire);
}
static void vibe_send_json_owned(const char *wire,uint32_t generation,int delivery) {
    assert(delivery==V_DELIVERY_BOTH && generation==owner);
    ++mirrors;capture(wire);
}
static void vibe_send_json_take(char *wire,bool mirror) {
    if (mirror) ++mirrors;
    capture(wire);free(wire);
}
static void vibe_network_release_reply_take(char *wire) {
    ++finals;capture(wire);free(wire);
}
#include "control_reply.inc"

static bool execute(const char *type,const char *id,bool final) {
    memset(&response,0,sizeof(response));
    cJSON *o=cJSON_CreateObject();
    cJSON_AddNumberToObject(o,"dualControl",1);cJSON_AddNumberToObject(o,"ctrlOwner",owner);
    cJSON_AddNumberToObject(o,"ctrlBoot",UINT32_MAX);
    bool run=control_begin(o,type,id,owner);cJSON_Delete(o);
    if (run) {
        cJSON *r=cJSON_CreateObject();
        cJSON_AddStringToObject(r,"event",vibe_control_event(vibe_control_op(type)));
        cJSON_AddStringToObject(r,"id",id);
        cJSON_AddNumberToObject(r,"snapshot",(double)now);
        response.final=final;send_object(r);
    }
    cJSON *reply=cJSON_Parse(sent);assert(reply);
    assert(cJSON_GetNumberValue(cJSON_GetObjectItemCaseSensitive(reply,"ctrlBoot"))==UINT32_MAX);
    assert(cJSON_GetNumberValue(cJSON_GetObjectItemCaseSensitive(reply,"ctrlOwner"))==owner);
    assert(!strcmp(cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(reply,"event")),vibe_control_event(vibe_control_op(type))));
    assert(!strcmp(cJSON_GetStringValue(cJSON_GetObjectItemCaseSensitive(reply,"id")),id));
    cJSON_Delete(reply);
    return run;
}
static const char *uuid(unsigned i) {
    static char id[37];
    snprintf(id,sizeof(id),"ABCDEF01-2345-6789-ABCD-%012u",i);
    return id;
}
int main(void) {
    uint8_t a[16],b[16];
    assert(vibe_control_uuid("ABCDEF01-2345-6789-ABCD-EF0123456789",a));
    assert(vibe_control_uuid("abcdef01-2345-6789-abcd-ef0123456789",b));
    assert(!memcmp(a,b,16));
    assert(!vibe_control_uuid(NULL,a) && !vibe_control_uuid("",a));
    assert(!vibe_control_uuid("ABCDEF01_2345-6789-ABCD-EF0123456789",a));
    assert(!vibe_control_uuid("ABCDEF01-2345-6789-ABCD-EF012345678G",a));
    assert(!vibe_control_op("pair") && !vibe_control_op("pc.status") && !vibe_control_op("voice.ready"));
    const char *methods[]={"config.set","pc.unpair","power.reset","computers.set","computers.remove",
        "computers.identify","radio.begin","radio.commit","radio.abort","config.get","computers.get",
        "power.get","radio.get","radio.put","quota.get","quota.cache","quota.clear","weather.cache","firmware.result"};
    for (unsigned i=0;i<sizeof(methods)/sizeof(methods[0]);i++) {
        assert(vibe_control_op(methods[i])==i+1);
        /* app_main samples the loop clock before parsing a command. Cross
         * a millisecond boundary while decoding a reset, lose the first
         * reply and retry the same UUID after the first maintenance sweep. */
        uint64_t loop_start=now;
        bool reset=!strcmp(methods[i],"power.reset");
        if (reset) now++;
        assert(execute(methods[i],uuid(i),false));char first[1537];strcpy(first,sent);
        if (reset) control_maintenance(loop_start);
        now++;assert(!execute(methods[i],uuid(i),false));assert(!strcmp(first,sent));
        assert(mirrors==2*(i+1) && controls.bytes<=V_CONTROL_CACHE);
    }
    for (unsigned i=0;i<200;i++) {
        assert(execute(i%2?"quota.cache":"radio.put",uuid(100+i),false));
        assert(controls.bytes<=V_CONTROL_CACHE);now+=2;
    }
    /* Cache pressure cannot let a reset execute twice. A UUID cannot be
     * repurposed as another method, including across the two pools. */
    assert(!execute("power.reset",uuid(2),false));
    assert(!execute("quota.clear",uuid(2),false));
    for (unsigned i=9;i<V_CONTROL_PROTECTED;i++) assert(execute("config.set",uuid(500+i),false));
    assert(!execute("config.set",uuid(999),false) && strstr(sent,"error"));
    v_model.recording=true;control_maintenance(now);assert(!controls.bytes);
    assert(!execute("power.reset",uuid(2),false) && strstr(sent,"error"));
    v_model.recording=false;owner++;assert(execute("power.reset",uuid(2),false));
    assert(execute("computers.remove",uuid(3),true) && finals==1);
    v_status.update.phase=UPDATE_INSTALLING;control_maintenance(now);assert(!controls.bytes);
    v_status.update.phase=UPDATE_WAIT;
    now=UINT32_MAX-100;assert(execute("config.set",uuid(4),false));
    now+=V_CONTROL_TTL-1;assert(!execute("config.set",uuid(4),false));
    now++;assert(execute("config.set",uuid(4),false));
    now+=V_CONTROL_TTL;control_maintenance(now);assert(!controls.bytes);
    memset(&response,0,sizeof(response));
    cJSON *legacy=cJSON_CreateObject();assert(control_begin(legacy,"config.get","old",0));
    cJSON_AddStringToObject(legacy,"event","config.reply");send_object(legacy);
    assert(!strstr(sent,"ctrlBoot") && !strstr(sent,"ctrlOwner"));
    puts("Control replies: mirrored snapshots, UUID isolation, bounded eviction, handover, final ACK, legacy and clock wrap PASS");
}
