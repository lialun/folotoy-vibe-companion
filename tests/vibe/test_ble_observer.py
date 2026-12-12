"""Run the production host callback: a standby link must not inherit audio mode."""
from pathlib import Path
import os, subprocess, tempfile
root=Path(__file__).resolve().parents[2]
source=(root/'main/vibe/ble.c').read_text()
a=source.index('static void streaming_update_event(');b=source.index('\nstatic void radio_clear(',a)
callback=source[a:b]
fixture=r'''
#include "ble_parameters.h"
#include <assert.h>
#include <stdatomic.h>
#include <stdio.h>
#define LINK_SLOTS 2
#define BLE_HS_CONN_HANDLE_NONE UINT16_MAX
struct ble_npl_event {int unused;};
static bool ready=true;
static atomic_uint link_intent=UINT16_MAX;
static struct {uint16_t handle;vibe_ble_parameters_t parameters;} links[2];
static uint64_t now=1000;
static unsigned schedules;
static uint64_t vibe_now(void){return now;}
static void parameter_schedule(void){++schedules;}
'''
main=r'''
int main(void) {
 links[0].handle=1;links[1].handle=2;
 vibe_ble_parameters_start(&links[0].parameters,0);vibe_ble_parameters_start(&links[1].parameters,0);
 atomic_store(&link_intent,vibe_ble_intent(true,1,false,false));streaming_update_event(NULL);
 assert(links[0].parameters.streaming && !links[1].parameters.streaming);
 assert(vibe_ble_parameters_due(&links[0].parameters,1001,24,0,600));
 assert(!vibe_ble_parameters_due(&links[1].parameters,1001,24,0,600));
 vibe_ble_parameters_observe(&links[0].parameters,1002,0,600);
 /* A handover moves streaming intent, not both links into audio mode. */
 now=2000;atomic_store(&link_intent,vibe_ble_intent(true,2,false,false));streaming_update_event(NULL);
 assert(!links[0].parameters.streaming && links[1].parameters.streaming);
 /* Retiring the final audio tail leaves both notification links idle. */
 now=4000;atomic_store(&link_intent,UINT16_MAX);streaming_update_event(NULL);
 assert(!links[0].parameters.streaming && !links[1].parameters.streaming && schedules==3);
 atomic_store(&link_intent,vibe_ble_intent(false,1,true,false));streaming_update_event(NULL);
 assert(links[0].parameters.standby && links[1].parameters.standby);
 atomic_store(&link_intent,vibe_ble_intent(true,1,false,false));streaming_update_event(NULL);
 assert(links[0].parameters.streaming && !links[0].parameters.standby && !links[1].parameters.streaming);
 atomic_store(&link_intent,vibe_ble_intent(false,2,true,true));streaming_update_event(NULL);
 assert(links[0].parameters.standby==V_BLE_BLANK && links[1].parameters.standby==V_BLE_QUIET_DUAL);
 assert(vibe_ble_interval_min(&links[1].parameters)==36 && vibe_ble_interval_max(&links[1].parameters)==48);
 assert(vibe_ble_interval_max(&links[0].parameters)==36);
 puts("BLE observer: production callback scopes audio mode to the current peer across handover and tail completion PASS");
}
'''
with tempfile.TemporaryDirectory(prefix='vibe-observer-') as directory:
 p=Path(directory);(p/'main.c').write_text(fixture+callback+main)
 subprocess.run([os.getenv('CC','cc'),'-std=c11','-Wall','-Wextra','-Werror','-fsanitize=address,undefined','-I'+str(root/'main/vibe'),str(p/'main.c'),'-o',str(p/'test')],check=True)
 subprocess.run([str(p/'test')],check=True)
