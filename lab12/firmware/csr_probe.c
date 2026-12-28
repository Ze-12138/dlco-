#include "sys.h"
void csr_probe(void)
{
    unsigned x, y, t, c;
    x = 0x12345678u;
    __asm__ volatile("csrw 0x340, %0" : : "r"(x));
    __asm__ volatile("csrr %0, 0x340" : "=r"(y));
    __asm__ volatile("csrr %0, 0xB01" : "=r"(t));
    __asm__ volatile("csrr %0, 0x345" : "=r"(c));
    term_printf("csrprobe: mscratch=%x mtime=%d cmp=%d\n", y, (int)t, (int)c);
    __asm__ volatile("csrw 0x345, %0" : : "r"(0xffffffffu));
}
