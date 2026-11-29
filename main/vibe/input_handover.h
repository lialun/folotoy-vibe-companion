#pragma once
#include "model.h"
#include <stdatomic.h>

/* Callback capture and controller delivery may straddle a computer handover.
 * Odd epochs freeze input. A whole gesture captured before/during a handover
 * is consumed, including its release after the new computer becomes ready. */
typedef struct {
    atomic_uint raw,queued,epoch;
    unsigned consumed; /* Controller only, under v_mutex. */
} vibe_input_handover_t;
static inline void vibe_input_observe(vibe_input_handover_t *s,vibe_key_t key,vibe_event_t event) {
    if (event==V_PRESS) atomic_fetch_or_explicit(&s->raw,1u<<key,memory_order_release);
    else if (event==V_RELEASE) atomic_fetch_and_explicit(&s->raw,~(1u<<key),memory_order_release);
}
static inline uint32_t vibe_input_capture(vibe_input_handover_t *s) {
    atomic_fetch_add_explicit(&s->queued,1,memory_order_acq_rel);
    return atomic_load_explicit(&s->epoch,memory_order_acquire);
}
static inline void vibe_input_delivered(vibe_input_handover_t *s) {
    atomic_fetch_sub_explicit(&s->queued,1,memory_order_acq_rel);
}
static inline bool vibe_input_queue_idle(const vibe_input_handover_t *s) {
    return !atomic_load_explicit(&s->raw,memory_order_acquire) &&
        !atomic_load_explicit(&s->queued,memory_order_acquire);
}
/* Called while holding v_mutex, together with the session reservation. */
static inline void vibe_input_freeze(vibe_input_handover_t *s,bool frozen) {
    unsigned epoch=atomic_load_explicit(&s->epoch,memory_order_acquire);
    if ((epoch&1u)!=(unsigned)frozen) atomic_fetch_add_explicit(&s->epoch,1,memory_order_release);
}
static inline bool vibe_input_handover_consume(vibe_input_handover_t *s,vibe_key_t key,vibe_event_t event,uint32_t captured) {
    unsigned bit=1u<<key,current=atomic_load_explicit(&s->epoch,memory_order_acquire);
    if (!(captured&1u) && captured==current && !(s->consumed&bit)) return false;
    if (event==V_PRESS) s->consumed|=bit;
    if (event==V_RELEASE) s->consumed&=~bit;
    return true;
}
