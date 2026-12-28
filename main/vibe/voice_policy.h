#pragma once

/* Local resource/scheduling policy, not wire-format fields. Keep time budgets
 * here so a retry or memory change cannot silently diverge across workers. */
enum {
    V_VOICE_TX_SLOTS=6,
    V_VOICE_RETAIN_MS=600,
    V_VOICE_HISTORY_MS=3000,
    V_VOICE_MAX_HISTORY=30,
    // One maximum-MTU audio frame is four notifications. Under controller
    // pressure, give the receiver one 200 ms receipt interval plus two ticks.
    V_VOICE_BUSY_PACKETS=4,
    V_VOICE_RECEIPT_WAIT_MS=240,
    V_VOICE_RETRY_MS=20,
    V_VOICE_RETRY_MAX_MS=80,
    V_VOICE_MAX_TRIES=8,
    V_VOICE_MAX_REPAIRS=2,
    V_VOICE_HEAP_RESERVE=22*1024,
    /* Keep the measured two-second profile before spending headroom on
     * optional history. Never reserve a second pool for playback. */
    V_VOICE_BASE_HISTORY=20,
    V_VOICE_EXTENDED_RESERVE=36*1024,
    V_VOICE_EXTENDED_CONTIGUOUS=12*1024,
    V_VOICE_READY_MS=1500,
    V_VOICE_START_RETRY_MS=250,
    V_VOICE_RECORD_MS=180000,
};
