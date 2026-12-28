#include "update_worker.h"
#include "update_relay.h"
#include "vibe.h"
#include "clock_sync.h"
#include "esp_random.h"
#include "bsp_battery.h"
#include "esp_app_desc.h"
#include "esp_crt_bundle.h"
#include "esp_flash.h"
#include "esp_http_client.h"
#include "esp_tls.h"
#include "esp_log.h"
#include "esp_ota_ops.h"
#include "esp_system.h"
#include "esp_timer.h"
#include "freertos/task.h"
#include "mbedtls/sha256.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <strings.h>
#include <time.h>

#if !CONFIG_BOOTLOADER_APP_ROLLBACK_ENABLE || !CONFIG_SECURE_SIGNED_ON_UPDATE
#error Vibe OTA requires signed updates and bootloader rollback. Regenerate sdkconfig from tracked defaults.
#endif

#define TAG "vibe_ota"
#define CDN "https://s.folotoy.cn/firmwares/sha256/"
#define STACK_BYTES 11264
#define RELAY_STACK_BYTES 7168
#define LOCK() xSemaphoreTake(v_mutex,portMAX_DELAY)
#define UNLOCK() xSemaphoreGive(v_mutex)

// Controller and network share only atomics during startup. Do not require
// external services (Internet, Mac, paired peripherals) to accept a boot.
static atomic_bool network_alive,boot_ready;
static bool pending;
static esp_timer_handle_t boot_timer;
static void reject_boot(void *arg) {
    (void)arg;
    esp_restart(); // A reset while PENDING_VERIFY triggers bootloader rollback.
}
void vibe_update_boot(void) {
    esp_ota_img_states_t state=ESP_OTA_IMG_UNDEFINED;
    const esp_partition_t *running=esp_ota_get_running_partition();
    if (esp_ota_get_state_partition(running,&state)!=ESP_OK)
        ESP_LOGW(TAG,"Missing OTA state, installation disabled");
    pending=state==ESP_OTA_IMG_PENDING_VERIFY;
    if (pending) {
        const esp_timer_create_args_t args={.callback=reject_boot,.name="ota_boot"};
        ESP_ERROR_CHECK(esp_timer_create(&args,&boot_timer));
        ESP_ERROR_CHECK(esp_timer_start_once(boot_timer,45000000));
    }
    strlcpy(v_status.update.current,esp_app_get_description()->version,sizeof(v_status.update.current));
    if (!pending && esp_ota_get_last_invalid_partition()) v_status.update.phase=UPDATE_ROLLBACK;
}
void vibe_update_health(bool services_ready,bool rendered) {
    if (atomic_load(&boot_ready)) return;
    if (!rendered || !atomic_load(&network_alive) || vibe_now()<10000) return;
    if (pending) {
        if (!services_ready || esp_ota_mark_app_valid_cancel_rollback()!=ESP_OK) {
            esp_ota_mark_app_invalid_rollback_and_reboot();
            esp_restart();
        }
        esp_timer_stop(boot_timer);
        esp_timer_delete(boot_timer);
    }
    atomic_store(&boot_ready,true);
}

// All scheduler state and the published view are protected by v_mutex.
// The active worker gets an immutable copy of the user-confirmed package.
static vibe_update_session_t session;
static atomic_bool install_requested;
static TaskHandle_t worker;
static uint32_t relay_owner;
static bool finished,ble_paused;

