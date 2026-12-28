#include "sys.h"

typedef struct {
    uint8_t down;
    uint8_t peak;
    uint8_t head;
    uint8_t filled;
    uint8_t overflow;
    uint8_t r_down;
    uint8_t esc_down;
    uint32_t seen;
    uint32_t ring[32];
} KeysState;

static int keys_lane(uint16_t code)
{
    switch (code) {
    case SC_D: return 0;
    case SC_F: return 1;
    case SC_G: return 2;
    case SC_H: return 3;
    case SC_J: return 4;
    default: return -1;
    }
}

static int keys_pop(uint8_t m)
{
    int n = 0;
    while (m) {
        n += (int)(m & 1u);
        m >>= 1;
    }
    return n;
}

void keys_init(KeysState *s)
{
    memset(s, 0, sizeof(*s));
}

/* 0 = no UI action, 1 = R reset, 2 = Esc exit. */
int keys_update(KeysState *s, const KbdEvent *e)
{
    uint16_t code = e->code;
    int lane;
    uint8_t bit;

    if (code == 0x76u) {
        if (e->pressed) {
            if (!s->esc_down) {
                s->esc_down = 1;
                return 2;
            }
            return 0;
        }
        s->esc_down = 0;
        return 0;
    }
    if (code == 0x2du) {
        if (e->pressed) {
            if (!s->r_down) {
                s->r_down = 1;
                s->peak = (uint8_t)keys_pop(s->down);
                s->seen = 0;
                s->head = 0;
                s->filled = 0;
                s->overflow = 0;
                return 1;
            }
            return 0;
        }
        s->r_down = 0;
        return 0;
    }

    lane = keys_lane(code);
    if (lane < 0) return 0;
    bit = (uint8_t)(1u << lane);
    if (!e->pressed) {
        s->down &= (uint8_t)~bit;
        return 0;
    }
    if (s->down & bit) return 0;            /* typematic repeat */

    s->down |= bit;
    s->ring[s->head] = e->ts;
    s->head = (uint8_t)((s->head + 1u) & 31u);
    if (s->filled < 32u) s->filled++;
    else s->overflow = 1;
    {
        int n = keys_pop(s->down);
        if (n > (int)s->peak) s->peak = (uint8_t)n;
    }
    s->seen |= 1u << s->down;
    return 0;
}

unsigned keys_recent(const KeysState *s, uint32_t now)
{
    unsigned n = 0;
    unsigned i;
    for (i = 0; i < s->filled; i++) {
        uint32_t ts = s->ring[(s->head + 31u - i) & 31u];
        if (now - ts < 1000u) n++;
    }
    return n;
}

static void keys_clear_line(int row)
{
    int i;
    term_set_cursor(row, 0);
    for (i = 0; i < 68; i++) term_putc(' ');
}

static void keys_draw(const KeysState *s, uint32_t now)
{
    static const char names[5] = {'D', 'F', 'G', 'H', 'J'};
    int i;
    unsigned recent = keys_recent(s, now);
    char c;
    int col;

    keys_clear_line(0);
    term_set_cursor(0, 0);
    term_puts("KEY TEST   D F G H J   R reset   ESC exit");

    keys_clear_line(2);
    term_set_cursor(2, 0);
    term_puts("CURRENT: ");
    for (i = 0; i < 5; i++) {
        c = (s->down & (1u << i)) ? names[i] : '_';
        term_putc('[');
        term_putc(c);
        term_putc(']');
    }
    term_printf("  DOWN %d", keys_pop(s->down));

    keys_clear_line(3);
    term_set_cursor(3, 0);
    term_printf("PEAK: %d   1S PRESSES: %u", (int)s->peak, recent);

    keys_clear_line(4);
    term_set_cursor(4, 0);
    if (recent == 32 && s->overflow) term_puts("RECENT: 32+  (ring full)");
    else term_printf("RECENT: %u/32", recent);

    keys_clear_line(6);
    term_set_cursor(6, 0);
    term_puts("SEEN COMBOS (5-bit masks):");

    keys_clear_line(7);
    keys_clear_line(8);
    col = 0;
    for (i = 0; i < 32; i++) {
        if (s->seen & (1u << i)) {
            int row = (col < 68) ? 7 : 8;
            if (col == 0 || col >= 68) term_set_cursor(row, col < 68 ? col : col - 68);
            term_printf("%x ", (unsigned)i);
            col += (i >= 16) ? 3 : 2;
        }
    }

    keys_clear_line(10);
    term_set_cursor(10, 0);
    term_puts("Release all keys before exiting.");
}

