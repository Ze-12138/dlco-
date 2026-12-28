#include "sys.h"

void music_test(void)
{
    term_puts("  audio: 3-channel synth test (2 s)\n");

    for (int ch = 0; ch < 3; ch++) {
        for (int i = 0; i < 32; i++) {
            REG32(AUD_PAT(ch) + (uint32_t)i * 4u) = 0;
        }
    }

    /* A4 = 440 Hz, inc = 440 * 2^24 / 48000 = 153792 */
    for (int i = 0; i < 20; i++) {
        uint32_t inc = 153792u;
        if (i >= 10) inc = 115200u;
        REG32(AUD_PAT(0) + (uint32_t)i * 4u) = (inc << 8) | 180u;
        REG32(AUD_PAT(1) + (uint32_t)i * 4u) = ((inc / 2u) << 8) | 120u;
    }
    REG32(AUD_LOOP) = 20;
    REG32(AUD_CTRL) = 1;      /* start */
    delay_ms(2200);
    REG32(AUD_CTRL) = 2;      /* stop */
    term_puts("  audio: done\n");
}
