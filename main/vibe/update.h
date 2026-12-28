#pragma once
#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

#define V_UPDATE_APP 0x10000u
#define V_UPDATE_SLOT 0x340000u
#define V_UPDATE_DATA (V_UPDATE_APP + V_UPDATE_SLOT)
#define V_UPDATE_FULL (V_UPDATE_DATA + 0x2000u)
#define V_UPDATE_HEADER 256u
#define V_UPDATE_VERSION 12

typedef enum {
    UPDATE_WAIT, UPDATE_CHECKING, UPDATE_CURRENT, UPDATE_AVAILABLE,
    UPDATE_CONFIRM, UPDATE_INSTALLING, UPDATE_REBOOT, UPDATE_CHECK_FAILED,
    UPDATE_FAILED, UPDATE_LOW, UPDATE_ROLLBACK, UPDATE_INCOMPATIBLE
} vibe_update_phase_t;

typedef enum {
    UPDATE_OK, UPDATE_NOT_READY, UPDATE_OFFLINE, UPDATE_CLOCK, UPDATE_BLE,
    UPDATE_MEMORY, UPDATE_LAYOUT, UPDATE_CONNECT, UPDATE_HTTP, UPDATE_SIZE,
    UPDATE_TIMEOUT, UPDATE_SHORT, UPDATE_RANGE, UPDATE_VERSION_MISMATCH,
    UPDATE_FLASH, UPDATE_HASH, UPDATE_SIGNATURE, UPDATE_SELECTOR, UPDATE_BATTERY,
    UPDATE_RELAY_LOST, UPDATE_RELAY_FETCH, UPDATE_RELAY_STALE, UPDATE_DNS
} vibe_update_error_t;
typedef struct {
    vibe_update_phase_t phase;
    vibe_update_error_t error;
    unsigned retries;
    char current[V_UPDATE_VERSION], latest[V_UPDATE_VERSION];
    unsigned percent;
    bool relay;
} vibe_update_view_t;
static inline bool update_power_ok(int percent) { return percent>50 && percent<=100; }
static inline bool update_busy(vibe_update_phase_t s) {
    return s==UPDATE_INSTALLING || s==UPDATE_REBOOT;
}

typedef struct { char sha[65]; uint32_t size; } vibe_package_t;
typedef struct {
    vibe_package_t offer;
    uint32_t nonce;
    uint64_t deadline;
} vibe_update_session_t;

void update_request(vibe_update_session_t *session,vibe_update_view_t *view,uint32_t nonce,uint64_t now);
void update_timeout(vibe_update_session_t *session,vibe_update_view_t *view,uint64_t now);
bool update_result(vibe_update_session_t *session,vibe_update_view_t *view,uint32_t nonce,
                   const char *version,const char *sha,uint32_t size);
bool update_header(const uint8_t *header,size_t size,char version[V_UPDATE_VERSION]);
int update_version(const char *version);
bool update_slots(uint32_t running,uint32_t target,uint32_t capacity,uint32_t size);
bool update_digest(const vibe_package_t *p,const uint8_t digest[32]);
vibe_update_phase_t update_decide(const vibe_update_view_t *u,bool ready,int battery);

#define V_UPDATE_BLOCK 1024u
#define V_UPDATE_TABLE (6u * 32) // five entries plus their IDF MD5 record
typedef enum { BLOCK_REJECT, BLOCK_SKIP, BLOCK_START, BLOCK_WRITE } vibe_block_t;
vibe_block_t update_block(unsigned pos,const uint8_t *data,size_t len,
                          const uint8_t *table,const char *expected);

// A partial response must name the exact uncommitted suffix of this package.
bool update_range_ok(const char *value,uint32_t offset,uint32_t total);