static bool source_ready(void) {
    if (!v_status.update.relay) return v_status.wifi;
    return v_status.peer && relay_owner && relay_owner==vibe_network_generation();
}
static vibe_update_error_t unavailable(void) {
    if (source_ready()) return UPDATE_NOT_READY;
    return v_status.update.relay?UPDATE_RELAY_LOST:UPDATE_OFFLINE;
}
static bool idle(void) {
    return !v_status.provisioning && !v_status.switching &&
        !v_status.audio_busy && !v_model.recording && !v_model.radio_requested &&
        !vibe_network_voice_active() && v_model.page!=V_PROVISION;
}
void vibe_update_tick(uint64_t now) {
    update_timeout(&session,&v_status.update,now);
}
bool vibe_update_receive(uint32_t nonce,const char *version,const char *sha,uint32_t size,bool relay) {
    if (!update_result(&session,&v_status.update,nonce,version,sha,size)) return false;
    v_status.update.relay=relay && v_status.update.phase==UPDATE_AVAILABLE;
    relay_owner=v_status.update.relay?vibe_network_generation():0;
    return true;
}
void vibe_update_action(unsigned actions) {
    vibe_update_view_t *u=&v_status.update;
    if (v_model.page!=V_UPDATE || update_busy(u->phase) || u->phase==UPDATE_CHECKING) return;
    if ((actions&V_CHECK_UPDATE) || u->phase==UPDATE_CHECK_FAILED || !u->latest[0]) {
        uint32_t nonce=esp_random();
        if (!nonce) nonce=1;
        update_request(&session,u,nonce,vibe_now());
        char line[80];
        snprintf(line,sizeof(line),"{\"event\":\"firmware.check\",\"nonce\":%lu}",(unsigned long)nonce);
        vibe_send_json_owned(line,vibe_network_generation(),V_DELIVERY_CRITICAL);
    } else if (actions&V_INSTALL_UPDATE) {
        u->phase=update_decide(u,source_ready() && idle() && v_model.timer!=V_TIMER_RUNNING,v_status.battery);
        u->percent=0;u->retries=0;
        u->error=u->phase==UPDATE_FAILED?unavailable():UPDATE_OK;
        if (u->phase==UPDATE_INSTALLING) atomic_store(&install_requested,true);
    }
}
static bool allowed(void) {
    LOCK();
    // An outage may drain one path. A different owner must not take over.
    bool same=v_status.update.relay?relay_owner==vibe_network_generation():v_status.wifi;
    bool ok=same && idle() && v_model.page==V_UPDATE && v_status.update.phase==UPDATE_INSTALLING;
    UNLOCK();
    return ok;
}
static bool power(void) {
    int soc=bsp_battery_soc();
    if (bsp_battery_mv()<2500) soc=-1;
    LOCK();v_status.battery=soc;UNLOCK();
    return update_power_ok(soc);
}

// Relay intake is published only while the worker owns this window. No Flash
// operation or wait for receiver space runs on the network task.
static vibe_relay_t *incoming;
void vibe_update_chunk(const uint8_t *packet,size_t n,uint32_t generation) {
    LOCK();
    if (worker && incoming && update_relay_accept(incoming,packet,n,generation))
        xTaskNotifyGive(worker);
    UNLOCK();
}

static vibe_update_error_t relay_block(vibe_relay_t *r,const vibe_package_t *pkg,
                                       uint32_t pos,uint8_t *data) {
    const uint64_t start=vibe_now(),deadline=start+(pos?20000:90000);
    // The first pull includes all four blocks. Give in-flight fragments
    // time to arrive before requesting a hole in this same window.
    unsigned attempt=pos%V_RELAY_WINDOW?1:0;
    uint64_t ask=start+attempt*V_RELAY_RETRY_MS;
    for (;;) {
        uint64_t now=vibe_now();
        if (now>=deadline) return UPDATE_TIMEOUT;
        if (!allowed()) return UPDATE_RELAY_LOST;
        LOCK();
        vibe_update_error_t error=r->error;
        bool got=update_relay_read(r,pos,data);
        unsigned mask=r->mask;
        UNLOCK();
        if (error!=UPDATE_OK) return error;
        if (got) return UPDATE_OK;
        if (now>=ask) {
            char line[208];
            int len=snprintf(line,sizeof(line),"{\"event\":\"firmware.pull\",\"session\":\"%016llx\","
                "\"sha256\":\"%s\",\"offset\":%u,\"mask\":%u,\"attempt\":%u}",
                (unsigned long long)r->session,pkg->sha,(unsigned)(pos-pos%V_RELAY_WINDOW),mask,attempt);
            if (len<=0 || (size_t)len>=sizeof(line)) return UPDATE_SIZE;
            vibe_send_json_owned(line,r->owner,V_DELIVERY_BOTH);
            ask=now+V_RELAY_RETRY_MS;
            if (++attempt%5==0 && !power()) return UPDATE_BATTERY;
        }
        ulTaskNotifyTake(pdTRUE,pdMS_TO_TICKS(100));
    }
}

