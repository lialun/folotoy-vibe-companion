#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include "power.h"
#include "power_stats.h"
#include "cJSON.h"
#include "messages.h"
#include "bsp_battery.h"
#include "bsp_button.h"
#include "esp_pm.h"
#include "esp_timer.h"
#include "esp_attr.h"
#include "esp_heap_caps.h"
#include "esp_private/esp_sleep_internal.h"
#include "driver/usb_serial_jtag.h"
#include "freertos/FreeRTOS.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static esp_sleep_context_t sleep_context;
static vibe_power_stats_t stats;
static uint32_t last_attempt;
static portMUX_TYPE stats_mux = portMUX_INITIALIZER_UNLOCKED;

static esp_err_t IRAM_ATTR sleep_exit(int64_t elapsed, void *arg) {
    (void)arg;
    /* The exit callback also runs when PM skipped a short request. The SDK
     * context distinguishes those from real successful/rejected attempts. */
    if (sleep_context.lightsleep_cnt != last_attempt) {
        last_attempt = sleep_context.lightsleep_cnt;
        portENTER_CRITICAL(&stats_mux);
        vibe_power_stats_sleep(&stats, sleep_context.sleep_request_result == ESP_OK,
                               elapsed > 0 ? (uint64_t)elapsed : 0);
        portEXIT_CRITICAL(&stats_mux);
    }
    return ESP_OK;
}

esp_err_t vibe_power_init(void) {
    stats.started_us = esp_timer_get_time();
    esp_sleep_set_sleep_context(&sleep_context);
    esp_pm_sleep_cbs_register_config_t callbacks = {.exit_cb = sleep_exit};
    return esp_pm_light_sleep_register_cbs(&callbacks);
}
void vibe_power_screen(bool awake) {
    portENTER_CRITICAL(&stats_mux);
    vibe_power_stats_screen(&stats, awake, esp_timer_get_time());
    portEXIT_CRITICAL(&stats_mux);
}
void vibe_power_voice(uint64_t began_ms, uint64_t captured_ms) {
    portENTER_CRITICAL(&stats_mux);
    vibe_power_stats_voice(&stats,began_ms*1000,captured_ms*1000,esp_timer_get_time());
    portEXIT_CRITICAL(&stats_mux);
}
void vibe_power_radio(bool active) {
    portENTER_CRITICAL(&stats_mux);
    vibe_power_stats_radio(&stats,active,esp_timer_get_time());
    portEXIT_CRITICAL(&stats_mux);
}

/* Compress the SDK's lock dump on demand. Keep lock acquisition history, but
 * omit headings/mode tables. No private lock layout or persistent log buffer. */
