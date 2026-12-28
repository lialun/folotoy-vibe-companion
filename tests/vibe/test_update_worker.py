"""Exercise controller actions and BLE admission with the real network poller."""
from pathlib import Path
import os
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / "main/vibe/update_worker.c").read_text()
controller = source[source.index("static vibe_update_session_t session"):source.index("// Range metadata")]
poll = source[source.index("bool vibe_update_poll("):]
stubs = r'''
#include "update.h"
#include "model.h"
#include <assert.h>
#include <stdatomic.h>
#include <stdio.h>
#include <time.h>
typedef int esp_err_t;
typedef void *TaskHandle_t;
enum { ESP_OK=0, V_CONNECT_PENDING=1, V_DELIVERY_CRITICAL=2, STACK_BYTES=11264, pdPASS=1 };
static atomic_bool boot_ready=true,network_alive;
static vibe_model_t v_model;
static struct {
    bool wifi,provisioning,switching,audio_busy;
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
static unsigned vibe_network_generation(void) {return 9;}
static unsigned esp_random(void) {return 345;}
static unsigned vibe_now(void) {return 10;}
static bool vibe_clock_valid(time_t now) {return now>0;}
static void vibe_send_json_owned(const char *line,unsigned generation,int delivery) {
    assert(generation==9 && delivery==V_DELIVERY_CRITICAL && line[0]=='{');++sends;
}
static int bsp_battery_soc(void) { assert(!locked);++reads;return soc; }
static int bsp_battery_mv(void) {return 3870;}
static int pause_ble(void) { assert(!locked);++pauses;return ESP_OK; }
static void run(void *arg) {(void)arg;}
static int xTaskCreate(void (*f)(void*), const char *name,unsigned stack,void *arg,unsigned priority,TaskHandle_t *task) {
    assert(locked && f==run && stack==STACK_BYTES && !arg && priority==2 && name);
    ++starts;*task=(void*)1;return pdPASS;
}
static void vTaskDelete(TaskHandle_t task) {assert(task && locked);++deletes;}
'''
test = r'''
int main(void) {
    const char sha[]="0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    bool restore=false;
    v_status.update=(vibe_update_view_t){.current="1.2.0"};
    v_model.page=V_HOME;v_status.battery=72;
    vibe_update_receive(0,"1.2.1",sha,V_UPDATE_FULL);
    assert(v_model.page==V_HOME && v_status.update.phase==UPDATE_AVAILABLE);
    for (int n=0;n<1000;n++) {
        vibe_update_action(V_INSTALL_UPDATE);
        assert(!vibe_update_poll(pause_ble,&restore));
    }
    v_model.page=V_UPDATE;
    vibe_update_action(V_CHECK_UPDATE);
    assert(sends==1 && v_status.update.phase==UPDATE_CHECKING);
    assert(!vibe_update_poll(pause_ble,&restore));
    vibe_update_receive(345,"1.2.1",sha,V_UPDATE_FULL);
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
    puts("OTA worker: passive hints and manual checks leave BLE and tasks alone, fresh battery and failed-install restoration PASS");
}
'''
with tempfile.TemporaryDirectory() as directory:
    fixture = Path(directory) / "poll.c"
    fixture.write_text(stubs + controller + poll + test)
    binary = fixture.with_suffix("")
    subprocess.run([os.getenv("CC","cc"), "-std=c11", "-Wall", "-Wextra", "-Werror",
                    "-fsanitize=address,undefined", "-Imain/vibe", str(fixture),
                    "main/vibe/update.c", "-o", str(binary)], check=True, cwd=root)
    subprocess.run([str(binary)], check=True)
