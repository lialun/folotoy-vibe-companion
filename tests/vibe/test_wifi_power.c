#include "wifi_power.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    vibe_wifi_power_t state={0};
    assert(vibe_wifi_power_next(&state,false,false,false,false,false)==V_WIFI_POWER_UNCHANGED);
    assert(vibe_wifi_power_next(&state,true,false,false,false,false)==V_WIFI_POWER_MODEM);
    for(unsigned i=0;i<100;i++)
        assert(vibe_wifi_power_next(&state,true,false,false,false,false)==V_WIFI_POWER_UNCHANGED);
    assert(vibe_wifi_power_next(&state,true,false,true,false,false)==V_WIFI_POWER_AWAKE);
    assert(vibe_wifi_power_next(&state,true,false,true,true,false)==V_WIFI_POWER_UNCHANGED);
    assert(vibe_wifi_power_next(&state,true,false,false,true,false)==V_WIFI_POWER_UNCHANGED);
    assert(vibe_wifi_power_next(&state,true,false,false,false,false)==V_WIFI_POWER_MODEM);
    assert(vibe_wifi_power_next(&state,true,false,false,true,false)==V_WIFI_POWER_AWAKE);
    assert(vibe_wifi_power_next(&state,true,false,true,true,false)==V_WIFI_POWER_UNCHANGED);
    assert(vibe_wifi_power_next(&state,true,false,true,false,false)==V_WIFI_POWER_UNCHANGED);
    assert(vibe_wifi_power_next(&state,true,false,false,false,false)==V_WIFI_POWER_MODEM);
    /* Mode changes and driver restarts reapply the same requested policy. */
    assert(vibe_wifi_power_next(&state,true,true,false,false,false)==V_WIFI_POWER_MODEM);
    assert(vibe_wifi_power_next(&state,true,false,false,false,false)==V_WIFI_POWER_MODEM);
    assert(vibe_wifi_power_next(&state,false,false,true,false,false)==V_WIFI_POWER_UNCHANGED);
    assert(vibe_wifi_power_next(&state,true,false,true,false,false)==V_WIFI_POWER_AWAKE);
    for(unsigned cycle=0;cycle<100;cycle++) {
        assert(vibe_wifi_power_next(&state,true,false,true,false,false)==V_WIFI_POWER_UNCHANGED);
        assert(vibe_wifi_power_next(&state,true,false,false,false,false)==V_WIFI_POWER_MODEM);
        assert(vibe_wifi_power_next(&state,true,false,true,false,false)==V_WIFI_POWER_AWAKE);
    }
    assert(vibe_wifi_idle_wait(2000,1000,1000)==2000);
    assert(vibe_wifi_idle_wait(2000,5000,1000)==500);
    assert(vibe_wifi_idle_wait(2000,5499,1000)==1);
    assert(vibe_wifi_idle_wait(2000,5500,1000)==2000);
    assert(!vibe_wifi_standby(false,true,5000,4500));
    assert(!vibe_wifi_standby(true,false,5000,4500));
    assert(!vibe_wifi_standby(true,true,5000,0));
    assert(!vibe_wifi_standby(true,true,5000,5001));
    assert(vibe_wifi_standby(true,true,5000,501));
    assert(!vibe_wifi_standby(true,true,5000,500));
    assert(vibe_wifi_power_next(&state,true,false,false,false,true)==V_WIFI_POWER_STANDBY);
    assert(vibe_wifi_power_next(&state,true,false,false,false,true)==V_WIFI_POWER_UNCHANGED);
    assert(vibe_wifi_power_next(&state,true,false,true,false,true)==V_WIFI_POWER_AWAKE);
    assert(vibe_wifi_power_next(&state,true,false,false,true,true)==V_WIFI_POWER_UNCHANGED);
    assert(vibe_wifi_power_next(&state,true,false,false,false,true)==V_WIFI_POWER_STANDBY);
    assert(vibe_wifi_power_next(&state,true,true,false,false,true)==V_WIFI_POWER_MODEM);
    vibe_dual_idle_t dual={0};
    assert(!vibe_dual_idle_ready(&dual,true,1000,1,3));
    assert(!vibe_dual_idle_ready(&dual,true,30999,1,3));
    assert(vibe_dual_idle_ready(&dual,true,31000,1,3));
    assert(!vibe_dual_idle_ready(&dual,true,31001,2,3));
    assert(!vibe_dual_idle_ready(&dual,true,61001,2,4));
    assert(!vibe_dual_idle_ready(&dual,false,91001,2,4));
    assert(!vibe_dual_idle_ready(&dual,true,91002,2,4));
    assert(!vibe_dual_idle_ready(&dual,true,200000,2,UINT16_MAX));
    assert(!vibe_dual_idle_ready(&dual,true,200001,0,4));
    vibe_coex_power_t coex={0};
    assert(vibe_coex_due(&coex,0,false));
    vibe_coex_result(&coex,0,false,true);
    assert(!vibe_coex_target(&coex,100,true,false)); /* Wi-Fi only */
    assert(!vibe_coex_target(&coex,100,false,true)); /* foreground */
    assert(vibe_coex_target(&coex,200,true,true));
    vibe_coex_result(&coex,200,true,true);
    assert(!vibe_coex_due(&coex,300,true));
    assert(!vibe_coex_target(&coex,500,true,false));
    assert(vibe_coex_due(&coex,500,false));
    vibe_coex_result(&coex,500,false,true);
    assert(!vibe_coex_target(&coex,60499,true,true));
    assert(vibe_coex_target(&coex,60500,true,true));
    vibe_coex_result(&coex,60500,true,false);
    assert(!vibe_coex_target(&coex,60501,true,true));
    assert(vibe_coex_due(&coex,60501,false));
    vibe_coex_result(&coex,60501,false,true);
    assert(!vibe_coex_target(&coex,90499,true,true));
    assert(vibe_coex_target(&coex,90500,true,true));
    vibe_coex_result(&coex,90500,true,true);
    vibe_coex_result(&coex,90600,false,false);
    assert(!vibe_coex_due(&coex,92599,false));
    assert(vibe_coex_due(&coex,92600,false));
    puts("Wi-Fi power: overlapping voice/radio lifetime, idle coalescing, AP mode and driver restart PASS");
}