// Range metadata lives until the HTTP handle has been cleaned up. An ignored
// Range (200), a shifted suffix or a duplicate header must never reach Flash.
typedef struct {
    uint32_t offset,total;
    bool seen,match;
} response_range_t;

static esp_err_t image_header(esp_http_client_event_t *event) {
    if (event->event_id==HTTP_EVENT_ON_HEADER && event->header_key &&
        !strcasecmp(event->header_key,"Content-Range")) {
        response_range_t *range=event->user_data;
        range->match=!range->seen && update_range_ok(event->header_value,range->offset,range->total);
        range->seen=true;
    }
    return ESP_OK;
}

static esp_http_client_handle_t open_image(const vibe_package_t *pkg,response_range_t *range,
                                           vibe_update_error_t *error) {
    char url[160],request[32];
    snprintf(url,sizeof(url),CDN "%s.bin",pkg->sha);
    esp_http_client_config_t config={.url=url,.crt_bundle_attach=esp_crt_bundle_attach,
        .timeout_ms=5000,.disable_auto_redirect=true,.buffer_size=1024,.buffer_size_tx=512,
        .event_handler=image_header,.user_data=range};
    esp_http_client_handle_t h=esp_http_client_init(&config);
    *error=UPDATE_MEMORY;
    if (!h) return NULL;
    snprintf(request,sizeof(request),"bytes=%lu-",(unsigned long)range->offset);
    if (esp_http_client_set_header(h,"Accept-Encoding","identity")!=ESP_OK ||
        (range->offset && esp_http_client_set_header(h,"Range",request)!=ESP_OK)) goto failed;
    *error=UPDATE_CONNECT;
    if (esp_http_client_open(h,0)!=ESP_OK) {
        int code=0,flags=0;
        if (esp_http_client_get_and_clear_last_tls_error(h,&code,&flags)==ESP_ERR_ESP_TLS_CANNOT_RESOLVE_HOSTNAME)
            *error=UPDATE_DNS;
        goto failed;
    }
    int64_t len=esp_http_client_fetch_headers(h);
    int code=esp_http_client_get_status_code(h);
    if (len<0) *error=len==-ESP_ERR_HTTP_EAGAIN?UPDATE_TIMEOUT:UPDATE_CONNECT;
    else if (code!=200 && code!=206) *error=UPDATE_HTTP;
    else if (range->offset ? (code!=206 || !range->match) : (code!=200 || range->seen))
        *error=UPDATE_RANGE;
    else if (len!=pkg->size-range->offset) *error=UPDATE_SIZE;
    else {
        *error=UPDATE_OK;
        return h;
    }
    ESP_LOGW(TAG,"HTTP status=%d length=%lld offset=%u",code,(long long)len,(unsigned)range->offset);
failed:
    esp_http_client_cleanup(h);
    return NULL;
}

static void retry_status(unsigned count) {
    LOCK();v_status.update.retries=count;UNLOCK();
}