void keys_run(void)
{
    KeysState s;
    KbdEvent e;
    int leave = 0;
    int force = 1;
    uint32_t last = 0;

    keys_init(&s);
    kbd_flush();
    term_clear();
    while (!leave) {
        while (kbd_event_poll(&e)) {
            int act = keys_update(&s, &e);
            if (act == 2) { leave = 1; break; }
            if (act == 1) force = 1;
        }
        if (leave) break;
        {
            uint32_t now = time_ms();
            if (force || (int32_t)(now - last) >= 50) {
                keys_draw(&s, now);
                last = now;
                force = 0;
            }
        }
        delay_ms(2);
    }
    kbd_flush();
    term_clear();
}

/* ---------------- C: terminal tap calibration ---------------- */
static void cal_sort(int16_t *a, int n)
{
    int i, j, v;
    for (i = 1; i < n; i++) {
        v = a[i];
        j = i - 1;
        while (j >= 0 && a[j] > v) { a[j + 1] = a[j]; j--; }
        a[j + 1] = (int16_t)v;
    }
}

static int cal_median(int16_t *a, int n)
{
    cal_sort(a, n);
    if (n & 1) return a[n / 2];
    return ((int)a[n / 2 - 1] + (int)a[n / 2]) / 2;
}

static int cal_abs(int v) { return v < 0 ? -v : v; }
static int cal_round5(int v)
{
    int s = v < 0 ? -1 : 1, m = v * s;
    return s * ((m + 2) / 5 * 5);
}

static int cal_compute(const int16_t *samples, int n, int *median_out,
                       int *mad_out, int *suggest_out)
{
    int16_t dev[16];
    int j, m, s;
    if (n <= 0) return 0;
    for (j = 0; j < n; j++) dev[j] = samples[j];
    m = cal_median(dev, n);
    for (j = 0; j < n; j++) dev[j] = (int16_t)cal_abs(samples[j] - m);
    s = cal_median(dev, n);
    *median_out = m;
    *mad_out = s;
    if (n < 12 || s > 30 || cal_abs(m) > 200) return 0;
    *suggest_out = cal_round5(m);
    if (*suggest_out < -200) *suggest_out = -200;
    if (*suggest_out > 200) *suggest_out = 200;
    return 1;
}

static void cal_line(int row, const char *s)
{
    int col = 0;
    term_set_cursor(row, 0);
    while (s[col] && col < 68) { term_putc(s[col]); col++; }
    while (col < 68) { term_putc(' '); col++; }
}

