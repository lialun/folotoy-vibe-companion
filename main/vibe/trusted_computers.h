#pragma once
#include "connection_request.h"
#include <stddef.h>

#define VIBE_TRUSTED_MAX 4
#define VIBE_TRUSTED_BLOB_MAX (5 + VIBE_TRUSTED_MAX * 173)
typedef struct { char client[37],token[65],name[49],label[25];bool alerts_disabled; } vibe_trusted_computer_t;
typedef struct { uint8_t count;vibe_trusted_computer_t entries[VIBE_TRUSTED_MAX]; } vibe_trusted_computers_t;

bool vibe_trusted_matches(const vibe_trusted_computers_t *s,const char *client,const char *token);
bool vibe_trusted_has(const vibe_trusted_computers_t *s,const char *client);
bool vibe_trusted_put(vibe_trusted_computers_t *s,const char *client,const char *token);
bool vibe_trusted_remove(vibe_trusted_computers_t *s,const char *client);
size_t vibe_trusted_encode(const vibe_trusted_computers_t *s,void *bytes,size_t capacity);
bool vibe_trusted_decode(vibe_trusted_computers_t *s,const void *bytes,size_t length);

int vibe_trusted_index(const vibe_trusted_computers_t *,const char *client);
bool vibe_computer_name(const char *name);
bool vibe_computer_label(const char *label);
bool vibe_trusted_configure(vibe_trusted_computers_t *,const char *client,const char *name,const char *label,bool alerts);

uint64_t vibe_trusted_revision(const vibe_trusted_computers_t *);
