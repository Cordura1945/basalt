/* Runs keys_nabu.c on the build computer against a model of the SPMI arbiter. */
#include <stdio.h>
#include <string.h>

#include "../../bootmenu/menu.h"

static uint8_t pmic[0x10000];           /* registers of the PM8150, slave 0 */
static uint32_t version, map[512], data[512], status[512];
static int dead, watchdog_on, watchdog_resets, bad_access;

uint32_t mock_read32(uintptr_t addr)
{
    if (addr == 0x0c440000)
        return version;
    if (addr >= 0x0c440900 && addr < 0x0c441100)
        return map[(addr - 0x0c440900) / 4];
    if (addr >= 0x0e600000 && addr < 0x0e610000) {
        unsigned int apid = (addr - 0x0e600000) / 0x80;
        switch (addr & 0x7f) {
        case 0x08: return dead ? 0 : status[apid];
        case 0x18: return data[apid];
        }
    }
    if (addr == 0x17c10008)
        return watchdog_on;
    bad_access++;
    return 0;
}

void mock_write32(uintptr_t addr, uint32_t value)
{
    if (addr >= 0x0e600000 && addr < 0x0e610000 && !(addr & 0x7f)) {
        unsigned int apid = (addr - 0x0e600000) / 0x80;
        unsigned int ppid = (map[apid] >> 8) & 0xfff;
        if (value >> 27 != 1 || value & 7 || ppid > 0xff) {     /* extended read long, 1 byte */
            status[apid] = 3;
            return;
        }
        data[apid] = 0xabcdef00u | pmic[ppid << 8 | ((value >> 4) & 0xff)];
        status[apid] = 1;
    } else if (addr == 0x17c10004 && value == 1) {
        watchdog_resets++;
    } else {
        bad_access++;
    }
}

static int failed;
static void expect(const char *name, unsigned int keys)
{
    unsigned int got = keys_read();
    failed += got != keys;
    printf("%s %s\n", got == keys ? "PASS" : "FAIL", name);
}

int main(void)
{
    version = 0x50010000;
    map[3] = 0x108 << 8;                /* same peripheral of another slave */
    map[7] = 0x008 << 8;
    map[9] = 0x0c5 << 8;
    map[200] = 0x008 << 8 | 1u << 24;   /* second channel for the same peripheral */
    pmic[0xc546] = 0x80;
    pmic[0xc510] = 1;

    keys_init();
    expect("no key", 0);
    pmic[0x0810] = 1;
    expect("power", KEY_POWER);
    pmic[0x0810] = 2;
    expect("volume down", KEY_DOWN);
    pmic[0x0810] = 0;
    pmic[0xc510] = 0;
    expect("volume up", KEY_UP);
    pmic[0xc546] = 0;
    keys_init();
    expect("volume up not configured", 0);
    pmic[0x0810] = 1;
    expect("power still works", KEY_POWER);
    dead = 1;
    expect("arbiter doesn't answer", 0);
    dead = 0;
    version = 0x30000000;
    keys_init();
    expect("other arbiter version", 0);

    board_idle();
    failed += watchdog_resets != 0;
    watchdog_on = 1;
    board_idle();
    failed += watchdog_resets != 1;
    failed += bad_access != 0;
    printf("RESULT %d failed\n", failed);
    return failed != 0;
}
