"""Execute the actual network control dispatcher with bounded queue/SDK stubs."""
from pathlib import Path
import os
import subprocess
import tempfile

ROOT=Path(__file__).resolve().parents[2]
source=(ROOT/'main/vibe/network.c').read_text()
begin=source.index('static void service_voice(void) {')
end=source.index('\nstatic void ui_provision(',begin)
dispatcher=source[begin:end]
preamble=r'''
#include "messages.h"
#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static QueueHandle_t tx_queue=(void*)1;
static SemaphoreHandle_t peer_mutex=(void*)2;
static uint32_t owner_generation=7;
static bool release_after_send,locked,fail_eid,receiver_acknowledged=true;
static unsigned event_sequence,now,serviced,max_gap,submissions,first_eid,maintained;
static vibe_outbound_t items[32];
static unsigned head,tail;
int xQueueReceive(QueueHandle_t queue,void *out,unsigned wait) {
    assert(queue==tx_queue && !wait && !locked);
    if(head==tail)return 0;
    *(vibe_outbound_t*)out=items[head++];return pdTRUE;
}
unsigned uxQueueMessagesWaiting(QueueHandle_t queue) {assert(queue==tx_queue);return tail-head;}
int xSemaphoreTake(SemaphoreHandle_t lock,unsigned wait) {
    (void)wait;assert(lock==peer_mutex && !locked);locked=true;return pdTRUE;
}
int xSemaphoreGive(SemaphoreHandle_t lock) {
    assert(lock==peer_mutex && locked);locked=false;return pdTRUE;
}
static bool vibe_voice_uplink_can_overtake_control(void) {return receiver_acknowledged;}
static void apply_wifi_power(void) {assert(!locked);}
static uint8_t net_packet[VIBE_JSON_MAX+2];
static void vibe_voice_uplink_service(bool may_transmit,uint8_t *scratch) {
    assert(scratch==net_packet+1);
    assert(!locked);++maintained;
    if(!may_transmit)return;
    if(now-serviced>max_gap)max_gap=now-serviced;
    serviced=now;
}
static void submit(const char *json,uint32_t owner) {
    assert(!locked && owner==owner_generation && json && !release_after_send);
    unsigned eid=0;
    if(sscanf(json,"{\"eid\":%u}",&eid)==1) {
        if(!first_eid)first_eid=eid;
        assert(eid==first_eid);
    }
    now+=50;++submissions; /* A pressured control send uses its entire budget. */
}
static void send_json_both(const char *json,uint32_t owner,bool critical) {assert(critical==(strstr(json,"eid")!=NULL));submit(json,owner);}
static int send_packet(unsigned type,const void *json,size_t n,uint32_t owner) {
    assert(type==2 && n==strlen(json));submit(json,owner);return 0;
}
typedef struct {unsigned eid;} cJSON;
static cJSON *cJSON_Parse(const char *text) {return !strcmp(text,"invalid")?NULL:calloc(1,sizeof(cJSON));}
static cJSON *cJSON_AddNumberToObject(cJSON *o,const char *key,unsigned number) {
    assert(!strcmp(key,"eid"));if(fail_eid)return NULL;o->eid=number;return o;
}
static char *cJSON_PrintUnformatted(cJSON *o) {
    char *line=malloc(32);assert(line);snprintf(line,32,"{\"eid\":%u}",o->eid);return line;
}
static void cJSON_Delete(cJSON *o) {free(o);}
static void enqueue(vibe_delivery_t delivery,uint32_t owner,const char *json) {
    assert(tail<32);char *copy=malloc(strlen(json)+1);assert(copy);strcpy(copy,json);
    items[tail++]=(vibe_outbound_t){.json=copy,.owner=owner,.delivery=delivery};
}
'''
main=r'''
int main(void) {
    for(unsigned i=0;i<8;i++)enqueue(V_DELIVERY_PRIMARY,7,"{}");
    assert(!send_outbound());assert(head==4 && submissions==4 && max_gap==50);
    assert(send_outbound());assert(head==8 && submissions==8 && max_gap==50);
    enqueue(V_DELIVERY_CRITICAL,7,"{}");
    enqueue(V_DELIVERY_BOTH,7,"{}");
    send_outbound();assert(submissions==12 && first_eid==1 && event_sequence==1 && max_gap==50);
    unsigned previous=submissions;
    enqueue(V_DELIVERY_CRITICAL,6,"{}");
    send_outbound();assert(submissions==previous); /* Stale owner is discarded. */
    release_after_send=true;enqueue(V_DELIVERY_CRITICAL,7,"{}");
    send_outbound();assert(submissions==previous);release_after_send=false;
    enqueue(V_DELIVERY_CRITICAL,7,"invalid");
    send_outbound();assert(submissions==previous);
    fail_eid=true;enqueue(V_DELIVERY_CRITICAL,7,"{}");
    send_outbound();assert(submissions==previous && head==tail && !locked);
    receiver_acknowledged=false;
    for(unsigned i=0;i<6;i++)enqueue(V_DELIVERY_PRIMARY,7,"{}");
    unsigned last_service=serviced,last_maintenance=maintained;
    assert(!send_outbound() && serviced==last_service && maintained>last_maintenance);
    assert(send_outbound() && serviced==now); /* Older peers see all control, including start, before audio. */
    puts("Production control dispatcher: bounded batches, voice fairness, shared mirror identity, stale owner and allocation faults PASS");
}
'''
with tempfile.TemporaryDirectory(prefix='vibe-outbound-') as directory:
    target=Path(directory)
    (target/'main.c').write_text(preamble+dispatcher+main)
    subprocess.run([os.getenv('CC','cc'),'-std=c11','-Wall','-Wextra','-Werror',
                    '-fsanitize=address,undefined','-I'+str(ROOT/'tests/vibe/stubs'),
                    '-I'+str(ROOT/'main/vibe'),str(target/'main.c'),'-o',str(target/'test')],check=True)
    subprocess.run([str(target/'test')],check=True)

