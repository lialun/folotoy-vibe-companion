#include "peer.h"
#include "update.h"
#include "radio/stream.h"
#include "connection_request.h"
#include "trusted_computers.h"
#include "voice_tx.h"
#include "cJSON.h"
#include "agent_alert.h"
#include "quota.h"
#include <time.h>
#include <assert.h>
#include <arpa/inet.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define portMAX_DELAY 0
#define VIBE_JSON_MAX 1536
#define ESP_LOGI(...) ((void)0)
static int v_mutex=1,peer_mutex=2,v_queue=1,udp=1;
static struct sockaddr_in peer,ble_peer,commit_peer;
static bool ble_owner,commit_ble,prefer_ble;
static unsigned owner_timeout=15000;
static bool attachment_live(uint64_t now,uint64_t seen) {return seen && now-seen<owner_timeout;}
static uint64_t owner_seen,wifi_seen,ble_seen,now_ms=10000;
static uint32_t owner_generation=1;
static uint32_t release_generation;
static bool release_after_send;
static uint64_t last_sent_ms;
static uint32_t boot_nonce=1234;
static bool voice_streaming,test_keys_held;
static bool vibe_input_idle(void) {return !test_keys_held;}
static void vibe_input_switching(bool switching) {(void)switching;}
static char owner_client[37],posted[1537],reply[256];
static unsigned post_count,hello_count;
static unsigned connection_changes;
static uint32_t posted_generation;
static unsigned repair_count;
static unsigned feedback_count;