void cal_run(void)
{
    int16_t samples[16];
    uint8_t got[16];
    int n = 0, down_f = 0, finished = 0, valid = 0, suggest = 0, mad = 0, med = 0;
    uint32_t t0, state, last_ui = 0;
    int i;
    KbdEvent e;
    char line[72];

    kbd_flush();
    term_clear();
    cal_line(0, "CALIBRATION  F on each beat after 4-click lead-in");
    cal_line(1, "ENTER accept  ESC cancel  R retest");
    REG32(CAL_CTRL) = 1u;
    t0 = REG32(CAL_T0);
    state = REG32(CAL_STATE);
    if (state & 4u) {
        cal_line(4, "REJECTED: stop music and return to terminal");
        term_set_cursor(6, 0);
        term_puts("Press ESC...\n");
        for (;;) {
            if (kbd_event_poll(&e) && e.code == SC_ESC && e.pressed) break;
            delay_ms(10);
        }
        term_clear();
        return;
    }
    for (i = 0; i < 16; i++) { samples[i] = 0; got[i] = 0; }
    for (;;) {
        while (kbd_event_poll(&e)) {
            if (e.code == SC_F) {
                if (!e.pressed) down_f = 0;
                else if (!down_f) {
                    int best = -1, bestd = 1000, k;
                    down_f = 1;
                    for (k = 4; k < 20; k++) {
                        int d = (int32_t)(e.ts - (t0 + 625u * (uint32_t)k));
                        if (cal_abs(d) <= 240 && cal_abs(d) < bestd && !got[k - 4]) {
                            bestd = cal_abs(d); best = k;
                        }
                    }
                    if (best >= 0) {
                        got[best - 4] = 1;
                        samples[best - 4] = (int16_t)(int32_t)(e.ts - (t0 + 625u * (uint32_t)best));
                        n++;
                    }
                }
            } else if (e.code == SC_ESC && e.pressed) {
                REG32(CAL_CTRL) = 2u;
                term_clear();
                return;
            } else if (e.code == SC_R && e.pressed) {
                REG32(CAL_CTRL) = 2u;
                for (i = 0; i < 16; i++) { samples[i] = 0; got[i] = 0; }
                n = 0; down_f = 0; finished = 0; valid = 0;
                REG32(CAL_CTRL) = 1u;
                t0 = REG32(CAL_T0);
                term_clear();
                cal_line(0, "CALIBRATION  F on each beat after 4-click lead-in");
                cal_line(1, "ENTER accept  ESC cancel  R retest");
            } else if (e.code == SC_ENTER && e.pressed && finished && valid) {
                game_offset_set(suggest);
                term_clear();
                term_printf("OFFSET SET TO %d MS\n", suggest);
                delay_ms(700);
                return;
            }
        }
        state = REG32(CAL_STATE);
        if (!finished && ((state & 2u) || (int32_t)(time_ms() - (t0 + 19u * 625u + 250u)) >= 0)) {
            int m, s;
            finished = 1;
            valid = cal_compute(samples, n, &med, &mad, &suggest);
        }
        {
            uint32_t now = time_ms();
            if (now - last_ui >= 100u) {
                last_ui = now;
                sprintf(line, "CAL  beats sent %u/20   samples %d/16",
                        (unsigned)((state >> 8) & 0xFFu), n);
                cal_line(4, line);
                if (finished) {
                    if (valid) {
                        sprintf(line, "MEDIAN %d MS   MAD %d MS   SUGGEST %d MS", med, mad, suggest);
                        cal_line(6, line);
                        cal_line(8, "ENTER apply offset   R retest   ESC cancel");
                    } else {
                        sprintf(line, "SAMPLES %d/16   MAD %d MS   NOT ENOUGH / UNSTABLE", n, mad);
                        cal_line(6, line);
                        cal_line(8, "R retest   ESC cancel");
                    }
                } else {
                    cal_line(6, "Listening... press F once per beat");
                    cal_line(8, "");
                }
            }
        }
        delay_ms(1);
    }
}

void ext_run(void)
{
    uint32_t sw = REG32(IO_SW);
    if (!(sw & 0x2000u)) {
        term_puts("  ext: SW13=0 (diagnostics disabled)\n");
        return;
    }
    term_printf("  ext: SW13=1 SW12=%u SW11=%u SW10=%u\n",
                (sw >> 12) & 1u, (sw >> 11) & 1u, (sw >> 10) & 1u);
    term_printf("  cal_state=0x%x cal_t0=%u mtime=%u\n",
                REG32(CAL_STATE), REG32(CAL_T0),
                REG32(TIMER_MS));
    term_printf("  motion=0x%x\n", REG32(MOTION));
}