# Exercise the production discovery formatter at the protocol's numeric bounds.
# The public BLE characteristic must fit ATT; private replies need one type byte
# plus their terminating NUL in VIBE_DISCOVERY_MAX.
start=source.index('static int format_discovery(')
end=source.index('\nstatic bool hello_to(',start)
formatter=source[start:end]
metadata=source[source.index('static void publish_metadata_if_changed('):source.index('static int idle_receive_wait(')]
limit=int(__import__('re').search(r'#define VIBE_DISCOVERY_MAX (\d+)',(ROOT/'main/vibe/vibe.h').read_text()).group(1))
fixture=r'''
#include <assert.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
typedef struct {bool paired,busy,wifi,standby;char device[18],ip[16],firmware[12];uint32_t revision,owner;} link_snapshot_t;
static uint32_t boot_nonce=UINT32_MAX;
static unsigned publications;
static void vibe_ble_publish_metadata(const char *text,size_t n) {
    assert(n==strlen(text) && n<512 && !strstr(text,"standby"));++publications;
}
#ifdef strlcpy
#undef strlcpy
#endif
#define strlcpy(dst,src,n) snprintf(dst,n,"%s",src)
static uint64_t vibe_now(void){return UINT64_MAX;}
static link_snapshot_t link_snapshot(void){return (link_snapshot_t){.device="aa:bb:cc:dd:ee:ff",.firmware="123.456.789",.ip="255.255.255.255",.wifi=true,.standby=true,.revision=UINT32_MAX,.owner=UINT32_MAX};}
'''
with tempfile.TemporaryDirectory(prefix='vibe-discovery-') as directory:
 p=Path(directory)
 main=f'''
int main(void) {{char text[{limit}];
 int n=vibe_discovery_json(text,sizeof(text)-1,false,true,false);assert(n>0 && n<{limit}-1);
 assert(strstr(text,"agentMulti") && strstr(text,"computers"));
 assert(strstr(text,"standby\\":0"));
 n=vibe_discovery_json(text,sizeof(text)-1,true,true,true);assert(n>0 && strstr(text,"standby\\":1"));
 assert(strstr(text,"dualControl") && strstr(text,"otaRelay") && strstr(text,"firmwareVersion") && strstr(text,"123.456.789"));
 n=vibe_discovery_json(text,sizeof(text),false,false,false);assert(n>0 && n<=512);
 assert(!strstr(text,"dualControl") && !strstr(text,"firmwareVersion"));
 assert(vibe_discovery_json(text,16,false,true,false)==0);
 link_snapshot_t state=link_snapshot();
 for(unsigned i=0;i<3600;i++)publish_metadata_if_changed(state);
 assert(publications==1);
 state.standby=false;state.owner=2;publish_metadata_if_changed(state);
 assert(publications==1);
 state.busy=true;publish_metadata_if_changed(state);
 state.paired=true;publish_metadata_if_changed(state);
 state.ip[0]='1';publish_metadata_if_changed(state);
 state.wifi=false;publish_metadata_if_changed(state);
 assert(publications==5);
 puts("Discovery formatter: maximum numeric widths, bounded replies and ATT metadata PASS");return 0;}}
'''
 (p/'formatter.c').write_text(fixture+formatter+metadata+main)
 subprocess.run([os.getenv('CC','cc'),'-std=c11','-Wall','-Wextra','-Werror',str(p/'formatter.c'),'-o',str(p/'test')],check=True)
 subprocess.run([str(p/'test')],check=True)

