"""Drive the production HTTP Range reader and OTA commit path with fault injection."""
from pathlib import Path
import os
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / "main/vibe/update_worker.c").read_text()
stream = source[source.index("// Relay intake"):source.index("static void run(")]
ports = r'''
#include "update.h"
#include "update_relay.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <strings.h>
#include <stdlib.h>
#define LOCK() ((void)0)
#define UNLOCK() ((void)0)
#define ESP_LOGW(...) ((void)0)
#define esp_crt_bundle_attach 1
#define CDN "https://s.folotoy.cn/firmwares/sha256/"
#define pdMS_TO_TICKS(ms) (ms)
#define vTaskDelay(ms) ((void)(ms))
enum { ESP_OK=0, ESP_ERR_HTTP_EAGAIN=0x7007, HTTP_EVENT_ON_HEADER=1,
       ESP_OTA_IMG_VALID=2, OTA_WITH_SEQUENTIAL_WRITES=3 };
typedef int esp_err_t,esp_ota_handle_t,esp_ota_img_states_t;
typedef struct {unsigned address,size;} esp_partition_t;
typedef struct {int event_id; void *user_data; const char *header_key,*header_value;} esp_http_client_event_t;
typedef struct {
    char *url; int crt_bundle_attach,timeout_ms,disable_auto_redirect,buffer_size,buffer_size_tx;
    esp_err_t (*event_handler)(esp_http_client_event_t*);void *user_data;
} esp_http_client_config_t;
typedef esp_http_client_config_t *esp_http_client_handle_t;
typedef struct {unsigned bytes;} mbedtls_sha256_context;
static struct {bool wifi;vibe_update_view_t update;} v_status;
static vibe_update_error_t unavailable(void){return v_status.wifi?UPDATE_NOT_READY:UPDATE_OFFLINE;}
static esp_partition_t current={V_UPDATE_APP,V_UPDATE_SLOT},dest={0x360000,V_UPDATE_SLOT};
static esp_http_client_config_t client;
static unsigned connections,closes,begin,written,aborts,commits,pos,waits,ends;
static uint8_t image[V_UPDATE_FULL];
enum scenario { NORMAL, SLOW, CUT, WRONG_RANGE, DUPLICATE, IGNORE_RANGE, STALL, SHORT, WRONG_HASH, BAD_SIGNER, FAILED_WRITE, LOW, WRONG_LENGTH };
static enum scenario mode;
static uint64_t clock_ms;
static bool owner_lost;
static uint64_t vibe_now(void){return clock_ms;}
static bool allowed(void){return !owner_lost;}
enum {ESP_ERR_ESP_TLS_CANNOT_RESOLVE_HOSTNAME=0x8001,V_DELIVERY_BOTH=1,pdTRUE=1};
static int worker=1;
static unsigned wakes;
static void xTaskNotifyGive(int task){assert(task==worker);wakes++;}
static void ulTaskNotifyTake(int clear,unsigned ms){assert(clear);if(!wakes)clock_ms+=ms;wakes=0;}
static void vibe_send_json_owned(const char *msg,unsigned owner,int delivery);
static int esp_http_client_get_and_clear_last_tls_error(esp_http_client_handle_t h,int *code,int *flags) {
    (void)h;(void)code;(void)flags;return 0;
}
static bool power(void){return mode!=LOW || !written;}
static const esp_partition_t *esp_ota_get_running_partition(void){return &current;}
static const esp_partition_t *esp_ota_get_next_update_partition(void *p){(void)p;return &dest;}
static int esp_ota_get_state_partition(const esp_partition_t *p,int *state){assert(p==&current);*state=ESP_OTA_IMG_VALID;return 0;}
static int esp_flash_read(void *p,uint8_t *table,unsigned off,size_t n){assert(!p && off==0x8000);memcpy(table,image+off,n);return 0;}
static int esp_ota_begin(const esp_partition_t *p,int kind,int *handle){
    assert(p==&dest && kind==OTA_WITH_SEQUENTIAL_WRITES && !begin++);*handle=10;return 0;
}
static int esp_ota_write(int h,const void *b,unsigned n){
    assert(h==10 && n==1024 && written+n<=V_UPDATE_SLOT && !memcmp(b,image+V_UPDATE_APP+written,n));
    if(mode==FAILED_WRITE)return -1;
    written+=n;return 0;
}
static int esp_ota_end(int h){assert(h==10 && written==V_UPDATE_SLOT);ends++;return mode==BAD_SIGNER?-1:0;}
static void esp_ota_abort(int h){assert(h==10 && !ends);aborts++;}
static int esp_ota_set_boot_partition(const esp_partition_t *p){assert(p==&dest && ends==1);commits++;return 0;}
static void mbedtls_sha256_init(mbedtls_sha256_context *h){h->bytes=0;}
static void mbedtls_sha256_free(mbedtls_sha256_context *h){(void)h;}
static int mbedtls_sha256_starts(mbedtls_sha256_context *h,int unused){(void)h;(void)unused;return 0;}
static int mbedtls_sha256_update(mbedtls_sha256_context *h,const void *data,unsigned n){
    assert(!memcmp(image+h->bytes,data,n));h->bytes+=n;return 0;
}
static int mbedtls_sha256_finish(mbedtls_sha256_context *h,uint8_t *out){
    assert(h->bytes==V_UPDATE_FULL); memset(out,mode==WRONG_HASH?1:0,32);return 0;
}
static esp_http_client_handle_t esp_http_client_init(esp_http_client_config_t *c) {
    assert(connections==closes && c->disable_auto_redirect && c->crt_bundle_attach);
    connections++;pos=0;client=*c;return &client;
}
static int esp_http_client_set_header(esp_http_client_handle_t h,const char *k,const char *v){
    assert(h==&client);
    if(!strcmp(k,"Range")){assert(sscanf(v,"bytes=%u-",&pos)==1 && pos==131072);}
    return 0;
}
static int esp_http_client_open(esp_http_client_handle_t h,int n){assert(h==&client && !n);return 0;}
static int64_t esp_http_client_fetch_headers(esp_http_client_handle_t h){
    if(pos && mode!=IGNORE_RANGE){
        esp_http_client_event_t event={HTTP_EVENT_ON_HEADER,h->user_data,"Content-Range",
            mode==WRONG_RANGE?"bytes 131071-3481599/3481600":"bytes 131072-3481599/3481600"};
        h->event_handler(&event);
        if(mode==DUPLICATE)h->event_handler(&event);
    }
    return V_UPDATE_FULL-pos-(mode==WRONG_LENGTH);
}
static int esp_http_client_get_status_code(esp_http_client_handle_t h){(void)h;return pos && mode!=IGNORE_RANGE?206:200;}
static bool esp_http_client_is_complete_data_received(esp_http_client_handle_t h){(void)h;return pos==V_UPDATE_FULL;}
static void esp_http_client_cleanup(esp_http_client_handle_t h){assert(h==&client);closes++;}
static int esp_http_client_read(esp_http_client_handle_t h,char *buf,unsigned n) {
    assert(h==&client && pos+n<=V_UPDATE_FULL);
    if(pos==131072+233) {
        if(mode==STALL || (mode==SLOW && !waits++))return -ESP_ERR_HTTP_EAGAIN;
        if(mode==SHORT || (connections==1 && mode>=CUT && mode<=IGNORE_RANGE))return 0;
    }
    if(pos==131072)n=233;
    memcpy(buf,image+pos,n);pos+=n;return (int)n;
}
'''
cases = r'''
enum fault { MIRROR, REPAIR, NO_REPLY, LOSS, FETCH, CORRUPT, STALE };
static enum fault fault;
static unsigned pulls;
static void vibe_send_json_owned(const char *msg,unsigned owner,int delivery) {
    assert(owner==33 && delivery==V_DELIVERY_BOTH);
    unsigned offset=0,mask=0,attempt=0;
    const char *at=strstr(msg,"\"offset\":");
    assert(at && sscanf(at,"\"offset\":%u,\"mask\":%u,\"attempt\":%u",&offset,&mask,&attempt)==3);
    assert(strstr(msg,"\"session\":\"123456789abcdef0\"") && offset==incoming->base && mask==incoming->mask);
    pulls++;
    uint8_t wire[13+1024]={8,0xf0,0xde,0xbc,0x9a,0x78,0x56,0x34,0x12};
    if(fault==NO_REPLY)return;
    if(fault==LOSS && offset>=131072) {owner_lost=true;return;}
    if(fault>=FETCH) {
        wire[13]=(uint8_t)(1+fault-FETCH);
        vibe_update_chunk(wire,14,owner);return;
    }
    for(int k=3;k>=0;k--) {
        if(!(mask&(1u<<k)))continue;
        if(fault==REPAIR && k==1 && attempt==0 && offset%16384==0)continue;
        unsigned start=offset+1024*k;
        for(unsigned i=0;i<4;i++)wire[9+i]=(uint8_t)(start>>(8*i));
        memcpy(wire+13,image+start,1024);
        unsigned baseline=wakes;
        vibe_update_chunk(wire,sizeof(wire),owner+1);
        wire[1]^=2;
        vibe_update_chunk(wire,sizeof(wire),owner);
        wire[1]^=2;
        vibe_update_chunk(wire,sizeof(wire)-1,owner);
        assert(wakes==baseline);
        vibe_update_chunk(wire,sizeof(wire),owner);
        wire[13]^=1;
        vibe_update_chunk(wire,sizeof(wire),owner);
        assert(wakes==baseline+1);
    }
}
static void relay_check(enum fault f,enum scenario scenario,vibe_update_error_t expected) {
    vibe_package_t pkg={.size=V_UPDATE_FULL};
    memset(pkg.sha,'0',64);
    vibe_relay_t win;
    update_relay_start(&win,0x123456789abcdef0ULL,33);
    incoming=&win;fault=f;mode=scenario;owner_lost=false;clock_ms=0;
    pulls=wakes=connections=closes=begin=written=aborts=commits=waits=ends=0;
    vibe_update_error_t result=install(&pkg,"1.2.0",&win);
    if(result!=expected)fprintf(stderr,"Fault %d, case %d at %u: got %d expected %d\n",f,scenario,written,result,expected);
    assert(result==expected);
    assert(!connections && !closes && commits==(expected==UPDATE_OK) && begin==ends+aborts);
    if(expected==UPDATE_OK) {
        assert(written==V_UPDATE_SLOT && win.next==V_UPDATE_FULL);
        assert(f==REPAIR ? pulls>V_UPDATE_FULL/V_RELAY_WINDOW : pulls==V_UPDATE_FULL/V_RELAY_WINDOW);
    }
    if(f==NO_REPLY)assert(clock_ms>=90000 && clock_ms<91000);
    incoming=NULL;
}
static void check(enum scenario which,vibe_update_error_t expected) {
    mode=which;connections=closes=begin=written=aborts=commits=waits=ends=0;
    vibe_package_t pkg={.size=V_UPDATE_FULL};
    memset(pkg.sha,'0',64);
    assert(install(&pkg,"1.2.0",NULL)==expected);
    assert(connections==closes && commits==(expected==UPDATE_OK) && begin==ends+aborts);
    if(which==STALL || which==SHORT)assert(connections==4 && aborts==1);
    if(which==CUT)assert(connections==2 && written==V_UPDATE_SLOT);
    if(which==SLOW)assert(connections==1);
}
int main(void) {
    for(unsigned i=0;i<V_UPDATE_FULL;i++)image[i]=(unsigned char)(i*13+i/711);
    const uint8_t header[256]={0xe9,6,[12]=5,[32]=0x32,0x54,0xcd,0xab};
    memcpy(image+V_UPDATE_APP,header,256);
    strcpy((char*)image+V_UPDATE_APP+48,"1.2.0");
    strcpy((char*)image+V_UPDATE_APP+80,"FoloToy-AI-Passport");
    check(NORMAL,UPDATE_OK);check(SLOW,UPDATE_OK);check(CUT,UPDATE_OK);
    check(WRONG_RANGE,UPDATE_RANGE);check(DUPLICATE,UPDATE_RANGE);check(IGNORE_RANGE,UPDATE_RANGE);
    check(STALL,UPDATE_TIMEOUT);check(SHORT,UPDATE_SHORT);check(WRONG_HASH,UPDATE_HASH);
    check(BAD_SIGNER,UPDATE_SIGNATURE);check(FAILED_WRITE,UPDATE_FLASH);
    check(LOW,UPDATE_BATTERY);check(WRONG_LENGTH,UPDATE_SIZE);
    relay_check(MIRROR,NORMAL,UPDATE_OK);relay_check(REPAIR,NORMAL,UPDATE_OK);
    relay_check(NO_REPLY,NORMAL,UPDATE_TIMEOUT);relay_check(LOSS,NORMAL,UPDATE_RELAY_LOST);
    relay_check(FETCH,NORMAL,UPDATE_RELAY_FETCH);relay_check(CORRUPT,NORMAL,UPDATE_HASH);
    relay_check(STALE,NORMAL,UPDATE_RELAY_STALE);relay_check(MIRROR,LOW,UPDATE_BATTERY);
    relay_check(MIRROR,BAD_SIGNER,UPDATE_SIGNATURE);relay_check(MIRROR,WRONG_HASH,UPDATE_HASH);
    relay_check(MIRROR,FAILED_WRITE,UPDATE_FLASH);
    puts("OTA relay: full image, reordering, loss, mirrored duplicates, ownership, timeout and safety gates PASS");
    puts("OTA stream: partial TLS read, timeout, resume, wrong ranges, abort, verification and boot selection PASS");
}
'''
with tempfile.TemporaryDirectory() as directory:
    fixture = Path(directory) / "stream.c"
    fixture.write_text(ports + stream + cases)
    binary = fixture.with_suffix("")
    subprocess.run([os.getenv("CC","cc"), "-std=c11", "-Wall", "-Wextra", "-Werror",
                    "-fsanitize=address,undefined", "-Imain/vibe", str(fixture),
                    "main/vibe/update.c", "-o", str(binary)], check=True, cwd=root)
    subprocess.run([str(binary)], check=True, timeout=15)
