#pragma once
#include <stdbool.h>
#include <stdint.h>

/* Totals only: no history, timer, task or per-wakeup allocation. */
typedef struct {
    uint64_t started_us, sleep_us, longest_us;
    uint64_t blank_since_us, blank_us, blank_sleep_us;
    uint32_t sleeps, rejects;
    bool blank;
    uint64_t voice_us, last_voice_us, radio_us, radio_since_us;
    uint32_t voice_sessions;
    bool radio;
} vibe_power_stats_t;

static inline void vibe_power_stats_voice(vibe_power_stats_t *s, uint64_t began,
                                          uint64_t duration, uint64_t now) {
    uint64_t start=began>s->started_us?began:s->started_us;
    if (now<=start) return;
    if (duration>now-start) duration=now-start;
    if (!duration) return;
    s->voice_us+=duration;s->last_voice_us=now;++s->voice_sessions;
}
static inline void vibe_power_stats_radio(vibe_power_stats_t *s, bool active, uint64_t now) {
    if (s->radio==active) return;
    if (s->radio && now>=s->radio_since_us) s->radio_us+=now-s->radio_since_us;
    s->radio=active;s->radio_since_us=now;
}

static inline void vibe_power_stats_screen(vibe_power_stats_t *s, bool awake, uint64_t now) {
    if (s->blank == !awake) return;
    if (s->blank && now >= s->blank_since_us) s->blank_us += now-s->blank_since_us;
    s->blank = !awake;
    s->blank_since_us = now;
}
static inline void vibe_power_stats_sleep(vibe_power_stats_t *s, bool success, uint64_t duration) {
    if (!success) { ++s->rejects; return; }
    ++s->sleeps;
    s->sleep_us += duration;
    if (s->blank) s->blank_sleep_us += duration;
    if (duration > s->longest_us) s->longest_us = duration;
}
