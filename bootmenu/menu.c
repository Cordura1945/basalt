/*
 * Boot menu: Basalt or Windows. Runs before the kernel and draws into the picture that the
 * bootloader left on the screen. It has no access to the storage and saves nothing.
 *
 * Basalt starts by itself after TIMEOUT_S seconds. That is also what happens when no key can be read.
 */
#include "menu.h"
#include "br_draw.h"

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

_Static_assert(FB_WIDTH == BR_WIDTH && FB_HEIGHT == BR_HEIGHT, "Unexpected panel size");
#define BR_FB ((volatile uint32_t *)FB_BASE)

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

static void draw_countdown(int seconds)
{
    br_countdown(BR_FB, BR_PIXELS, seconds, TIMEOUT_S);
}

static int starts_with(const uint8_t *text, uint32_t left, const char *option)
{
    uint32_t i = 0;
    while (option[i] && i < left && text[i] == (uint8_t)option[i])
        i++;
    return !option[i];
}

/* The bootloader starts this kernel for Android, for the recovery with fastbootd and for charging
   while switched off. Only the first one gets a menu, so that the others don't depend on it.
   Android's init decides by the same options (ForceNormalBoot, IsChargerMode). Looks for them in
   the device tree, without interpreting it. */
static int is_normal_boot(const uint8_t *fdt)
{
    int normal = 0;

    if (!fdt || ((uintptr_t)fdt & 7) || fdt[0] != 0xd0 || fdt[1] != 0x0d || fdt[2] != 0xfe || fdt[3] != 0xed)
        return 0;
    uint32_t size = (uint32_t)fdt[4] << 24 | (uint32_t)fdt[5] << 16 | (uint32_t)fdt[6] << 8 | fdt[7];
    if (size > 0x200000)
        return 0;
    for (uint32_t i = 8; i < size; i++) {
        if (fdt[i] != 'a')
            continue;
        if (starts_with(fdt + i, size - i, "androidboot.mode=charger"))
            return 0;
        if (starts_with(fdt + i, size - i, "androidboot.force_normal_boot=1"))
            normal = 1;
    }
    return normal;
}

int menu_main(const uint8_t *fdt)
{
    if (!is_normal_boot(fdt))
        return 0;

    const uint64_t ms = ticks_per_ms();
    int selected = 0, shown = TIMEOUT_S, touched = 0;

    keys_init();
    if (!br_draw(BR_FB, BR_PIXELS, selected, 1))
        return 0;
    draw_countdown(shown);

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
            if (!br_draw(BR_FB, BR_PIXELS, selected, 0))
                return 0;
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