static uint32_t last_repair_id;
static void vibe_voice_uplink_ready(uint64_t session,uint32_t owner) {(void)session;assert(owner==owner_generation);}
static void vibe_voice_uplink_cancel(uint64_t session,uint32_t owner) {(void)session;assert(owner==owner_generation);}
static bool vibe_voice_repair_request(uint64_t session,const uint32_t *frames,unsigned count,uint32_t owner,uint32_t request_id) {
    last_repair_id=request_id;
    if(!session)return false;
    assert(frames && count && count<=4 && owner==owner_generation);++repair_count;return true;
}
static bool hello_authorized,hello_checked,hello_trusted;
static vibe_trusted_computers_t v_computers;
static bool v_legacy_computer;
static vibe_quota_store_t v_quotas;
static struct { vibe_update_view_t update;bool ble_peer,provisioning,voice_feedback,peer,audio_ready,hotkey_ready,radio_pcm,voice_v2,voice_repair,voice_handshake,voice_interleave,audio_busy,computer_switch,switching;uint64_t switch_feedback_until;char notice[96];unsigned heartbeat_ms;uint64_t peer_seen_ms;char token[65];vibe_connection_request_t connection_request; vibe_agent_alert_t agent_alert; } v_status;
static struct { bool recording,radio_active,screen_on;uint64_t last_activity_ms; } v_model;
static bool standby_test,fail_hello,fail_post,fail_ping;
static uint32_t revision;
static unsigned pings;
typedef struct { unsigned heartbeat,revision;bool paired,standby;char device[18]; } link_snapshot_t;
static bool locks[3];
static void xSemaphoreTake(int lock,int wait) { (void)wait;assert(!locks[lock]);assert(!(lock==1 && locks[2]));locks[lock]=true; }
static void xSemaphoreGive(int lock) { assert(locks[lock]);locks[lock]=false; }
static uint64_t vibe_now(void) { return now_ms; }
static link_snapshot_t link_snapshot(void) { return (link_snapshot_t){.heartbeat=5000,.standby=standby_test,.revision=revision,.paired=v_computers.count>0 || v_legacy_computer,.device="aabbccddeeff"}; }
static size_t copy_text(char *to,const char *from,size_t cap) { size_t n=strlen(from);snprintf(to,cap,"%s",from);return n; }
#ifdef strlcpy
#undef strlcpy
#endif
#define strlcpy copy_text
static bool vibe_json_depth_ok(const char *text,size_t n) { (void)text;return n>0; }
static bool vibe_message_post_link_json(int queue,const char *text,size_t n,uint32_t generation) {
    (void)queue;assert(n<sizeof(posted));memcpy(posted,text,n);posted[n]=0;posted_generation=generation;++post_count;return !fail_post;
}
static bool hello_to(const struct sockaddr_in *to,bool ble,bool auth,bool checked,bool trusted) {
    hello_trusted=trusted;
    hello_checked=checked;
    (void)to;(void)ble;(void)checked;hello_authorized=auth;++hello_count;return !fail_hello;
}
/* Cryptographic hash is supplied by mbedTLS on target; this mock tests approval gating, not SHA-256. */
static bool vibe_connection_approved(const char *token,const char *client,const char *request) {
    vibe_connect_tick(&v_status.connection_request,now_ms);
    return v_status.connection_request.phase==V_CONNECT_ACCEPTED && vibe_connect_matches(&v_status.connection_request,client,request,token);
}
typedef struct { int type; } vibe_msg_t;
enum { V_MSG_CONNECTION_CHANGED,V_MSG_AGENT_PENDING };
static unsigned alert_wakes;
static int xQueueSend(int queue,const vibe_msg_t *message,int wait) {
    assert(queue==v_queue && !wait);
    if (message->type==V_MSG_AGENT_PENDING) {assert(!locks[1] && !locks[2]);++alert_wakes;}
    return 1;
}
static int vibe_ble_send_to(uint16_t handle,unsigned char type,const void *bytes,size_t n) {
    if (type==4) {assert(!n && !locks[1] && !locks[2]);++pings;return fail_ping?-1:0;}
    (void)handle;(void)type;assert(n<sizeof(reply));memcpy(reply,bytes,n);reply[n]=0;return 0;
}
static ssize_t capture_send(int fd,const void *bytes,size_t n,int flags,const struct sockaddr *from,socklen_t size) {
    if (n==1) {assert(*(const uint8_t *)bytes==4 && !locks[1] && !locks[2]);++pings;return fail_ping?-1:1;}
    (void)fd;(void)flags;(void)from;(void)size;assert(n-1<sizeof(reply));memcpy(reply,(const char *)bytes+1,n-1);reply[n-1]=0;return (ssize_t)n;
}
static unsigned media_count;
void vibe_radio_remote_receive(const uint8_t *packet,size_t n,uint32_t generation,bool ble) {
    (void)packet;(void)ble;assert(n==V_RADIO_PACKET && generation==owner_generation && !locks[1] && !locks[2]);++media_count;
}
static bool vibe_voice_uplink_feedback(const vibe_voice_feedback_t *feedback,uint32_t owner) {
    assert(feedback->session==1 && feedback->id==1 && owner==owner_generation && !locks[1] && !locks[2]);
    ++feedback_count;return true;
}
static char switch_event_json[512];
enum {V_DELIVERY_CRITICAL};
static void vibe_send_json_owned(const char *json,uint32_t owner,int delivery) {
    (void)owner;(void)delivery;snprintf(switch_event_json,sizeof(switch_event_json),"%s",json);
}
static void connection_changed(void) {++connection_changes;}
static unsigned relay_count,final_acks;
static char *release_reply;
static bool ble_endpoint_current(const struct sockaddr_in *from) {return from->sin_port!=0;}
static void vibe_update_chunk(const uint8_t *packet,size_t n,uint32_t generation) {
    assert(!locks[1] && !locks[2] && generation==owner_generation && packet[0]==8 && (n==1037 || n==14));++relay_count;
}
static void send_to_attachments(const char *json,struct sockaddr_in wifi,struct sockaddr_in ble,bool has_ble,bool critical) {
    assert(!locks[1] && !locks[2] && !strcmp(json,"ACK") && critical && wifi.sin_port && has_ble && ble.sin_port);++final_acks;
}
#define sendto capture_send
#include "link_owner.inc"
static int vibe_ble_try_control(uint16_t h,const void *p,size_t n){return vibe_ble_send_to(h,2,p,n);}
#include "link_receive.inc"
#include "link_release.inc"
static struct sockaddr_in endpoint(unsigned host,unsigned port) {
    struct sockaddr_in from={.sin_family=AF_INET,.sin_addr.s_addr=htonl(host),.sin_port=htons(port)};return from;
}
static void receive(unsigned type,const char *json,struct sockaddr_in from,bool ble) {
    unsigned char packet[1537];size_t n=strlen(json);assert(n<sizeof(packet));packet[0]=type;memcpy(packet+1,json,n);process_packet(packet,n+1,&from,ble);
}
static void reset(bool bound) {
    status_pair=(vibe_status_pair_t){0};standby_test=fail_hello=fail_post=fail_ping=false;pings=revision=0;
    memset(&peer,0,sizeof(peer));memset(&ble_peer,0,sizeof(ble_peer));memset(&v_status,0,sizeof(v_status));
    if (bound) memset(v_status.token,'a',64);
    v_computers=(vibe_trusted_computers_t){0};v_legacy_computer=bound;
    ble_owner=false;prefer_ble=false;owner_seen=wifi_seen=ble_seen=0;owner_generation=1;owner_client[0]=0;post_count=hello_count=0;v_model.recording=false;
    release_generation=0;release_after_send=false;last_sent_ms=0;
    memset(&computer_switch,0,sizeof(computer_switch));voice_streaming=false;test_keys_held=false;
    memset(&v_model,0,sizeof(v_model));connection_changes=0;alert_wakes=0;
}
static void test_quick_switch(void) {
    struct sockaddr_in a=endpoint(0xc0a80102,51001),b=endpoint(0xc0a80103,51002),intruder=endpoint(0xc0a80104,51003);
    const char *a_id="11111111-1111-1111-1111-111111111111",*b_id="33333333-3333-3333-3333-333333333333";
    const char *r_id="44444444-4444-4444-4444-444444444444";
    char a_token[65],b_token[65],status[512],request[512],yield[512];
    memset(a_token,'a',64);a_token[64]=0;memset(b_token,'b',64);b_token[64]=0;
    for (unsigned cycle=0;cycle<100;cycle++) {
        reset(false);now_ms+=10000;
        assert(vibe_trusted_put(&v_computers,a_id,a_token) && vibe_trusted_put(&v_computers,b_id,b_token));
        snprintf(status,sizeof(status),"{\"role\":\"pc\",\"type\":\"pc.status\",\"device\":\"aabbccddeeff\",\"client\":\"%s\",\"token\":\"%s\"}",a_id,a_token);
        bool a_ble=(cycle&1)!=0,b_ble=(cycle&2)!=0;
        receive(3,status,a,a_ble);v_status.computer_switch=true;
        assert(v_model.screen_on && v_model.last_activity_ms==now_ms && connection_changes);
        v_model.screen_on=false;unsigned wake_count=connection_changes;
        receive(3,status,a,a_ble);
        assert(!v_model.screen_on && connection_changes==wake_count); /* Heartbeats leave standby asleep. */
        uint32_t original=owner_generation;
        snprintf(request,sizeof(request),"{\"type\":\"connection.switch\",\"device\":\"aabbccddeeff\",\"client\":\"%s\",\"token\":\"%s\",\"request\":\"%s\",\"name\":\"Computer B\",\"owner\":%u,\"boot\":1234}",b_id,b_token,r_id,original);
        char foreign[512];strcpy(foreign,request);memcpy(strstr(foreign,"aabbccddeeff"),"001122334455",12);
        receive(2,foreign,b,b_ble);assert(!computer_switch.active && owner_generation==original && !v_model.screen_on);
        strcpy(foreign,request);memset(strstr(foreign,b_token),'c',64);
        receive(2,foreign,b,b_ble);assert(!computer_switch.active && owner_generation==original && !v_model.screen_on);
        receive(3,"{\"role\":\"pc\"}",intruder,false);assert(owner_generation==original && !v_model.screen_on);
        test_keys_held=true;receive(2,request,b,b_ble);assert(!computer_switch.active && strstr(reply,"busy"));test_keys_held=false;
        voice_streaming=true;receive(2,request,b,b_ble);assert(!computer_switch.active && owner_generation==original);voice_streaming=false;
        v_status.computer_switch=false;receive(2,request,b,b_ble);assert(!computer_switch.active && strstr(reply,"approvalRequired"));v_status.computer_switch=true;
        v_status.provisioning=true;receive(2,request,b,b_ble);assert(!computer_switch.active && strstr(reply,"busy"));v_status.provisioning=false;
        receive(2,request,b,b_ble);assert(computer_switch.active && v_status.switching && !strcmp(owner_client,a_id));
        assert(strstr(switch_event_json,"connection.yield"));
        uint64_t until=computer_switch.until;
        receive(2,request,b,b_ble);assert(computer_switch.active && computer_switch.until==until && strstr(reply,"preparing"));
        if (cycle%4==3) receive(2,request,intruder,!b_ble);
        snprintf(yield,sizeof(yield),"{\"type\":\"connection.yield\",\"device\":\"aabbccddeeff\",\"client\":\"%s\",\"token\":\"%s\",\"request\":\"%s\",\"owner\":%u,\"boot\":1234,\"ready\":true}",a_id,a_token,r_id,original);
        receive(2,yield,intruder,a_ble);assert(owner_generation==original && computer_switch.active);
        if (cycle%4==0) {
            now_ms+=2501;switch_tick(now_ms);assert(!computer_switch.active && !v_status.switching && owner_generation==original && strstr(reply,"unavailable"));
        } else if (cycle%4==1) {
            test_keys_held=true;receive(2,yield,a,a_ble);assert(!computer_switch.active && owner_generation==original && strstr(reply,"busy"));test_keys_held=false;
        } else if (cycle%4==2) {
            assert(vibe_trusted_remove(&v_computers,b_id));receive(2,yield,a,a_ble);assert(!computer_switch.active && owner_generation==original);
        } else {
            receive(2,yield,a,a_ble);assert(!computer_switch.active && !v_status.switching && owner_generation==original+1 && !strcmp(owner_client,b_id));
            assert(v_model.screen_on && v_model.last_activity_ms==now_ms && v_status.switch_feedback_until>now_ms);
            assert(ble_owner && peer.sin_port==intruder.sin_port && ble_peer.sin_port==b.sin_port);
            v_model.screen_on=false;wake_count=connection_changes;
            receive(2,yield,a,a_ble);assert(owner_generation==original+1);
            receive(2,request,b,b_ble);assert(owner_generation==original+1 && strstr(reply,"switched"));
            assert(!v_model.screen_on && connection_changes==wake_count); /* Mirrored retries cannot wake again. */
            /* An old copy cannot reclaim the device after the owner changes. */
            select_owner_locked(a_id,a_token);uint32_t latest=owner_generation;
            receive(2,request,b,false);assert(owner_generation==latest && strstr(reply,"stale"));
        }
    }
    puts("Quick handover: trusted ownership, yield acknowledgement, held keys, voice tails, duplicate mirrors, stale requests, timeouts and revocation PASS");
}
static void test_notification_id_compatibility(void) {
    const char *client="aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee";
    const char *ids[]={"ABCDEF01-2345-6789-ABCD-EF0123456789","abcdef01-2345-6789-abcd-ef0123456789","AbCdEf01-2345-6789-aBcD-eF0123456789"};
    char token[65],body[768];memset(token,'a',64);token[64]=0;
    struct sockaddr_in from=endpoint(0xc0a80102,51001);
    for(unsigned first=0;first<3;first++) {
        reset(false);assert(vibe_trusted_put(&v_computers,client,token));
        for(unsigned i=0;i<3;i++) {
            const char *id=ids[(first+i)%3];reply[0]=0;
            snprintf(body,sizeof(body),"{\"type\":\"agent.notify\",\"device\":\"aabbccddeeff\",\"client\":\"%s\",\"token\":\"%s\",\"id\":\"%s\",\"agent\":\"codex\",\"kind\":\"completed\",\"ttl_ms\":120000,\"expires\":4102444800}",client,token,id);
            receive(2,body,from,i%2);
            assert(alert_wakes==1 && strstr(reply,"accepted") && strstr(reply,id)); /* Echo the sender's spelling. */
            assert(v_status.agent_alert.count==(i?0U:1U) && !owner_client[0] && !post_count);
            if(!i) {assert(vibe_agent_tick(&v_status.agent_alert,now_ms,false));assert(vibe_agent_dismiss(&v_status.agent_alert));}
            else assert(!vibe_agent_tick(&v_status.agent_alert,now_ms,false)); /* No duplicate chime after dismissal. */
        }
        const char *invalid[]={"abcdef0123456789abcdef0123456789","abcdef01-2345-6789-abcd-ef012345678g","abcdef01-2345-6789-abcd-ef0123456789x","abcdef01_2345-6789-abcd-ef0123456789",""};
        for(unsigned i=0;i<sizeof(invalid)/sizeof(invalid[0]);i++) {
            snprintf(body,sizeof(body),"{\"type\":\"notification.probe\",\"device\":\"aabbccddeeff\",\"client\":\"%s\",\"token\":\"%s\",\"id\":\"%s\"}",client,token,invalid[i]);
            reply[0]=0;receive(2,body,from,i%2);assert(!reply[0] && !v_status.agent_alert.count);
        }
        snprintf(body,sizeof(body),"{\"type\":\"notification.probe\",\"device\":\"aabbccddeeff\",\"client\":\"%s\",\"token\":\"%s\",\"id\":\"%s\"}",client,token,ids[first]);
        receive(2,body,from,first%2);assert(strstr(reply,"ready") && strstr(reply,ids[first]));
        memset(strstr(body,token),'b',64);receive(2,body,from,false);assert(strstr(reply,"untrusted"));
        assert(!vibe_connect_identity("AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"));
    }
}
static void test_notification_observers(void) {
    test_notification_id_compatibility();
    reset(false);const char *a_id="11111111-1111-1111-1111-111111111111",*b_id="33333333-3333-3333-3333-333333333333";
    char a_token[65],b_token[65],body[768],status[400];memset(a_token,'a',64);a_token[64]=0;memset(b_token,'b',64);b_token[64]=0;
    assert(vibe_trusted_put(&v_computers,a_id,a_token) && vibe_trusted_put(&v_computers,b_id,b_token));
    struct sockaddr_in a=endpoint(0xc0a80102,51001),b=endpoint(0xc0a80103,51002);
    snprintf(status,sizeof(status),"{\"role\":\"pc\",\"type\":\"pc.status\",\"client\":\"%s\",\"device\":\"aabbccddeeff\",\"token\":\"%s\"}",a_id,a_token);receive(3,status,a,false);
    uint32_t owner=owner_generation;uint64_t seen=owner_seen;unsigned posts=post_count;
    snprintf(body,sizeof(body),"{\"type\":\"agent.notify\",\"device\":\"aabbccddeeff\",\"client\":\"%s\",\"token\":\"%s\",\"id\":\"44444444-4444-4444-4444-444444444444\",\"agent\":\"codex\",\"kind\":\"completed\",\"computerLabel\":\"Work Mac\",\"ttl_ms\":120000,\"expires\":4102444800}",b_id,b_token);
    v_model.recording=true;receive(2,body,b,false);assert(!v_status.agent_alert.count);v_model.recording=false;
    voice_streaming=true;receive(2,body,b,true);assert(!v_status.agent_alert.count);voice_streaming=false;
    assert(alert_wakes==0);receive(2,body,b,false);assert(v_status.agent_alert.count==1 && !strcmp(v_status.agent_alert.items[0].computer_name,"Work Mac"));
    assert(owner_generation==owner && owner_seen==seen && post_count==posts && peer.sin_port==a.sin_port);
    assert(strstr(reply,"accepted"));receive(2,body,b,true);assert(v_status.agent_alert.count==1);
    assert(vibe_trusted_configure(&v_computers,b_id,"Office","Office",false));receive(2,body,b,false);assert(strstr(reply,"disabled"));
    assert(vibe_trusted_remove(&v_computers,b_id));receive(2,body,b,false);assert(strstr(reply,"untrusted"));
    assert(owner_generation==owner && owner_seen==seen && peer.sin_port==a.sin_port);
    assert(alert_wakes==1); /* No second wake for duplicates, disabled or revoked sources. */
    /* Absolute expiry caps a deferred event instead of renewing its age at
     * every retry, even when clocks differ slightly. */
    const char *sample="{\"id\":\"55555555-5555-5555-5555-555555555555\",\"agent\":\"claude\",\"kind\":\"approval\",\"ttl_ms\":120000,\"expires\":1800000002}";
    cJSON *o=cJSON_Parse(sample);vibe_agent_alert_t alerts={0};
    assert(vibe_agent_notification(&alerts,o,&v_computers.entries[0],100,1800000000));
    assert(alerts.items[0].expires==2100 && alerts.count==1);
    assert(!vibe_agent_notification(&alerts,o,&v_computers.entries[0],100,1800000003));
    cJSON_ReplaceItemInObject(o,"ttl_ms",cJSON_CreateNumber(120001));
    assert(!vibe_agent_notification(&alerts,o,&v_computers.entries[0],100,1800000000));cJSON_Delete(o);
}
static void test_standby_status(void) {
    const char *client="11111111-1111-1111-1111-111111111111";
    char key[65];memset(key,'a',64);key[64]=0;
    const struct sockaddr_in wifi=endpoint(0xc0a80102,51001),ble=endpoint(0x7f000001,1);
    const char *format="{\"role\":\"pc\",\"type\":\"pc.status\",\"client\":\"%s\",\"device\":\"aabbccddeeff\","
        "\"token\":\"%s\",\"primaryTransport\":\"wifi\",\"epoch\":%u,\"tz\":480,\"idleHeartbeat\":10,"
        "\"audioReady\":true,\"hotkeyReady\":true,\"computerSwitch\":true,\"radioFormats\":3,"
        "\"voiceV2\":1,\"voiceRepair\":1,\"voiceReady\":1,\"voiceInterleave\":1,\"voiceFeedback\":1}";
    char status[600];
    for (int first_ble=0;first_ble<2;first_ble++) {
        reset(false);assert(vibe_trusted_put(&v_computers,client,key));
        now_ms=10000;
        snprintf(status,sizeof(status),format,client,key,1800000000u);
        receive(3,status,wifi,false);receive(3,status,ble,true);
        assert(ble_owner && hello_count==2 && post_count==2 && !pings);
        standby_test=true;post_count=hello_count=0;
        for (unsigned i=0;i<1800;i++) {
            now_ms+=1800;
            snprintf(status,sizeof(status),format,client,key,1800000002u+2*i);
            receive(3,status,first_ble?ble:wifi,first_ble);
            now_ms+=200;
            receive(3,status,first_ble?wifi:ble,!first_ble);
            assert(last_sent_ms==now_ms && owner_seen==now_ms && post_count==i+1);
            assert(wifi_seen>=now_ms-200 && ble_seen>=now_ms-200);
            assert(!vibe_peer_heartbeat_due(now_ms,last_sent_ms,owner_seen,true,10000));
        }
        assert(hello_count==2400 && pings==1200 && post_count==1800);
    }
    /* Never compact a changed status, old epoch, new endpoint or failed submission. */
    for (unsigned change=0;change<12;change++) {
        now_ms+=1000;
        snprintf(status,sizeof(status),format,client,key,1800100000u+change);
        fail_post=change==0;fail_hello=change==1;
        receive(3,status,wifi,false);
        fail_post=fail_hello=false;
        unsigned posts=post_count,full=hello_count,shorts=pings;
        struct sockaddr_in from=ble;
        if (change==2) memcpy(strstr(status,"\"tz\":480")+5,"420",3);
        if (change==3) memcpy(strstr(status,"\"audioReady\":true")+13,"null",4);
        if (change==4) ++revision;
        if (change==5) ++owner_generation;
        if (change==6) now_ms+=751;
        if (change==7) standby_test=false;
        if (change==8) memcpy(strstr(status,"\"voiceFeedback\":1")+16,"0",1);
        if (change==9) from.sin_port=htons(2);
        if (change==10) {ble_seen=now_ms-5000;}
        if (change==11) *strstr(status,"18001000")='2';
        receive(3,status,from,true);standby_test=true;
        assert(post_count==posts+1 && hello_count==full+1 && pings==shorts);
    }
    /* Failed short delivery falls back to a full reply, without another UI post. */
    now_ms+=1000;receive(3,status,wifi,false);receive(3,status,ble,true);
    now_ms+=1000;receive(3,status,wifi,false);
    unsigned posts=post_count,full=hello_count,shorts=pings;
    fail_ping=true;receive(3,status,ble,true);
    assert(hello_count==full+1 && post_count==posts && pings==shorts+1);
    reset(false);now_ms=10000;
    puts("Standby: 1800 dual-link rounds in either order, 1800 controller posts, 2400 hellos, 1200 pings, fallback PASS");
}
static void test_dual_owner(void) {
    reset(true);
    struct sockaddr_in a=endpoint(0xc0a80102,51001),b=endpoint(0xc0a80103,51002),ble=endpoint(8,1);
    const char *client="11111111-1111-1111-1111-111111111111",*id="ABCDEF01-2222-2222-2222-222222222222";
    char auth[400],control[512];
    snprintf(auth,sizeof(auth),"{\"role\":\"pc\",\"type\":\"pc.status\",\"client\":\"%s\",\"device\":\"aabbccddeeff\",\"token\":\"%s\"}",client,v_status.token);
    receive(3,auth,a,false);receive(3,auth,ble,true);
    unsigned original=post_count;
    for (unsigned i=0;i<5;i++) {
        snprintf(control,sizeof(control),"{\"type\":\"config.set\",\"client\":\"%s\",\"id\":\"%s\",\"device\":\"aabbccddeeff\",\"token\":\"%s\",\"ctrlBoot\":%u,\"ctrlOwner\":%u,\"dualControl\":%u}",
            client,i==2?"bad":id,v_status.token,i==0?1:boot_nonce,owner_generation+(i==1),i==3?2:1);
        receive(2,control,a,false);
        assert(post_count==original+(i==4) && peer.sin_port==a.sin_port);
    }
    receive(2,control,b,false);assert(post_count==original+1 && peer.sin_port==a.sin_port);
    receive(2,control,ble,true);assert(post_count==original+2 && posted_generation==owner_generation);
    uint8_t relay[1037]={8};
    process_packet(relay,sizeof(relay),&a,false);assert(!relay_count);
    v_status.update.phase=UPDATE_INSTALLING;
    unsigned before_discovery=hello_count;
    uint32_t before_owner=owner_generation;
    receive(3,"{\"v\":2,\"role\":\"pc\",\"port\":33333}",b,false);
    assert(hello_count==before_discovery+1 && !hello_authorized && !hello_checked && !hello_trusted);
    assert(peer.sin_port==a.sin_port && owner_generation==before_owner && post_count==original+2);
    receive(2,control,a,false);assert(post_count==original+2);
    process_packet(relay,sizeof(relay),&b,false);
    process_packet(relay,sizeof(relay)-1,&a,false);
    struct sockaddr_in reused=endpoint(9,1);process_packet(relay,sizeof(relay),&reused,true);
    assert(!relay_count);
    process_packet(relay,sizeof(relay),&a,false);process_packet(relay,14,&ble,true);
    assert(relay_count==2);
    uint64_t stamp=now_ms;now_ms+=120000;process_packet(relay,sizeof(relay),&a,false);
    receive(3,auth,b,false);assert(post_count==original+2 && peer.sin_port==a.sin_port);
    now_ms=stamp;
    // Losing the final carrier clears owner_seen. Only the same trusted
    // computer can reattach to a confirmed relay, even from a new endpoint.
    v_status.update.relay=true;
    memset(&peer,0,sizeof(peer));memset(&ble_peer,0,sizeof(ble_peer));
    wifi_seen=ble_seen=owner_seen=0;ble_owner=false;
    const char *second="55555555-5555-5555-5555-555555555555";
    const char *secret="bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    assert(vibe_trusted_put(&v_computers,second,secret));
    char alternate[400];
    snprintf(alternate,sizeof(alternate),"{\"role\":\"pc\",\"type\":\"pc.status\",\"client\":\"%s\",\"device\":\"aabbccddeeff\",\"token\":\"%s\"}",second,secret);
    receive(3,alternate,b,false);assert(!hello_authorized && !owner_seen);
    process_packet(relay,sizeof(relay),&b,false);assert(relay_count==2);
    receive(3,auth,b,false);
    assert(hello_authorized && owner_seen && owner_generation==before_owner && peer.sin_port==b.sin_port);
    process_packet(relay,sizeof(relay),&b,false);assert(relay_count==3);
    memset(&peer,0,sizeof(peer));owner_seen=wifi_seen=0;
    receive(3,auth,ble,true);
    assert(hello_authorized && ble_owner && owner_generation==before_owner);
    process_packet(relay,sizeof(relay),&ble,true);assert(relay_count==4);
    receive(3,auth,a,false);
    release_after_send=true;
    process_packet(relay,14,&ble,true);assert(relay_count==4);
    release_generation=owner_generation;
    release_reply=malloc(4);strcpy(release_reply,"ACK");finish_release();
    assert(!release_reply && final_acks==1 && !owner_client[0] && !ble_owner);
    v_status.update.phase=UPDATE_WAIT;
}
int main(void) {
    test_dual_owner();
    test_standby_status();
    test_notification_observers();
    struct sockaddr_in a=endpoint(0xc0a80102,51001),b=endpoint(0xc0a80103,51002),ble=endpoint(0x7f000001,1);
    const char *client="11111111-1111-1111-1111-111111111111",*request="22222222-2222-2222-2222-222222222222";
    const char *credential="bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    char auth[400],pair[400],ask[512];
    snprintf(auth,sizeof(auth),"{\"role\":\"pc\",\"type\":\"pc.status\",\"client\":\"%s\",\"device\":\"aabbccddeeff\",\"token\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"}",client);
    snprintf(pair,sizeof(pair),"{\"type\":\"pair\",\"client\":\"%s\",\"request\":\"%s\",\"device\":\"aabbccddeeff\",\"token\":\"%s\"}",client,request,credential);
    snprintf(ask,sizeof(ask),"{\"type\":\"connection.request\",\"client\":\"%s\",\"request\":\"%s\",\"device\":\"aabbccddeeff\",\"digest\":\"%s\",\"name\":\"Office Mac\"}",client,request,credential);
    reset(true);receive(3,"{\"role\":\"pc\"}",a,false);assert(!peer.sin_port && !post_count && hello_count==1);
    receive(3,auth,a,false);assert(hello_authorized && post_count==1 && peer.sin_port==a.sin_port);
    uint8_t media[V_RADIO_PACKET]={5};unsigned before_media=media_count;
    process_packet(media,sizeof(media),&b,false);assert(media_count==before_media);
    process_packet(media,sizeof(media),&a,false);assert(media_count==before_media+1);
    process_packet(media,sizeof(media),&ble,true);assert(media_count==before_media+1);
    uint32_t generation=owner_generation;
    receive(3,auth,ble,true);assert(hello_authorized && ble_owner && peer.sin_port==a.sin_port && owner_generation==generation);
    uint8_t feedback[V_VOICE_FEEDBACK_BYTES]={V_VOICE_FEEDBACK_TYPE,1};
    memset(feedback+2,0xaa,32);feedback[34]=1;feedback[42]=1;
    unsigned feedback_before=feedback_count,posted_before_feedback=post_count;
    v_status.heartbeat_ms=5000;
    process_packet(feedback,sizeof(feedback),&a,false);assert(feedback_count==feedback_before);
    v_status.voice_feedback=true;
    process_packet(feedback,sizeof(feedback),&b,false);assert(feedback_count==feedback_before);
    process_packet(feedback,sizeof(feedback),&a,false);assert(feedback_count==feedback_before+1);
    process_packet(feedback,sizeof(feedback),&ble,true);assert(feedback_count==feedback_before+2);
    feedback[2]^=1;process_packet(feedback,sizeof(feedback),&a,false);feedback[2]^=1;
    assert(feedback_count==feedback_before+2 && post_count==posted_before_feedback);
    release_after_send=true;process_packet(feedback,sizeof(feedback),&a,false);release_after_send=false;
    assert(feedback_count==feedback_before+2);
    uint64_t saved_now=now_ms;now_ms+=120000;process_packet(feedback,sizeof(feedback),&a,false);now_ms=saved_now;
    assert(feedback_count==feedback_before+2);
    char repair[512];unsigned posted_before_repair=post_count,repairs_before=repair_count;
    const char *repair_frames[]={"[1,2]","[]","[0.5]","[-1]","[2000]","[null]","[1,2,3,4,5]","1","[1e999]"};
    for(unsigned i=0;i<sizeof(repair_frames)/sizeof(repair_frames[0]);i++) {
        snprintf(repair,sizeof(repair),"{\"type\":\"voice.repair\",\"client\":\"%s\",\"device\":\"aabbccddeeff\",\"token\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"voiceSession\":\"123456789abcdef0\",\"frames\":%s}",client,repair_frames[i]);
        receive(2,repair,a,false);
    }
    assert(repair_count==repairs_before+1 && post_count==posted_before_repair);
    snprintf(repair,sizeof(repair),"{\"type\":\"voice.repair\",\"client\":\"%s\",\"device\":\"aabbccddeeff\",\"token\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"voiceSession\":\"123456789abcdef0\",\"frames\":[2]}",client);
    receive(2,repair,b,false);assert(repair_count==repairs_before+1); /* Token alone cannot replace the endpoint. */
    receive(2,repair,ble,true);assert(repair_count==repairs_before+2);
    release_after_send=true;receive(2,repair,a,false);assert(repair_count==repairs_before+2);release_after_send=false;
    memset(strstr(repair,"aaaaaaaa"),'c',64);receive(2,repair,a,false);assert(repair_count==repairs_before+2);
    unsigned saved_repairs=repair_count;
    const char *repair_ids[]={"0","-1","true","1.5","4294967296","1e999","42"};
    for(unsigned i=0;i<sizeof(repair_ids)/sizeof(repair_ids[0]);i++) {
        snprintf(repair,sizeof(repair),"{\"type\":\"voice.repair\",\"client\":\"%s\",\"device\":\"aabbccddeeff\",\"token\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"voiceSession\":\"123456789abcdef0\",\"frames\":[2],\"repairID\":%s}",client,repair_ids[i]);
        receive(2,repair,a,false);
    }
    assert(repair_count==saved_repairs+1 && last_repair_id==42);
    process_packet(media,sizeof(media),&ble,true);assert(media_count==before_media+2);
    char other[400];strcpy(other,auth);memset(strstr(other,client),'3',8);
    receive(3,other,b,false);assert(!hello_authorized && peer.sin_port==a.sin_port && owner_generation==generation);
    receive(2,pair,b,false);assert(post_count==2); /* No physical approval, even for a bound device. */
    receive(2,ask,b,false);assert(strstr(reply,"pending") && v_status.connection_request.replacing && peer.sin_port==a.sin_port);
    uint64_t deadline=v_status.connection_request.until;
    now_ms+=1000;receive(2,ask,ble,true);assert(v_status.connection_request.until==deadline); /* A shared request across both links. */
    receive(2,pair,b,false);assert(post_count==2);
    vibe_connect_decide(&v_status.connection_request,true,now_ms);
    strcpy(other,pair);memset(strstr(other,credential),'c',64);receive(2,other,b,false);assert(post_count==2);
    receive(2,pair,b,false);assert(post_count==3 && posted_generation==0 && commit_peer.sin_port==b.sin_port && !commit_ble);
    assert(peer.sin_port==a.sin_port && owner_generation==generation); /* Persistence/commit belongs to the controller. */
    now_ms+=20001;receive(2,pair,b,false);assert(post_count==3 && v_status.connection_request.phase==V_CONNECT_EXPIRED);
    reset(false);v_model.recording=true;receive(2,ask,b,false);assert(strstr(reply,"busy") && v_status.connection_request.phase==V_CONNECT_NONE);
    v_model.recording=false;receive(2,ask,b,false);vibe_connect_decide(&v_status.connection_request,false,now_ms);
    receive(2,ask,b,false);assert(strstr(reply,"denied"));receive(2,pair,b,false);assert(!post_count);
    vibe_connection_request_t r={0};
    assert(!vibe_connect_begin(&r,"bad",request,credential,"Mac",false,1));
    assert(!vibe_connect_begin(&r,client,request,credential,"Mac\nspoof",false,1));
    assert(vibe_connect_begin(&r,client,request,credential,"Mac",false,1));
    assert(!vibe_connect_begin(&r,request,client,credential,"Other",false,2));
    vibe_connect_tick(&r,45001);assert(r.phase==V_CONNECT_EXPIRED);vibe_connect_decide(&r,true,45002);assert(r.phase==V_CONNECT_EXPIRED);
    assert(!locks[1] && !locks[2]);
    reset(true);receive(3,auth,a,false);receive(3,auth,ble,true);
    char preferred[512];snprintf(preferred,sizeof(preferred),"%.*s,\"primaryTransport\":\"bluetooth\"}",(int)strlen(auth)-1,auth);
    receive(3,preferred,ble,true);
    assert(prefer_ble && !vibe_peer_use_wifi(now_ms,wifi_seen,ble_seen,true,ble_owner,prefer_ble));
    char rejected[512];snprintf(rejected,sizeof(rejected),"%.*s,\"primaryTransport\":\"wifi\"}",(int)strlen(auth)-1,auth);
    memset(strstr(rejected,"aaaaaaaa"),'c',64);
    receive(3,rejected,b,false);assert(prefer_ble); /* Unauthenticated cannot change routing. */
    snprintf(rejected,sizeof(rejected),"%.*s,\"primaryTransport\":\"wifi\"}",(int)strlen(auth)-1,auth);
    memset(strstr(rejected,client),'3',8);
    receive(3,rejected,b,false);assert(prefer_ble); /* A different client cannot change an occupied session. */
    snprintf(preferred,sizeof(preferred),"%.*s,\"primaryTransport\":\"wifi\"}",(int)strlen(auth)-1,auth);
    receive(3,preferred,a,false);
    assert(!prefer_ble && vibe_peer_use_wifi(now_ms,wifi_seen,ble_seen,true,ble_owner,prefer_ble));
    for (unsigned cycle=0;cycle<100;cycle++) {
        reset(true);receive(3,auth,a,false);receive(3,auth,ble,true);
        uint32_t old_generation=owner_generation;unsigned before=post_count;
        v_status.token[0]=0;v_computers=(vibe_trusted_computers_t){0};v_legacy_computer=false;release_generation=owner_generation;release_after_send=true;last_sent_ms=now_ms;
        finish_release();
        assert(!peer.sin_port && !ble_peer.sin_port && !ble_owner && !owner_client[0] && !owner_seen && !last_sent_ms);
        assert(hello_checked && !hello_authorized); /* Immediate explicit revocation notice to the old endpoints. */
        assert(owner_generation==old_generation+1 && !release_after_send && !v_status.ble_peer);
        receive(3,auth,ble,true);assert(!hello_authorized && post_count==before); /* Retained transport grants no application authority. */
        receive(2,ask,ble,true);assert(strstr(reply,"pending") && !v_status.connection_request.replacing);
        receive(2,pair,ble,true);assert(post_count==before); /* Still requires a fresh physical decision. */
        vibe_connect_decide(&v_status.connection_request,true,now_ms);
        receive(2,pair,ble,true);assert(post_count==before+1 && commit_ble);
        reset(true);receive(3,auth,ble,true);old_generation=owner_generation;
        release_generation=owner_generation-1;release_after_send=true;finish_release();
        assert(ble_owner && owner_generation==old_generation && owner_client[0]); /* Late release cannot revoke a replacement session. */
        release_generation=owner_generation;release_after_send=true;finish_release();
        assert(v_status.token[0] && !ble_owner); /* Ordinary disconnect retains the credential. */
    }
    const char *client_b="33333333-3333-3333-3333-333333333333";
    reset(true);receive(3,auth,a,false);
    assert(vibe_trusted_matches(&v_computers,client,"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"));
    assert(vibe_trusted_put(&v_computers,client_b,credential));v_legacy_computer=false;
    char auth_b[512];snprintf(auth_b,sizeof(auth_b),"{\"role\":\"pc\",\"type\":\"pc.status\",\"client\":\"%s\",\"device\":\"aabbccddeeff\",\"token\":\"%s\"}",client_b,credential);
    for (unsigned cycle=0;cycle<100;cycle++) {
        receive(3,auth,a,false);receive(3,auth,ble,true);
        uint32_t owner_a=owner_generation;unsigned posted_a=post_count;
        receive(3,auth_b,b,false);
        assert(hello_trusted && !hello_authorized && owner_generation==owner_a && post_count==posted_a);
        assert(!strcmp(owner_client,client) && ble_owner); /* Healthy A is not preempted. */
        receive(2,auth_b,b,false);assert(post_count==posted_a); /* Knowing a key grants no active commands. */
        now_ms+=15001; /* Both A paths have missed their lease, not just BLE. */
        receive(3,auth_b,b,false);
        assert(hello_authorized && hello_trusted && !strcmp(owner_client,client_b));
        assert(owner_generation!=owner_a && !ble_owner && !strcmp(v_status.token,credential));
        assert(v_computers.count==2); /* Handoff never revokes the other computer. */
        receive(3,auth,a,false);assert(hello_trusted && !hello_authorized);
        unsigned posted_b=post_count;receive(2,auth,a,false);assert(post_count==posted_b);
        now_ms+=15001;
        receive(3,auth,a,false);assert(hello_authorized && !strcmp(owner_client,client));
    }
    /* An idle device cannot be seized by an arbitrary delayed business command. */
    now_ms+=15001;unsigned before_idle=post_count;
    receive(2,auth_b,b,false);assert(post_count==before_idle && !strcmp(owner_client,client));
    v_model.recording=true;receive(3,auth_b,b,false);assert(!hello_authorized && hello_trusted);
    v_model.recording=false;
    receive(2,ask,b,false);receive(3,auth_b,b,false);
    assert(!hello_authorized && hello_trusted); /* Explicit confirmation has priority over auto-claim. */
    v_status.connection_request=(vibe_connection_request_t){0};
    receive(3,auth_b,b,false);assert(hello_authorized);
    assert(vibe_trusted_remove(&v_computers,client_b));v_status.token[0]=0;
    release_generation=owner_generation;release_after_send=true;finish_release();
    receive(3,auth_b,b,false);assert(!hello_authorized && !hello_trusted);
    receive(3,auth,a,false);assert(hello_authorized && hello_trusted && v_computers.count==1);
    const char *more[]={client_b,"44444444-4444-4444-4444-444444444444","55555555-5555-5555-5555-555555555555"};
    for (unsigned i=0;i<3;i++) {
        char key[65];memset(key,'b'+(int)i,64);key[64]=0;
        assert(vibe_trusted_put(&v_computers,more[i],key));
    }
    char full[512];snprintf(full,sizeof(full),"{\"type\":\"connection.request\",\"client\":\"66666666-6666-6666-6666-666666666666\",\"request\":\"%s\",\"device\":\"aabbccddeeff\",\"digest\":\"%s\",\"name\":\"New Mac\"}",request,credential);
    receive(2,full,b,false);assert(strstr(reply,"full") && v_status.connection_request.phase==V_CONNECT_NONE);
    assert(!strcmp(owner_client,client) && v_computers.count==4);
    receive(2,ask,a,false);assert(strstr(reply,"pending")); /* Existing computers can rotate their credential when full. */
    test_quick_switch();
    puts("Connection ingress: physical approval, credential commitment, timeout, refusal, busy, dual link, generation isolation and 100 unpair/re-pair cycles PASS");
}
