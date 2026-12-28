"""Exercise controller actions and BLE admission with the real network poller."""
from pathlib import Path
import os
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / "main/vibe/update_worker.c").read_text()
boot = source[source.index("static atomic_bool network_alive"):source.index("// All scheduler state")]
controller = source[source.index("static vibe_update_session_t session"):source.index("// Relay intake")]
poll = source[source.index("bool vibe_update_poll("):]
stubs = r'''
#include "update.h"
#include "model.h"
#include <assert.h>
#include <setjmp.h>
#include <stdatomic.h>
#include <stdio.h>
#include <time.h>
typedef int esp_err_t;
typedef void *TaskHandle_t;
enum { ESP_OK=0, V_CONNECT_PENDING=1, V_DELIVERY_CRITICAL=2, STACK_BYTES=11264, RELAY_STACK_BYTES=7168, pdPASS=1 };
typedef unsigned esp_ota_img_states_t;
typedef struct { int slot; } esp_partition_t;
typedef struct { void (*callback)(void *); const char *name; } esp_timer_create_args_t;
typedef void (*esp_timer_handle_t)(void *);
enum {ESP_OTA_IMG_PENDING_VERIFY=1, ESP_OTA_IMG_VALID=2, ESP_OTA_IMG_UNDEFINED=3};
static esp_partition_t running={0},failed={1};
static esp_ota_img_states_t image_state;
static bool previous_failed, fail_commit;
static unsigned accepts,rejects,stops,deletes_timer,timeout,now_ms;
static jmp_buf reboot;
static const struct app {const char *version;} app={"1.1.4"};
static const struct app *esp_app_get_description(void){return &app;}
static const esp_partition_t *esp_ota_get_running_partition(void){return &running;}
static const esp_partition_t *esp_ota_get_last_invalid_partition(void){return previous_failed?&failed:NULL;}
static int esp_ota_get_state_partition(const esp_partition_t *p, unsigned *out){
    assert(p==&running);*out=image_state;return ESP_OK;
}
static int esp_ota_mark_app_valid_cancel_rollback(void){accepts++;return fail_commit?-1:ESP_OK;}
static int esp_ota_mark_app_invalid_rollback_and_reboot(void){rejects++;return -1;}
static void esp_restart(void){longjmp(reboot,1);}
static int esp_timer_create(const esp_timer_create_args_t *args,esp_timer_handle_t *timer){
    assert(args->callback && args->name);*timer=args->callback;return ESP_OK;
}
static int esp_timer_start_once(esp_timer_handle_t timer,unsigned us){assert(timer);timeout=us;return ESP_OK;}
static void esp_timer_stop(esp_timer_handle_t timer){assert(timer);stops++;}
static void esp_timer_delete(esp_timer_handle_t timer){assert(timer);deletes_timer++;}
#define ESP_LOGW(...) ((void)0)
#define ESP_ERROR_CHECK(call) assert((call)==ESP_OK)
#define strlcpy(to,from,size) snprintf((to),(size),"%s",(from))
static vibe_model_t v_model;
static struct {
    bool wifi,peer,provisioning,switching,audio_busy;
    struct { int phase; } connection_request;
    int battery;
    vibe_update_view_t update;
} v_status;
static unsigned sends,pauses,starts,deletes,reads;
static int soc=72;
static bool locked;
#define LOCK() do { assert(!locked);locked=true; } while (0)
#define UNLOCK() do { assert(locked);locked=false; } while (0)
static bool vibe_network_voice_active(void) {return false;}
static bool vibe_weather_active_locked(void) {return false;}
static unsigned owner=9;
static unsigned vibe_network_generation(void) {return owner;}
static unsigned esp_random(void) {return 345;}
static unsigned vibe_now(void) {return now_ms;}
static bool vibe_clock_valid(time_t now) {return now>0;}
static void vibe_send_json_owned(const char *line,unsigned generation,int delivery) {
    assert(generation==9 && delivery==V_DELIVERY_CRITICAL && line[0]=='{');++sends;
}
static int bsp_battery_soc(void) { assert(!locked);++reads;return soc; }
static int bsp_battery_mv(void) {return 3870;}
static int pause_ble(void) { assert(!locked);++pauses;return ESP_OK; }
static void run(void *arg) {(void)arg;}
static int xTaskCreate(void (*f)(void*), const char *name,unsigned stack,void *arg,unsigned priority,TaskHandle_t *task) {
    assert(locked && f==run && stack==(v_status.update.relay?RELAY_STACK_BYTES:STACK_BYTES) && !arg && priority==2 && name);
    ++starts;*task=(void*)1;return pdPASS;
}
static void vTaskDelete(TaskHandle_t task) {assert(task && locked);++deletes;}
'''
test = r'''
static void start_boot(unsigned state,bool rolled_back) {
    v_status.update=(vibe_update_view_t){0};
    network_alive=boot_ready=false;boot_timer=NULL;
    image_state=state;previous_failed=rolled_back;fail_commit=false;
    accepts=rejects=stops=deletes_timer=timeout=now_ms=0;
    vibe_update_boot();
}
static void verify_boot(void) {
    start_boot(ESP_OTA_IMG_PENDING_VERIFY,false);
    assert(timeout==45000000 && boot_timer && !boot_ready);
    now_ms=9999;network_alive=true;vibe_update_health(true,true);
    now_ms=10000;network_alive=false;vibe_update_health(true,true);
    network_alive=true;vibe_update_health(true,false);
    assert(!accepts && !rejects && !boot_ready);
    vibe_update_health(true,true);vibe_update_health(false,true);
    assert(boot_ready && accepts==1 && !rejects && stops==1 && deletes_timer==1);
    for(unsigned fault=0;fault<3;fault++){
        start_boot(ESP_OTA_IMG_PENDING_VERIFY,false);
        now_ms=10000;network_alive=true;fail_commit=fault==1;
        if (!setjmp(reboot)) {
            if(fault==2)boot_timer(NULL);
            else vibe_update_health(fault!=0,true);
            assert(0 && "missed reboot");
        }
        assert(!boot_ready && !stops && !deletes_timer);
        assert(accepts==(fault==1) && rejects==(fault!=2));
    }
    start_boot(ESP_OTA_IMG_VALID,true);
    assert(!boot_timer && !timeout && v_status.update.phase==UPDATE_ROLLBACK);
    now_ms=10000;network_alive=true;vibe_update_health(true,true);
    assert(boot_ready && !accepts && !rejects);
    puts("OTA first boot: readiness gates, timer, failed self-check/commit, reboot and rollback notice PASS");
}
int main(void) {
    verify_boot();
    const char sha[]="0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    bool restore=false;
    v_status.update=(vibe_update_view_t){.current="1.2.0"};
    v_model.page=V_HOME;v_status.battery=72;
    assert(vibe_update_receive(0,"1.2.1",sha,V_UPDATE_FULL,false));
    assert(v_model.page==V_HOME && v_status.update.phase==UPDATE_AVAILABLE);
    for (int n=0;n<1000;n++) {
        vibe_update_action(V_INSTALL_UPDATE);
        assert(!vibe_update_poll(pause_ble,&restore));
    }
    v_model.page=V_UPDATE;
    vibe_update_action(V_CHECK_UPDATE);
    assert(sends==1 && v_status.update.phase==UPDATE_CHECKING);
    assert(!vibe_update_poll(pause_ble,&restore));
    assert(vibe_update_receive(345,"1.2.1",sha,V_UPDATE_FULL,false));
    assert(v_status.update.phase==UPDATE_AVAILABLE && !v_status.wifi);
    v_status.wifi=true;
    vibe_update_action(V_INSTALL_UPDATE);
    assert(v_status.update.phase==UPDATE_CONFIRM && !vibe_update_poll(pause_ble,&restore));
    assert(!reads && !starts && !pauses && !restore);
    soc=50; // Cached value was high but actual hardware is at threshold.
    vibe_update_action(V_INSTALL_UPDATE);
    assert(!vibe_update_poll(pause_ble,&restore) && v_status.update.phase==UPDATE_LOW);
    assert(reads==1 && !pauses && !starts && !restore);
    soc=v_status.battery=51;
    vibe_update_action(V_INSTALL_UPDATE);vibe_update_action(V_INSTALL_UPDATE);
    assert(vibe_update_poll(pause_ble,&restore) && allowed());
    assert(starts==1 && pauses==1 && !restore);
    finished=true;v_status.update.phase=UPDATE_FAILED;
    assert(!vibe_update_poll(pause_ble,&restore) && restore && deletes==1);
    restore=false;
    v_status.wifi=false;
    v_status.peer=true;
    vibe_update_action(V_CHECK_UPDATE);
    assert(vibe_update_receive(345,"1.2.1",sha,V_UPDATE_FULL,true));
    assert(v_status.update.relay && !vibe_update_poll(pause_ble,&restore));
    vibe_update_action(V_INSTALL_UPDATE);
    assert(v_status.update.phase==UPDATE_CONFIRM && pauses==1 && starts==1);
    assert(!vibe_update_receive(0,"2.0.0",sha,V_UPDATE_FULL,false));
    assert(v_status.update.relay);
    owner=10;
    vibe_update_action(V_INSTALL_UPDATE);
    assert(v_status.update.error==UPDATE_RELAY_LOST && !vibe_update_poll(pause_ble,&restore));
    owner=9;
    vibe_update_action(V_INSTALL_UPDATE);
    soc=50;
    vibe_update_action(V_INSTALL_UPDATE);
    assert(!vibe_update_poll(pause_ble,&restore) && v_status.update.phase==UPDATE_LOW);
    soc=v_status.battery=90;
    vibe_update_action(V_INSTALL_UPDATE);
    vibe_update_action(V_INSTALL_UPDATE);
    assert(vibe_update_poll(pause_ble,&restore) && starts==2 && pauses==1 && allowed());
    v_status.peer=false;
    assert(allowed()); // tolerate a momentary outage on the same owner
    owner=11;
    assert(!allowed());
    finished=true;v_status.update.phase=UPDATE_FAILED;
    assert(!vibe_update_poll(pause_ble,&restore) && !restore && deletes==2);
    puts("OTA worker: passive hints and manual checks leave BLE and tasks alone, fresh battery and failed-install restoration PASS");
}
'''
with tempfile.TemporaryDirectory() as directory:
    fixture = Path(directory) / "poll.c"
    fixture.write_text(stubs + boot + controller + poll + test)
    binary = fixture.with_suffix("")
    subprocess.run([os.getenv("CC","cc"), "-std=c11", "-Wall", "-Wextra", "-Werror",
                    "-fsanitize=address,undefined", "-Imain/vibe", str(fixture),
                    "main/vibe/update.c", "-o", str(binary)], check=True, cwd=root)
    subprocess.run([str(binary)], check=True)
