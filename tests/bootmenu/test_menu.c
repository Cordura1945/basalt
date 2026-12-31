/*
 * Runs the real menu_main with a simulated clock, simulated keys and a picture in memory.
 * Every look at the clock takes 1 ms. A tablet can behave differently.
 */
#include <stdio.h>
#include <stdlib.h>
#include "../../bootmenu/menu.h"

int menu_main(const uint8_t *fdt);

struct press { unsigned int keys; uint64_t from, to; };

static const struct {
    const char *name;
    struct press presses[3];
    int choice;
    uint64_t earliest, latest;     /* ms until the menu ends */
} tests[] = {
    { "no key: Basalt after the countdown", {{0}}, 0, 5000, 5010 },
    { "power: Basalt", {{KEY_POWER, 1000, 1100}}, 0, 1000, 1100 },
    { "volume, power: Windows", {{KEY_DOWN, 600, 700}, {KEY_POWER, 1000, 1100}}, 1, 1000, 1100 },
    { "power held from switching on is ignored",
      {{KEY_POWER, 0, 300}, {KEY_DOWN, 600, 700}, {KEY_POWER, 1000, 1100}}, 1, 1000, 1100 },
    { "volume held from switching on is ignored",
      {{KEY_DOWN, 0, 300}, {KEY_POWER, 1000, 1100}}, 0, 1000, 1100 },
    { "power never released: Basalt after the countdown", {{KEY_POWER, 0, 100000}}, 0, 5000, 5010 },
    { "volume works while power is still held",
      {{KEY_POWER, 0, 900}, {KEY_UP, 400, 500}, {KEY_POWER, 1200, 1300}}, 1, 1200, 1300 },
    { "a held volume key counts once",
      {{KEY_UP, 500, 3000}, {KEY_POWER, 3500, 3600}}, 1, 3500, 3600 },
    { "a short disturbance is no key", {{KEY_POWER, 1000, 1010}}, 0, 5000, 5010 },
};

uint8_t mock_fb[1600 * 2560 * 4] __attribute__((aligned(8)));
#define FDT(options) "\xd0\x0d\xfe\xed\0\0\0\x60" options
static const uint8_t normal[0x60] __attribute__((aligned(8))) = FDT("androidboot.force_normal_boot=1");
static uint64_t now;
static unsigned int test;

uint64_t mock_ticks(void) { return now++; }
uint32_t mock_read32(uintptr_t addr) { (void)addr; return 0; }
void mock_write32(uintptr_t addr, uint32_t value) { (void)addr; (void)value; }
void keys_init(void) {}
void board_idle(void) {}

unsigned int keys_read(void)
{
    unsigned int keys = 0;

    for (int i = 0; i < 3; i++)
        if (now >= tests[test].presses[i].from && now < tests[test].presses[i].to)
            keys |= tests[test].presses[i].keys;
    return keys;
}

int main(void)
{
    int failed = 0;

    for (test = 0; test < sizeof(tests) / sizeof(tests[0]); test++) {
        now = 0;
        int choice = menu_main(normal);
        int ok = choice == tests[test].choice && now >= tests[test].earliest && now <= tests[test].latest;
        printf("%s %s (%s after %llu ms)\n", ok ? "PASS" : "FAIL", tests[test].name,
               choice ? "Windows" : "Basalt", (unsigned long long)now);
        failed |= !ok;
    }

    /* Must return without looking at the keys and without touching the screen */
    static const struct { const char *name; uint8_t fdt[0x60] __attribute__((aligned(8))); } no_menu[] = {
        { "recovery: no menu", FDT("androidboot.slot_suffix=_a") },
        { "option set to 0: no menu", FDT("androidboot.force_normal_boot=0") },
        { "charging: no menu", FDT("androidboot.force_normal_boot=1 androidboot.mode=charger") },
        { "damaged device tree: no menu", "androidboot.force_normal_boot=1" },
    };
    for (unsigned int i = 0; i < sizeof(no_menu) / sizeof(no_menu[0]); i++) {
        now = 0;
        mock_fb[0] = 42;
        int ok = menu_main(no_menu[i].fdt) == 0 && now == 0 && mock_fb[0] == 42;
        printf("%s %s\n", ok ? "PASS" : "FAIL", no_menu[i].name);
        failed |= !ok;
    }
    return failed;
}
