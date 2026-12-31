/*
 * Draws the menu into memory: whole picture, change of the selection, countdown, damaged data.
 * Based on renderer.c of ChatGPT (Basalt-Labor 02). Doesn't show how the tablet displays it.
 */
#include <stdio.h>
#include <string.h>
#include "../../bootmenu/br_draw.h"

static uint32_t memory[BR_PIXELS + 4] __attribute__((aligned(8)));
static uint32_t whole[2][BR_PIXELS];
static uint32_t *const fb = memory + 2;
static int failed;

static void check(const char *name, int ok)
{
    printf("%s %s\n", ok ? "PASS" : "FAIL", name);
    failed |= !ok;
}

static uint32_t pixel(unsigned x, unsigned y)
{
#if BR_PORTRAIT
    return fb[br_at(y + 480u, 1599u - (x - 480u))];
#else
    return fb[br_at(x, y)];
#endif
}

int main(void)
{
    memory[1] = memory[BR_PIXELS + 2] = 0x12345678;

    int ok = 1;
    for (int i = 0; i < 2; i++) {
        ok &= br_draw(fb, BR_PIXELS, i, 1);
        memcpy(whole[i], fb, sizeof whole[i]);
        /* The selected entry is bright, the other one dark, the corners are black */
        ok &= (pixel(640, 610 + 272 * i) & 255) > 75 && (pixel(640, 610 + 272 * (1 - i)) & 255) < 35;
        ok &= !fb[0] && !fb[BR_WIDTH-1] && !fb[BR_PIXELS-BR_WIDTH] && !fb[BR_PIXELS-1];
        /* The small key legend must be visible in both orientations. */
        int legend = 0;
        for (unsigned y = 1280; y < 1360; y++)
            for (unsigned x = 660; x < 1900; x++)
                legend += (pixel(x, y) & 255) > 85;
        ok &= legend > 2000;
    }
    check("both pictures", ok);

    ok = br_draw(fb, BR_PIXELS, 0, 1);
    for (int n = 5; n > 0; n--) {
        br_countdown(fb, BR_PIXELS, n, 5);
        for (unsigned x = 0; x < 1320; x++)
            ok &= pixel(620 + x, 792) == (x < 264u * n ? 0xb8faffu : 0x09516au);
    }
    check("countdown", ok);

    ok = 1;
    for (int i = 1; i < 6; i++)
        ok &= br_draw(fb, BR_PIXELS, i & 1, 0) && !memcmp(fb, whole[i & 1], sizeof whole[0]);
    check("a change of the selection leaves the same picture, without the countdown", ok);

    static const uint32_t too_long[13] = { [0 ... 12] = 0x7f000000 }, no_row_before[] = { 0x80000001 };
    ok = !br_draw(fb, BR_PIXELS - 1, 0, 1) && !br_draw(fb, BR_PIXELS, 2, 1) && !br_draw(0, BR_PIXELS, 0, 1);
    ok &= !br_unpack(fb, BR_PIXELS, too_long, 13, 0, BR_HEIGHT, 0, BR_WIDTH);
    ok &= !br_unpack(fb, BR_PIXELS, no_row_before, 1, 0, BR_HEIGHT, 0, BR_WIDTH);
    ok &= !br_unpack(fb, BR_PIXELS, br_frame_0, 10, 0, BR_HEIGHT, 0, BR_WIDTH);
    check("damaged data is refused", ok);
    check("nothing written outside", memory[1] == 0x12345678 && memory[BR_PIXELS + 2] == 0x12345678);
    return failed;
}