static vibe_update_error_t install(const vibe_package_t *pkg,const char *version,vibe_relay_t *relay) {
    const esp_partition_t *running=esp_ota_get_running_partition();
    const esp_partition_t *target=esp_ota_get_next_update_partition(NULL);
    esp_ota_img_states_t state;
    if (!target || !running || !update_slots(running->address,target->address,target->size,pkg->size) ||
        esp_ota_get_state_partition(running,&state)!=ESP_OK || state!=ESP_OTA_IMG_VALID)
        return UPDATE_LAYOUT;
    uint8_t table[V_UPDATE_TABLE];
    if (esp_flash_read(NULL,table,0x8000,sizeof(table))!=ESP_OK) return UPDATE_LAYOUT;

    esp_ota_handle_t handle=0;
    esp_http_client_handle_t h=NULL;
    mbedtls_sha256_context hash;
    mbedtls_sha256_init(&hash);
    uint8_t buf[V_UPDATE_BLOCK],digest[32];
    response_range_t range={0};
    const uint64_t deadline=vibe_now()+(relay?1800000:300000);
    unsigned pos=0,have=0,reconnects=0,consecutive=0;
    bool waited=false;
    vibe_update_error_t error=UPDATE_HASH;
    if (mbedtls_sha256_starts(&hash,0)) goto done;
    error=UPDATE_OK;
    while (pos<pkg->size) {
        if (vibe_now()>=deadline) {error=UPDATE_TIMEOUT;break;}
        if (!allowed()) {
            LOCK();error=unavailable();UNLOCK();
            break;
        }
        if (relay) {
            error=relay_block(relay,pkg,pos,buf);
            if (error!=UPDATE_OK) break;
        } else {
            if (!h) {
                if (!power()) {error=UPDATE_BATTERY;break;}
                range=(response_range_t){.offset=pos,.total=pkg->size};
                h=open_image(pkg,&range,&error);
                if (!h) {
                    if (error==UPDATE_TIMEOUT || error==UPDATE_CONNECT || error==UPDATE_DNS) goto reconnect;
                    break;
                }
            }
            int got=esp_http_client_read(h,(char *)buf+have,sizeof(buf)-have);
            if (got<=0) {
                bool timeout=got==-ESP_ERR_HTTP_EAGAIN;
                ESP_LOGW(TAG,"Read offset=%u buffered=%u rc=%d heap=%u",pos,have,got,(unsigned)esp_get_free_heap_size());
                if (timeout && !waited) {waited=true;continue;}
                error=timeout?UPDATE_TIMEOUT:UPDATE_SHORT;
                goto reconnect;
            }
            waited=false;
            have+=(unsigned)got;
            if (have<sizeof(buf)) continue;
        }
        // Commit a whole block once. A dropped partial block is fetched again
        // from pos, with the existing SHA state and OTA handle left intact.
        vibe_block_t action=update_block(pos,buf,sizeof(buf),table,version);
        if (action==BLOCK_REJECT) {
            error=pos==V_UPDATE_APP?UPDATE_VERSION_MISMATCH:UPDATE_LAYOUT;
            break;
        }
        if (mbedtls_sha256_update(&hash,buf,sizeof(buf))) {error=UPDATE_HASH;break;}
        if (action==BLOCK_START || action==BLOCK_WRITE) {
            if (pos%65536==0 && !power()) {error=UPDATE_BATTERY;break;}
            if ((action==BLOCK_START && esp_ota_begin(target,OTA_WITH_SEQUENTIAL_WRITES,&handle)!=ESP_OK) ||
                esp_ota_write(handle,buf,sizeof(buf))!=ESP_OK) {error=UPDATE_FLASH;break;}
        }
        pos+=sizeof(buf);have=0;
        if (consecutive) {retry_status(0);consecutive=0;}
        if (pos%16384==0) {
            LOCK();v_status.update.percent=pos*100/pkg->size;UNLOCK();
        }
        continue;
reconnect:
        if (h) {esp_http_client_cleanup(h);h=NULL;}
        if (reconnects>=10 || consecutive>=3) break;
        have=0;waited=false;
        consecutive++;
        retry_status(++reconnects);
        ESP_LOGW(TAG,"Reconnect %u at %u",reconnects,pos);
        vTaskDelay(pdMS_TO_TICKS(500*consecutive));
    }
    if (error==UPDATE_OK) {
        if (!relay && (!h || !esp_http_client_is_complete_data_received(h))) error=UPDATE_SHORT;
        else if (mbedtls_sha256_finish(&hash,digest) || !update_digest(pkg,digest)) error=UPDATE_HASH;
    }
done:
    if (h) esp_http_client_cleanup(h);
    mbedtls_sha256_free(&hash);
    if (error!=UPDATE_OK) {
        ESP_LOGW(TAG,"Stopped at %u, reason=%d",pos,error);
        if (handle) esp_ota_abort(handle);
        return error;
    }
    // esp_ota_end consumes the handle on both success and failure.
    if (esp_ota_end(handle)!=ESP_OK) return UPDATE_SIGNATURE;
    if (!power()) return UPDATE_BATTERY;
    if (relay && !allowed()) return UPDATE_RELAY_LOST;
    return esp_ota_set_boot_partition(target)==ESP_OK?UPDATE_OK:UPDATE_SELECTOR;
}

