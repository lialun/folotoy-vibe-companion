#pragma once
#include <stddef.h>
#include <stdint.h>
#define MALLOC_CAP_DMA (1U << 4)
#define MALLOC_CAP_INTERNAL (1U << 1)
#define MALLOC_CAP_DEFAULT (1U << 3)
#define MALLOC_CAP_8BIT (1U << 2)
typedef struct {
    size_t total_free_bytes,total_allocated_bytes,largest_free_block,minimum_free_bytes;
    size_t allocated_blocks,free_blocks,total_blocks;
} multi_heap_info_t;
void heap_caps_get_info(multi_heap_info_t *info,uint32_t caps);
size_t heap_caps_get_free_size(uint32_t caps);
size_t heap_caps_get_largest_free_block(uint32_t caps);
