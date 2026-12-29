/*
 * Boot menu: Basalt or Windows. Runs before the kernel and draws into the picture that the
 * bootloader left on the screen. It has no access to the storage and saves nothing.
 *
 * Basalt starts by itself after TIMEOUT_S seconds. That is also what happens when no key can be read.
 */
#include "menu.h"
#include "font.h"

/* cont_splash_region in sm8150.dtsi, format and size as in the UEFI port for nabu */
#ifdef MOCK_MMIO
extern uint8_t mock_fb[];
#define FB_BASE     ((uintptr_t)mock_fb)
#else
#define FB_BASE     0x9c000000ul
#endif
#define FB_WIDTH    1600
#define FB_HEIGHT   2560

#define TIMEOUT_S       5
#define IDLE_S          60      /* after the first key press */
#define DEBOUNCE_MS     30

#define BLACK       0x000000u
#define WHITE       0xffffffu
#define GREY        0x9aa0a6u
#define SELECTED    0x2f5d8au
#define BOX         0x202124u

#define BOX_X       200
#define BOX_W       (FB_WIDTH - 2 * BOX_X)
#define BOX_H       220
#define BOX_Y(i)    (1000 + (i) * (BOX_H + 50))

#ifdef MOCK_MMIO
extern uint64_t mock_ticks(void);

static uint64_t ticks(void)
{
    return mock_ticks();
}

static uint64_t ticks_per_ms(void)
{
    return 1;
}
#else
static uint64_t ticks(void)
{
    uint64_t value;
    __asm__ volatile("isb; mrs %0, cntvct_el0" : "=r"(value));
    return value;
}

static uint64_t ticks_per_ms(void)
{
    uint64_t value;
    __asm__ volatile("mrs %0, cntfrq_el0" : "=r"(value));
    return value >= 1000 ? value / 1000 : 19200;
}
#endif

static void fill(int x, int y, int w, int h, uint32_t color)
{
    uint64_t two = ((uint64_t)color << 32) | color;

    /* x and w are even, pairs of pixels are faster without a cache */
    for (int row = y; row < y + h; row++) {
        volatile uint64_t *p = (volatile uint64_t *)(FB_BASE + ((uint64_t)row * FB_WIDTH + x) * 4);
        for (int i = 0; i < w / 2; i++)
            p[i] = two;
    }
}

static uint32_t blend(uint32_t fg, uint32_t bg, uint32_t alpha)
{
    uint32_t out = 0;
    for (int shift = 0; shift < 24; shift += 8) {
        uint32_t f = (fg >> shift) & 0xff, b = (bg >> shift) & 0xff;
        out |= ((f * alpha + b * (15 - alpha)) / 15) << shift;
    }
    return out;
}

static const struct glyph *find_glyph(char c)
{
    for (unsigned int i = 0; i < sizeof(glyphs) / sizeof(glyphs[0]); i++)
        if (glyphs[i].c == c)
            return &glyphs[i];
    return &glyphs[0];
}

/* Centered text, each pixel of the font takes scale x scale pixels / 2 */
static void text(const char *s, int y, int half_scale, uint32_t fg, uint32_t bg)
{
    int width = 0;
    for (const char *p = s; *p; p++)
        width += find_glyph(*p)->width;
    int x = (FB_WIDTH - width * half_scale / 2) / 2;

    for (; *s; s++) {
        const struct glyph *g = find_glyph(*s);
        const uint8_t *run = font_runs + g->offset;
        int left = 0;
        uint32_t color = bg;

        /* Unpack one row, then write it as often as the scale needs */
        for (int row = 0; row < FONT_HEIGHT; row++) {
            uint8_t line[FONT_MAX_WIDTH];
            for (int i = 0; i < g->width; i++) {
                if (!left) {
                    color = *run >> 4;
                    left = (*run++ & 15) + 1;
                }
                line[i] = (uint8_t)color;
                left--;
            }
            for (int yy = row * half_scale / 2; yy < (row + 1) * half_scale / 2; yy++) {
                volatile uint32_t *out =
                    (volatile uint32_t *)(FB_BASE + ((uint64_t)(y + yy) * FB_WIDTH + x) * 4);
                for (int xx = 0; xx < g->width * half_scale / 2; xx++) {
                    uint8_t alpha = line[xx * 2 / half_scale];
                    if (alpha)
                        out[xx] = blend(fg, bg, alpha);
                }
            }
        }
        x += g->width * half_scale / 2;
    }
}