static void run(void *unused) {
    (void)unused;
    LOCK();
    vibe_update_view_t view=v_status.update;
    vibe_package_t pkg=session.offer;
    uint32_t owner=relay_owner;
    UNLOCK();
    vibe_relay_t *relay=NULL;
    if (view.relay) {
        relay=malloc(sizeof(*relay));
        if (relay) {
            uint64_t id=((uint64_t)esp_random()<<32)|esp_random();
            update_relay_start(relay,id?id:1,owner);
            LOCK();incoming=relay;UNLOCK();
        }
    }
    vibe_update_error_t error=view.relay && !relay?UPDATE_MEMORY:
        allowed()?install(&pkg,view.latest,relay):UPDATE_NOT_READY;
    bool ok=error==UPDATE_OK;
    LOCK();
    incoming=NULL;
    vibe_update_view_t *u=&v_status.update;
    u->phase=ok?UPDATE_REBOOT:error==UPDATE_BATTERY?UPDATE_LOW:UPDATE_FAILED;
    u->error=error;
    u->retries=0;
    if (ok) u->percent=100;
    v_model.last_activity_ms=vibe_now();
    ESP_LOGI(TAG,"Install result %d, stack remaining %u",u->phase,(unsigned)uxTaskGetStackHighWaterMark(NULL));
    unsigned percent=u->percent;
    UNLOCK();
    if (relay) {
        char line[144];
        snprintf(line,sizeof(line),"{\"event\":\"firmware.done\",\"session\":\"%016llx\","
            "\"ok\":%s,\"error\":%d,\"percent\":%u}",(unsigned long long)relay->session,
            ok?"true":"false",error,percent);
        free(relay);
        vibe_send_json_owned(line,owner,V_DELIVERY_BOTH);
    }
    LOCK();finished=!ok;UNLOCK();
    if (ok) { vTaskDelay(pdMS_TO_TICKS(900));esp_restart(); }
    for (;;) vTaskSuspend(NULL);
}

bool vibe_update_poll(esp_err_t (*pause_ble)(void),bool *restore_ble) {
    if (!atomic_load(&network_alive)) atomic_store(&network_alive,true);
    // No worker, TLS, power change or BLE teardown on a check or offer.
    if (!worker && !atomic_load(&install_requested)) return false;
    LOCK();
    if (worker && finished) {
        vTaskDelete(worker);worker=NULL;finished=false;
        *restore_ble=ble_paused;ble_paused=false;
        UNLOCK();return false;
    }
    if (worker) { UNLOCK();return true; }
    atomic_store(&install_requested,false);
    vibe_update_view_t *u=&v_status.update;
    bool relay=u->relay;
    if (u->phase!=UPDATE_INSTALLING || v_model.page!=V_UPDATE || !source_ready() || !idle() ||
        !atomic_load(&boot_ready) || (!relay && !vibe_clock_valid(time(NULL))) || vibe_weather_active_locked() ||
        v_status.connection_request.phase==V_CONNECT_PENDING) {
        u->phase=UPDATE_FAILED;
        u->error=!relay && !vibe_clock_valid(time(NULL))?UPDATE_CLOCK:unavailable();
        UNLOCK();return false;
    }
    UNLOCK();
    // Re-read hardware before disrupting any live transport.
    if (!power()) {
        LOCK();u->phase=UPDATE_LOW;UNLOCK();return false;
    }
    bool ready=relay || pause_ble()==ESP_OK;
    LOCK();
    ble_paused=!relay;
    if (!ready || !source_ready() || !idle() ||
        xTaskCreate(run,"vibe_update",relay?RELAY_STACK_BYTES:STACK_BYTES,NULL,2,&worker)!=pdPASS) {
        worker=NULL;
        *restore_ble=ble_paused;ble_paused=false;
        u->phase=UPDATE_FAILED;
        u->error=!ready?UPDATE_BLE:(!source_ready() || !idle())?unavailable():UPDATE_MEMORY;
    }
    UNLOCK();
    return worker!=NULL;
}