# Exercise the actual standby wait with a local descriptor pair standing in
# for the ESP-IDF event counter. Inject ingress just after the queue check.
signal=source[source.index('static bool signal_idle_receiver(void) {'):source.index('void vibe_receive_ble(')]
wait=source[source.index('static int idle_receive_wait('):source.index('static void network_task(')]
fixture=r'''
#include <assert.h>
#include <stdbool.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <sys/select.h>
#include <unistd.h>
enum {VIBE_PORTAL_DATA_READY=1};
static int udp,idle_fd,ble_rx_queue=1,tx_queue=2,net_commands=3,queued,inject,checks;
static atomic_bool idle_waiting,ble_reconcile;
static bool signal_idle_receiver(void);
static int uxQueueMessagesWaiting(int queue) {
    assert(queue>=1 && queue<=3 && atomic_load(&idle_waiting));
    if (queue==1) ++checks;
    if (inject) {inject=0;assert(signal_idle_receiver());}
    return queued==queue;
}
static int counter_out;
static ssize_t signal_counter(int fd,const void *bytes,size_t n) {
    assert(fd==idle_fd);
    return write(counter_out,bytes,n);
}
#define write signal_counter
'''
main=r'''
int main(void) {
    int counter[2],data[2];
    assert(pipe(counter)==0 && pipe(data)==0);
    idle_fd=counter[0];counter_out=counter[1];udp=data[0];
    assert(!signal_idle_receiver());
    ble_reconcile=true;assert(idle_receive_wait(1000)==0 && !checks);ble_reconcile=false;
    queued=1;assert(idle_receive_wait(1000)==0 && !atomic_load(&idle_waiting));
    queued=0;inject=1;assert(idle_receive_wait(1000)==0 && !atomic_load(&idle_waiting));
    assert(checks==2 && !inject);
    queued=2;assert(idle_receive_wait(1000)==0);
    queued=3;assert(idle_receive_wait(1000)==0);queued=0;
    /* Counter drained. A simultaneous UDP packet remains readable. */
    assert(write(data[1],"x",1)==1);
    inject=1;assert(idle_receive_wait(1000)==1);
    char byte;assert(read(udp,&byte,1)==1 && byte=='x');
    assert(idle_receive_wait(0)==0 && !atomic_load(&idle_waiting));
    close(idle_fd);assert(idle_receive_wait(0)<0 && !atomic_load(&idle_waiting));
    close(data[0]);close(data[1]);close(counter_out);
    puts("Idle receive: queued BLE, wake during wait, simultaneous LAN, timeout and select failure PASS");
}
'''
with tempfile.TemporaryDirectory(prefix='vibe-standby-') as directory:
    p=Path(directory)
    (p/'idle.c').write_text(fixture+signal+'\n#undef write\n'+wait+main)
    subprocess.run([os.getenv('CC','cc'),'-std=c11','-Wall','-Wextra','-Werror','-fsanitize=address,undefined',
                    str(p/'idle.c'),'-o',str(p/'test')],check=True)
    subprocess.run([str(p/'test')],check=True,timeout=5)

