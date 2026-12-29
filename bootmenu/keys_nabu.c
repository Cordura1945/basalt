/*
 * Keys of the Xiaomi Pad 5. All three are connected to the PM8150 and are read through the SPMI
 * arbiter (version 5). Offsets and commands as in drivers/spmi/spmi-pmic-arb.c of the kernel,
 * addresses from sm8150.dtsi. Only reads: nothing in the PMIC is changed.
 */
#include "menu.h"

#define ARB_CORE        0x0c440000ul
#define ARB_CORE_SIZE   0x1100u
#define ARB_VERSION     0x0000u
#define ARB_APID_MAP(n) (0x900u + 4u * (n))
#define ARB_OBSERVER    0x0e600000ul        /* execution environment 0 */
#define ARB_CHANNEL(n)  (ARB_OBSERVER + 0x80u * (n))

#define CHANNEL_CMD     0x00u
#define CHANNEL_STATUS  0x08u
#define CHANNEL_RDATA0  0x18u
#define STATUS_DONE     1u
#define OP_EXT_READL    1u

#define PON_RT_STS      0x0810u             /* bit 0: power, bit 1: volume down */
#define GPIO6_RT_STS    0xc510u             /* bit 0: level, volume up pulls it down */
#define GPIO6_EN_CTL    0xc546u             /* bit 7: GPIO enabled */

/* Watchdog of the processor. Whether the bootloader leaves it running is unknown. */
#define WDT_BASE        0x17c10000ul
#define WDT_RST         0x04u
#define WDT_EN          0x08u

#define NO_APID         0xffffffffu

static uint32_t apid_pon, apid_gpio6;
static int gpio6_ok;

static uint32_t find_apid(uint32_t ppid)
{
    uint32_t apid = NO_APID;

    for (uint32_t n = 0; ARB_APID_MAP(n) < ARB_CORE_SIZE; n++) {
        uint32_t value = read32(ARB_CORE + ARB_APID_MAP(n));
        if (value && ((value >> 8) & 0xfff) == ppid)
            apid = n;
    }
    return apid;
}

/* Returns the byte, or -1 when the arbiter doesn't answer. */
static int pmic_read(uint32_t apid, uint32_t addr)
{
    if (apid == NO_APID)
        return -1;
    write32(ARB_CHANNEL(apid) + CHANNEL_CMD, (OP_EXT_READL << 27) | ((addr & 0xff) << 4));
    for (int i = 0; i < 100000; i++) {
        uint32_t status = read32(ARB_CHANNEL(apid) + CHANNEL_STATUS);
        if (status & STATUS_DONE)
            return status == STATUS_DONE ? (int)(read32(ARB_CHANNEL(apid) + CHANNEL_RDATA0) & 0xff) : -1;
    }
    return -1;
}

void keys_init(void)
{
    apid_pon = apid_gpio6 = NO_APID;
    gpio6_ok = 0;
    if (read32(ARB_CORE + ARB_VERSION) < 0x50000000u)
        return;
    apid_pon = find_apid(PON_RT_STS >> 8);
    apid_gpio6 = find_apid(GPIO6_RT_STS >> 8);
    int enabled = pmic_read(apid_gpio6, GPIO6_EN_CTL);
    gpio6_ok = enabled >= 0 && (enabled & 0x80);
}

unsigned int keys_read(void)
{
    unsigned int keys = 0;
    int pon = pmic_read(apid_pon, PON_RT_STS);

    if (pon >= 0) {
        if (pon & 1)
            keys |= KEY_POWER;
        if (pon & 2)
            keys |= KEY_DOWN;
    }
    if (gpio6_ok) {
        int gpio = pmic_read(apid_gpio6, GPIO6_RT_STS);
        if (gpio >= 0 && !(gpio & 1))
            keys |= KEY_UP;
    }
    return keys;
}

void board_idle(void)
{
    if (read32(WDT_BASE + WDT_EN) & 1)
        write32(WDT_BASE + WDT_RST, 1);
}
