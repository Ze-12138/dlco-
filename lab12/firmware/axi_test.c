#include "sys.h"

#define AXI_ADDR   (AXI_BASE + 0x00u)
#define AXI_WDATA  (AXI_BASE + 0x04u)
#define AXI_CTRL   (AXI_BASE + 0x08u)
#define AXI_STATUS (AXI_BASE + 0x0Cu)
#define AXI_RDATA  (AXI_BASE + 0x10u)

static void axil_write(uint32_t a, uint32_t d)
{
    int guard = 100000;
    REG32(AXI_ADDR)  = a;
    REG32(AXI_WDATA) = d;
    REG32(AXI_CTRL)  = 3u;              /* start + write */
    while (!(REG32(AXI_STATUS) & 2u) && --guard) { }
    REG32(AXI_CTRL) = 0u;
}

static uint32_t axil_read(uint32_t a)
{
    int guard = 100000;
    uint32_t v;
    REG32(AXI_ADDR) = a;
    REG32(AXI_CTRL) = 1u;               /* start + read */
    while (!(REG32(AXI_STATUS) & 2u) && --guard) { }
    v = REG32(AXI_RDATA);
    REG32(AXI_CTRL) = 0u;
    return v;
}

void axi_test(void)
{
    uint32_t a, b, c, d;
    axil_write(0x00A00000u, 0x00005A5Au);
    axil_write(0x00A00004u, 0x12345678u);
    axil_write(0x00A00008u, 0xCAFEBABEu);
    a = axil_read(0x00A00000u);
    b = axil_read(0x00A00004u);
    c = axil_read(0x00A00008u);
    d = axil_read(0x00A0000Cu);
    term_printf("axi: id=%x scratch=%x test=%x r3=%x\n", a, b, c, d);
}
