#include "sys.h"

volatile unsigned csr_traps;

void __attribute__((interrupt("machine"), aligned(4))) trap_handler(void)
{
    unsigned cause;
    __asm__ volatile("csrr %0, mcause" : "=r"(cause));
    if (cause & 0x80000000u) {
        unsigned t;
        __asm__ volatile("csrr %0, 0x345" : "=r"(t));
        t += 5u;
        __asm__ volatile("csrw 0x345, %0" : : "r"(t));
    }
    csr_traps++;
}

void csr_test(void)
{
    unsigned t;
    csr_traps = 0;
    __asm__ volatile("csrw mtvec, %0" : : "r"((unsigned)trap_handler));
    __asm__ volatile("csrr %0, 0xB01" : "=r"(t));
    t += 5u;
    __asm__ volatile("csrw 0x345, %0" : : "r"(t));
    __asm__ volatile("li a0, 0x80\n\tcsrw mie, a0" ::: "a0");
    __asm__ volatile("csrsi mstatus, 8");
    for (volatile int i = 0; i < 2000000 && csr_traps < 3u; i++) ;
    __asm__ volatile("csrci mstatus, 8");
    term_printf("csr: traps=%d\n", (int)csr_traps);
}
