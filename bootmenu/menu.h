#pragma once

#include <stdint.h>

/* One bit for each key, 1 = pressed */
#define KEY_UP      1u
#define KEY_DOWN    2u
#define KEY_POWER   4u

/* Implemented by keys_nabu.c and, for the emulator, by keys_qemu.c */
void keys_init(void);
unsigned int keys_read(void);
/* Called all the time while the menu waits */
void board_idle(void);

static inline uint32_t read32(uintptr_t addr)
{
#ifdef MOCK_MMIO
    extern uint32_t mock_read32(uintptr_t addr);
    return mock_read32(addr);
#else
    uint32_t value = *(volatile uint32_t *)addr;
    __asm__ volatile("dsb sy" ::: "memory");
    return value;
#endif
}

static inline void write32(uintptr_t addr, uint32_t value)
{
#ifdef MOCK_MMIO
    extern void mock_write32(uintptr_t addr, uint32_t value);
    mock_write32(addr, value);
#else
    __asm__ volatile("dsb sy" ::: "memory");
    *(volatile uint32_t *)addr = value;
#endif
}