typedef struct { char line[160], text[640]; unsigned used, written; bool truncated; } lock_text_t;
static int lock_write(void *cookie, const char *bytes, int length) {
    lock_text_t *s = cookie;
    for (int i=0; i<length; ++i) {
        if (bytes[i] != '\n') {
            if (s->used+1 < sizeof(s->line)) s->line[s->used++] = bytes[i];
            continue;
        }
        s->line[s->used] = 0;
        char name[32], type[32]; int argument; unsigned active, taken; unsigned long long held;
        if (sscanf(s->line, "%31s %31s %d %u %u %llu", name, type, &argument, &active, &taken, &held)==6 &&
            (!strcmp(type,"NO_LIGHT_SLEEP") || !strcmp(type,"APB_FREQ_MAX") || !strcmp(type,"CPU_FREQ_MAX"))) {
            int n=snprintf(s->text+s->written,sizeof(s->text)-s->written,
                           "%s %s active=%u held_ms=%llu\n",name,type,active,held/1000);
            if (n>=0 && (unsigned)n<sizeof(s->text)-s->written) s->written+=(unsigned)n;
            else s->truncated=true;
        }
        s->used=0;
    }
    return length;
}
#ifdef __GLIBC__
static ssize_t lock_cookie_write(void *cookie,const char *bytes,size_t length) {
    return lock_write(cookie,bytes,(int)length);
}
#endif
char *vibe_power_reply(const char *id,bool reset,uint32_t boot,uint32_t owner) {
    /* Reuse allocator counters, before allocating the diagnostic response.
     * Match the 8-bit heap used for audio/decoder/cache allocations. */
    multi_heap_info_t heap;
    heap_caps_get_info(&heap,MALLOC_CAP_8BIT);
    unsigned control_caps=MALLOC_CAP_INTERNAL|MALLOC_CAP_DMA|MALLOC_CAP_8BIT;
    size_t dma_free=heap_caps_get_free_size(control_caps);
    size_t dma_largest=heap_caps_get_largest_free_block(control_caps);
    uint64_t now=esp_timer_get_time();
    portENTER_CRITICAL(&stats_mux);
    if (reset) {
        bool blank=stats.blank,radio=stats.radio;
        stats=(vibe_power_stats_t){.started_us=now,.blank=blank,.blank_since_us=now,
                                 .radio=radio,.radio_since_us=now};
    }
    vibe_power_stats_t s=stats;
    portEXIT_CRITICAL(&stats_mux);
    if (s.blank && now>=s.blank_since_us) s.blank_us+=now-s.blank_since_us;
    if (s.radio && now>=s.radio_since_us) s.radio_us+=now-s.radio_since_us;
    lock_text_t locks={0};
#ifdef __GLIBC__
    FILE *stream=fopencookie(&locks,"w",(cookie_io_functions_t){.write=lock_cookie_write});
#else
    FILE *stream=funopen(&locks,NULL,lock_write,NULL,NULL);
#endif
    if (stream) {
        setvbuf(stream,NULL,_IONBF,0);
        esp_pm_dump_locks(stream); fclose(stream);

    }
    else locks.truncated=true;
    /* One bounded output allocation: no response DOM, grow/realloc buffer or
     * duplicated lock string. The SDK FILE is closed before this allocation. */
    char *out=malloc(VIBE_JSON_MAX+1);if (!out) return NULL;
    unsigned used=0;int n=snprintf(out,VIBE_JSON_MAX+1,"{\"event\":\"power.reply\",\"id\":");
    if (n<0 || n>VIBE_JSON_MAX) {free(out);return NULL;}used=(unsigned)n;
    cJSON quoted={.type=cJSON_String,.valuestring=(char *)id};
    if (!cJSON_PrintPreallocated(&quoted,out+used,VIBE_JSON_MAX+1-used,false)) {free(out);return NULL;}
    used+=(unsigned)strlen(out+used);
    if (owner) {
        n=snprintf(out+used,VIBE_JSON_MAX+1-used,",\"ctrlBoot\":%lu,\"ctrlOwner\":%lu",(unsigned long)boot,(unsigned long)owner);
        if (n<0 || (unsigned)n>=VIBE_JSON_MAX+1-used) {free(out);return NULL;}used+=(unsigned)n;
    }
#define U64(value) ((unsigned long long)(value))
    n=snprintf(out+used,VIBE_JSON_MAX+1-used,
        ",\"elapsed_ms\":%llu,\"uptime_ms\":%llu,\"voice_ms\":%llu,\"voice_sessions\":%u,"
        "\"last_voice_ms\":%llu,\"radio_ms\":%llu,\"sleep_ms\":%llu,\"blank_ms\":%llu,"
        "\"blank_sleep_ms\":%llu,\"longest_ms\":%llu,\"sleeps\":%u,\"rejects\":%u,"
        "\"usb_host\":%s,\"key_wake\":%s,\"battery\":%d,\"millivolts\":%d,"
        "\"heap\":{\"free\":%llu,\"used\":%llu,\"largest\":%llu,\"min_free\":%llu,"
        "\"dma_free\":%llu,\"dma_largest\":%llu},\"locks\":",
        U64((now-s.started_us)/1000),U64(now/1000),U64(s.voice_us/1000),(unsigned)s.voice_sessions,
        U64(s.last_voice_us/1000),U64(s.radio_us/1000),U64(s.sleep_us/1000),U64(s.blank_us/1000),
        U64(s.blank_sleep_us/1000),U64(s.longest_us/1000),(unsigned)s.sleeps,(unsigned)s.rejects,
        usb_serial_jtag_is_connected()?"true":"false",bsp_button_idle_wakeup_armed()?"true":"false",
        bsp_battery_soc(),bsp_battery_mv(),U64(heap.total_free_bytes),U64(heap.total_allocated_bytes),
        U64(heap.largest_free_block),U64(heap.minimum_free_bytes),U64(dma_free),U64(dma_largest));
#undef U64
    if (n<0 || (unsigned)n>=VIBE_JSON_MAX+1-used) {free(out);return NULL;}used+=(unsigned)n;
    quoted.valuestring=locks.text;
    /* Keep whole lock rows, reserving space for the closing diagnostic flag.
     * Arbitrary escaped IDs/lock names must never produce a partial JSON reply. */
    while (!cJSON_PrintPreallocated(&quoted,out+used,(int)(VIBE_JSON_MAX+1-used)-48,false)) {
        char *last=strrchr(locks.text,'\n');
        if (!last) {if (!locks.text[0]) {free(out);return NULL;}locks.text[0]=0;}
        else *last=0;
        locks.truncated=true;
    }
    used+=(unsigned)strlen(out+used);
    n=snprintf(out+used,VIBE_JSON_MAX+1-used,",\"locks_truncated\":%s}",locks.truncated?"true":"false");
    if (n<0 || (unsigned)n>=VIBE_JSON_MAX+1-used) {free(out);return NULL;}
    return out;
}