# Run the production order of coexistence / modem operations, including an
# unconfirmed Wi-Fi write, loss of one transport, and a failed SDK request.
policy=source[source.index('#if CONFIG_ESP_COEX_POWER_MANAGEMENT\nstatic vibe_coex_power_t'):begin]
fixture=r'''
#include "wifi_power.h"
#include <assert.h>
#include <stdatomic.h>
#include <stdio.h>
#include <arpa/inet.h>
#define ESP_LOGI(...) ((void)0)
#define ESP_LOGW(...) ((void)0)
#define xSemaphoreTake(...) ((void)0)
#define xSemaphoreGive(...) ((void)0)
typedef int esp_err_t;
typedef int wifi_ps_type_t;
enum { ESP_OK=0,WIFI_PS_NONE=1,WIFI_PS_MAX_MODEM=2,WIFI_PS_MIN_MODEM=3 };
static bool ble_owner,standby,wifi_online,wifi_started,ap_started,ble_active,ble_quiet,capture_requested,ota_transfer;
static bool coex_on,coex_fail,stale_ps;
static atomic_bool radio_streaming,voice_streaming;
static uint64_t wifi_seen,retry_power_at,standby_wifi_seen,now;
static struct sockaddr_in ble_peer;
static vibe_wifi_power_t wifi_power;
static vibe_wifi_power_action_t failed_power;
static int applied,calls,coex_calls;
static uint64_t vibe_now(void) {return now;}
static int esp_wifi_set_ps(int mode) {
    assert(!coex_on || mode==WIFI_PS_MAX_MODEM || coex_fail);
    ++calls;applied=mode;return ESP_OK;
}
static int esp_wifi_get_ps(int *mode) {*mode=stale_ps?WIFI_PS_MIN_MODEM:applied;return ESP_OK;}
#if CONFIG_ESP_COEX_POWER_MANAGEMENT
static uint64_t ble_seen;
static uint32_t owner_generation=1;
static int esp_wifi_coex_pwr_configure(bool target) {
    assert(wifi_started);
    if (target) assert(!ap_started && applied==WIFI_PS_MAX_MODEM && !stale_ps);
    ++coex_calls;
    if (coex_fail) return 1;
    coex_on=target;return ESP_OK;
}
#endif
static bool dual_rate;
static void vibe_ble_link_mode(bool active,uint16_t handle,bool quiet,bool long_dual) {
    dual_rate=long_dual;
    assert(handle==(ble_owner?7:UINT16_MAX));ble_active=active;ble_quiet=quiet;
}
static void vibe_voice_power(bool active){(void)active;}
'''
main=r'''
int main(void) {
    now=1000;wifi_seen=900;ble_peer.sin_port=htons(8);
    standby=true;ble_owner=true;apply_wifi_power();
    assert(ble_quiet && !calls && !coex_calls);
    ble_owner=false;wifi_online=wifi_started=true;apply_wifi_power();
    assert(applied==WIFI_PS_MAX_MODEM && !coex_on);
    standby=false;apply_wifi_power();assert(applied==WIFI_PS_MIN_MODEM);
    standby=true;ble_owner=true;stale_ps=true;
#if CONFIG_ESP_COEX_POWER_MANAGEMENT
    ble_seen=850;
#endif
    apply_wifi_power();assert(!coex_on && wifi_power.mode==V_WIFI_POWER_UNCHANGED);
    int writes=calls;
    now=2999;apply_wifi_power();assert(calls==writes);
    now=3000;stale_ps=false;apply_wifi_power();assert(calls==writes+1);
    assert(wifi_power.mode==V_WIFI_POWER_STANDBY && coex_on==CONFIG_ESP_COEX_POWER_MANAGEMENT);
    int transitions=coex_calls;
    for (int i=0;i<200;i++) apply_wifi_power();
    assert(transitions==coex_calls && calls==writes+1);
    capture_requested=true;apply_wifi_power();
    assert(ble_active && !ble_quiet && !coex_on && applied==WIFI_PS_NONE);
    voice_activity(true);
    capture_requested=false;apply_wifi_power();
    assert(ble_active && !ble_quiet && !coex_on && applied==WIFI_PS_NONE);
    radio_streaming=true;voice_activity(false);assert(ble_active && applied==WIFI_PS_NONE);
    radio_streaming=false;apply_wifi_power();assert(!ble_active && applied==WIFI_PS_MAX_MODEM);
#if CONFIG_ESP_COEX_POWER_MANAGEMENT
    assert(coex_on && standby_wifi_seen==850);
    now=5350;wifi_seen=now;apply_wifi_power();
    assert(!coex_on && applied==WIFI_PS_MAX_MODEM);
    ble_seen=now;apply_wifi_power();assert(!coex_on);
    now=65350;wifi_seen=ble_seen=now;coex_fail=true;apply_wifi_power();
    assert(!coex_on && applied==WIFI_PS_MAX_MODEM);
    coex_fail=false;apply_wifi_power();assert(!coex_on);
    now+=30000;wifi_seen=ble_seen=now;apply_wifi_power();assert(coex_on);
    for(unsigned n=0;n<=15;n++) {
        now+=2000;wifi_seen=ble_seen=now;apply_wifi_power();
        assert(dual_rate==(n==15));
    }
    coex_fail=true;voice_activity(true);assert(applied==WIFI_PS_NONE && !dual_rate);
    coex_fail=false;now+=2000;apply_wifi_power();assert(!coex_on);
    voice_activity(false);
#endif
    ap_started=true;apply_wifi_power();assert(!coex_on && applied==WIFI_PS_MIN_MODEM);
    puts("Network power: Wi-Fi/BLE, dual, readback, restoration, SDK failures, portal PASS");
}
'''
with tempfile.TemporaryDirectory(prefix='vibe-power-') as directory:
    p=Path(directory)
    (p/'power.c').write_text(fixture+policy+main)
    for enabled in [0,1]:
        subprocess.run([os.getenv('CC','cc'),'-std=c11','-Wall','-Wextra','-Werror','-fsanitize=address,undefined',
                        '-I'+str(ROOT/'main/vibe'),f'-DCONFIG_ESP_COEX_POWER_MANAGEMENT={enabled}',
                        str(p/'power.c'),'-o',str(p/'test')],check=True)
        subprocess.run([str(p/'test')],check=True)

