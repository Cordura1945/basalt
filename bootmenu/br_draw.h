/* SPDX-License-Identifier: Apache-2.0
 * Made by ChatGPT for BasaltOS (Basalt-Labor 02).
 * Host-testable nabu display adapter. Caller owns the framebuffer.
 * No disk, device registers, heap, floating point, timing or input logic.
 */
#pragma once
#include <stdint.h>
#include "br_frames.h"

#ifndef BR_PORTRAIT
#error "br_frames.h is from an older pack.cjs"
#endif

// 90: the right edge of the panel is on top, the same as ROTATION_RIGHT in device/basalt/nabu/board.mk
#ifndef BR_TURN
#define BR_TURN 90
#endif
#if BR_TURN != 90 && BR_TURN != 270
#error "BR_TURN must be 90 or 270"
#endif

#define BR_WIDTH 1600u
#define BR_HEIGHT 2560u
#define BR_PIXELS (BR_WIDTH * BR_HEIGHT)

typedef uint64_t __attribute__((may_alias)) br_pair;

static inline unsigned br_at(unsigned x, unsigned y)
{
#if BR_TURN == 90
    return x * BR_WIDTH + (BR_WIDTH - 1u - y);
#else
    return (BR_HEIGHT - 1u - x) * BR_WIDTH + y;
#endif
}

/* RLE: bit 31 copies the previous row. Otherwise bits 30:24 = count-1.
 * Keep the previous line in normal RAM, never read from display memory.
 * The decoder's scratch buffer is 6400 bytes on a 16 KiB stack.
 * Only writes columns x0 to x1 and positions j0 to j1 of the panel's rows, j0 and j1 are even.
 */
static int br_unpack(volatile uint32_t *dst, unsigned capacity, const uint32_t *stream, unsigned words,
                     unsigned x0, unsigned x1, unsigned j0, unsigned j1)
{
    union { uint32_t one[BR_WIDTH]; uint64_t two[BR_WIDTH / 2]; } line;
    unsigned at = 0;
    if (!dst || !stream || capacity < BR_PIXELS || ((uintptr_t)dst & 7u) ||
        x1 > BR_HEIGHT || j1 > BR_WIDTH || (j0 | j1) & 1u)
        return 0;
    for (unsigned x = 0; x < x1; ++x) {
        unsigned j = 0;
        while (j < BR_WIDTH) {
            if (at >= words)
                return 0;
            uint32_t word = stream[at++];
            if (word & 0x80000000u) {
                unsigned n = word & 0x7fffffffu;
                if (!x || !n || n > BR_WIDTH - j)
                    return 0;
                j += n;
            } else {
                unsigned n = (word >> 24) + 1;
                if (n > BR_WIDTH - j)
                    return 0;
                while (n--)
                    line.one[j++] = word & 0xffffffu;
            }
        }
        if (x < x0)
            continue;
        /* Two pixels at once: without MMU and cache every access goes to the memory by itself. */
#if BR_TURN == 90
        volatile br_pair *row = (volatile br_pair *)(dst + x * BR_WIDTH);
        for (j = j0 / 2; j < j1 / 2; ++j)
            row[j] = line.two[j];
#else
        volatile br_pair *row = (volatile br_pair *)(dst + (BR_HEIGHT - 1u - x) * BR_WIDTH);
        for (j = j0 / 2; j < j1 / 2; ++j)
            row[BR_WIDTH / 2 - 1u - j] = line.two[j] >> 32 | line.two[j] << 32;
#endif
    }
    return x1 < BR_HEIGHT || at == words;
}

/* Draws the whole picture, or only the part that depends on the selection. */
static int br_draw(volatile uint32_t *dst, unsigned capacity, int selected, int whole)
{
    /* No table: the program isn't relocated, so it must not contain pointers. */
    const uint32_t *stream = selected ? br_frame_1 : br_frame_0;
    unsigned words = (selected ? sizeof br_frame_1 : sizeof br_frame_0) / sizeof(uint32_t);

    if (selected != 0 && selected != 1)
        return 0;
    return whole ? br_unpack(dst, capacity, stream, words, 0, BR_HEIGHT, 0, BR_WIDTH)
                 : br_unpack(dst, capacity, stream, words,
                             BR_CHANGE_X0, BR_CHANGE_X1, BR_CHANGE_J0, BR_CHANGE_J1);
}

/* The existing menu only counts down with BasaltOS preselected. A key
 * redraws the list without the line. A zero value performs no writes. */
static void br_countdown(volatile uint32_t *dst, unsigned capacity, int remaining, unsigned total)
{
    if (!dst || ((uintptr_t)dst & 3u) || capacity < BR_PIXELS ||
        remaining <= 0 || (unsigned)remaining > total || total > 3600u)
        return;
    unsigned lit = 1320u * (unsigned)remaining / total;
    for (unsigned x = 0; x < 1320u; x++)
        for (unsigned y = 788u; y < 796u; y++)
#if BR_PORTRAIT
            dst[br_at(y + 480u, 1599u - (140u + x))] = x < lit ? 0xb8faffu : 0x09516au;
#else
            dst[br_at(620u + x, y)] = x < lit ? 0xb8faffu : 0x09516au;
#endif
}