static void draw_items(int selected)
{
    static const char names[2][12] = { "Basalt", "Windows 11" };

    for (int i = 0; i < 2; i++) {
        uint32_t bg = i == selected ? SELECTED : BOX;
        fill(BOX_X, BOX_Y(i), BOX_W, BOX_H, bg);
        text(names[i], BOX_Y(i) + (BOX_H - FONT_HEIGHT * 3 / 2) / 2, 3, WHITE, bg);
    }
}

static void draw_countdown(int seconds)
{
    char line[] = "Basalt startet in 0 s";

    fill(0, 1620, FB_WIDTH, FONT_HEIGHT, BLACK);
    if (seconds > 0) {
        line[18] = (char)('0' + seconds);
        text(line, 1620, 2, GREY, BLACK);
    }
}

/* Charging while switched off also starts the kernel. Looks for the kernel command line option
   in the device tree, without interpreting it. */
static int is_charger_mode(const uint8_t *fdt)
{
    static const char option[] = "androidboot.mode=charger";
    const uint32_t length = sizeof(option) - 1;

    if (!fdt || ((uintptr_t)fdt & 7) || fdt[0] != 0xd0 || fdt[1] != 0x0d || fdt[2] != 0xfe || fdt[3] != 0xed)
        return 0;
    uint32_t size = (uint32_t)fdt[4] << 24 | (uint32_t)fdt[5] << 16 | (uint32_t)fdt[6] << 8 | fdt[7];
    if (size > 0x200000 || size < length)
        return 0;
    for (uint32_t i = 0; i <= size - length; i++) {
        uint32_t k = 0;
        while (k < length && fdt[i + k] == (uint8_t)option[k])
            k++;
        if (k == length)
            return 1;
    }
    return 0;
}

int menu_main(const uint8_t *fdt)
{
    if (is_charger_mode(fdt))
        return 0;

    const uint64_t ms = ticks_per_ms();
    int selected = 0, shown = TIMEOUT_S, touched = 0;

    keys_init();
    fill(0, 0, FB_WIDTH, FB_HEIGHT, BLACK);
    text("Startauswahl", 760, 3, WHITE, BLACK);
    draw_items(selected);
    draw_countdown(shown);
    text("Lautst\xe4rketasten: ausw" "\xe4" "hlen", 1760, 2, GREY, BLACK);
    text("Ein/Aus-Taste: starten", 1850, 2, GREY, BLACK);

    /* A key counts when it is pressed after it was seen released. The power key is often still
       held from switching on, so every key counts as pressed until it was read as released. */
    unsigned int armed = 0, stable = ~0u, last = ~0u;
    uint64_t start = ticks(), changed = start;

    for (;;) {
        uint64_t now = ticks();
        unsigned int raw = keys_read();

        board_idle();

        if (raw != last) {
            last = raw;
            changed = now;
        } else if (now - changed >= DEBOUNCE_MS * ms) {
            stable = raw;
        }
        unsigned int pressed = stable & armed;
        armed = (armed | ~stable) & ~pressed;

        if (pressed) {
            start = now;
            if (!touched) {
                touched = 1;
                draw_countdown(0);
            }
            if (pressed & KEY_POWER)
                return selected;
            /* Two entries: both volume keys change to the other one, so one working key is enough. */
            selected ^= 1;
            draw_items(selected);
        }

        uint64_t seconds = (now - start) / (1000 * ms);
        if (touched) {
            if (seconds >= IDLE_S)
                return 0;
        } else {
            if (seconds >= TIMEOUT_S)
                return 0;
            if (TIMEOUT_S - (int)seconds != shown) {
                shown = TIMEOUT_S - (int)seconds;
                draw_countdown(shown);
            }
        }
    }
}