# Exercise the sender itself, including reused connection handles and the
# distinction between local submission success and an application receipt.
routes=source[source.index('static bool ble_endpoint_current('):source.index('unsigned vibe_voice_links(')]
routes+=source[source.index('static void send_to_attachments('):source.index('void vibe_network_radio_activity(')]
fixture=r'''
#include "peer.h"
#include <assert.h>
#include <arpa/inet.h>
#include <stdio.h>
#include <string.h>
#define VIBE_JSON_MAX 1536
#define ESP_LOGI(...) ((void)0)
#define portMAX_DELAY 0
static int udp=1,peer_mutex=1;
static unsigned owner_timeout=15000,owner_generation=7,ble_generation=19;
static uint64_t now=1000,wifi_seen=800,ble_seen=900,last_sent_ms;
static bool release_after_send,prefer_ble,ble_owner=true,voice_streaming,locked;
static bool fail_wifi,fail_ble;
static uint8_t net_packet[VIBE_JSON_MAX+2];
static struct sockaddr_in peer,ble_peer;
static char sent[16];
static unsigned order;
static uint64_t vibe_now(void){return now;}
static void xSemaphoreTake(int lock,int wait){assert(!locked && lock==1 && !wait);locked=true;}
static void xSemaphoreGive(int lock){assert(locked && lock==1);locked=false;}
static bool vibe_ble_generation_matches(uint16_t handle,uint32_t generation){
    assert(!locked && handle==8);return generation==ble_generation;
}
static int capture_udp(int fd,const uint8_t *packet,size_t length,int flags,struct sockaddr *to,size_t bytes) {
    assert(!locked && fd==1 && flags==MSG_DONTWAIT && bytes==sizeof(peer) && !memcmp(to,&peer,bytes));
    assert(length==3 && !memcmp(packet,"\x02{}",3));sent[order++]='w';return fail_wifi?-1:(int)length;
}
#define sendto capture_udp
static int vibe_ble_send_to(uint16_t handle,unsigned type,const void *data,size_t length) {
    assert(!locked && handle==8 && type==2 && length==2 && !memcmp(data,"{}",2));
    sent[order++]='b';return fail_ble?-1:0;
}
static int vibe_ble_try_control(uint16_t handle,const void *data,size_t length) {
    int result=vibe_ble_send_to(handle,2,data,length);sent[order-1]='t';return result;
}
static void check(const char *expected){
    assert(!locked && order==strlen(expected) && !memcmp(sent,expected,order));order=0;
}
'''
main=r'''
int main(void) {
    peer.sin_addr.s_addr=htonl(0xc0a80102);peer.sin_port=htons(41000);
    ble_peer.sin_addr.s_addr=htonl(19);ble_peer.sin_port=htons(9);
    assert(send_packet(2,"{}",2,7)==0 && last_sent_ms==now);check("w");
    fail_wifi=true;assert(send_packet(2,"{}",2,7)==0);check("wb");
    fail_wifi=false;prefer_ble=true;fail_ble=true;assert(send_packet(2,"{}",2,7)==0);check("bw");
    fail_wifi=true;assert(send_packet(2,"{}",2,7)<0);check("bw");
    fail_wifi=fail_ble=false;
    send_json_both("{}",7,false);check("wb");
    voice_streaming=true;send_json_both("{}",7,false);check("wt");
    send_json_both("{}",7,true);check("wb");
    voice_streaming=false;send_json_both("{}",6,false);check("");
    release_after_send=true;send_json_both("{}",7,true);check("");release_after_send=false;
    now=18000;ble_seen=now;send_json_both("{}",7,false);check("b");
    /* A current BLE client cannot keep an old DHCP route authorized. */
    now+=20000;wifi_seen=now;send_json_both("{}",7,false);check("w");
    ble_seen=now;ble_generation++;send_json_both("{}",7,false);check("w");
    assert(send_packet(2,"{}",2,7)==0);check("w");
    ble_peer.sin_addr.s_addr=htonl(ble_generation);send_json_both("{}",7,false);check("wb");
    udp=-1;prefer_ble=false;assert(send_packet(2,"{}",2,7)==0);check("b");
    puts("Production routes: LAN/BLE fallback, mirrored receipts, voice priority, expiry and reused handle PASS");
}
'''
with tempfile.TemporaryDirectory(prefix='vibe-routes-') as directory:
    p=Path(directory)
    (p/'routes.c').write_text(fixture+routes+main)
    subprocess.run([os.getenv('CC','cc'),'-std=c11','-Wall','-Wextra','-Werror','-fsanitize=address,undefined',
                    '-I'+str(ROOT/'main/vibe'),str(p/'routes.c'),'-o',str(p/'test')],check=True)
    subprocess.run([str(p/'test')],check=True)
