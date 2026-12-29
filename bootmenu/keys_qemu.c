/* Keys for the emulator: characters on the serial port. Each one is held for 100 ms. */
#include "menu.h"

#define UART        0x09000000ul
#define UART_DR     0x00u
#define UART_FR     0x18u

void keys_init(void)
{
}

static uint64_t ticks(void)
{
    uint64_t value;
    __asm__ volatile("isb; mrs %0, cntvct_el0" : "=r"(value));
    return value;
}

unsigned int keys_read(void)
{
    static unsigned int key;
    static uint64_t since;
    uint64_t frequency;

    __asm__ volatile("mrs %0, cntfrq_el0" : "=r"(frequency));
    if (key && ticks() - since < frequency / 10)
        return key;
    key = 0;
    if (read32(UART + UART_FR) & 0x10)
        return 0;
    switch (read32(UART + UART_DR) & 0xff) {
    case 'u': key = KEY_UP; break;
    case 'd': key = KEY_DOWN; break;
    case 'p': key = KEY_POWER; break;
    }
    since = ticks();
    return key;
}

void board_idle(void)
{
}
