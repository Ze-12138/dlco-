#include "sys.h"

/* ------------------------------------------------------------------ */
/* small libc                                                          */
/* ------------------------------------------------------------------ */
void *memcpy(void *dst, const void *src, size_t n)
{
    uint8_t *d = (uint8_t *)dst;
    const uint8_t *s = (const uint8_t *)src;
    while (n--) *d++ = *s++;
    return dst;
}

void *memset(void *dst, int c, size_t n)
{
    uint8_t *d = (uint8_t *)dst;
    while (n--) *d++ = (uint8_t)c;
    return dst;
}

void *memmove(void *dst, const void *src, size_t n)
{
    uint8_t *d = (uint8_t *)dst;
    const uint8_t *s = (const uint8_t *)src;
    if (d < s) {
        while (n--) *d++ = *s++;
    } else if (d > s) {
        d += n;
        s += n;
        while (n--) *--d = *--s;
    }
    return dst;
}

int memcmp(const void *a, const void *b, size_t n)
{
    const uint8_t *x = (const uint8_t *)a;
    const uint8_t *y = (const uint8_t *)b;
    while (n--) {
        if (*x != *y) return (int)*x - (int)*y;
        x++; y++;
    }
    return 0;
}

size_t strlen(const char *s)
{
    size_t n = 0;
    while (s[n]) n++;
    return n;
}

int strcmp(const char *a, const char *b)
{
    while (*a && *a == *b) { a++; b++; }
    return (int)(uint8_t)*a - (int)(uint8_t)*b;
}

int strncmp(const char *a, const char *b, size_t n)
{
    while (n && *a && *a == *b) { a++; b++; n--; }
    if (!n) return 0;
    return (int)(uint8_t)*a - (int)(uint8_t)*b;
}

char *strcpy(char *d, const char *s)
{
    char *r = d;
    while ((*d++ = *s++) != 0) { }
    return r;
}

int atoi(const char *s)
{
    int sign = 1;
    int v = 0;
    while (*s == ' ' || *s == '\t') s++;
    if (*s == '-') { sign = -1; s++; }
    else if (*s == '+') s++;
    while (*s >= '0' && *s <= '9') {
        v = v * 10 + (*s - '0');
        s++;
    }
    return sign * v;
}

/* ------------------------------------------------------------------ */
/* timer                                                               */
/* ------------------------------------------------------------------ */
uint32_t time_ms(void)
{
    return REG32(TIMER_MS);
}

void delay_ms(uint32_t ms)
{
    uint32_t t0 = time_ms();
    while ((time_ms() - t0) < ms) { }
}

/* ------------------------------------------------------------------ */
/* keyboard                                                            */
/* ------------------------------------------------------------------ */
static int shift_down;
static int caps_lock;
static uint32_t last_ts;

/* raw scancode -> ASCII (set-2 normal keys) */
static const char keymap[128] = {
    /* 00 */ 0,   0,   0,   0,   0,   0,   0,   0,
    /* 08 */ 0,   0,   0,   0,   0, '`', 0,   0,
    /* 10 */ 0,   0,   0,   0,   0, 'q', '1', 0,
    /* 18 */ 0,   0,   'z', 's', 'a', 'w', '2', 0,
    /* 20 */ 0,   'c', 'x', 'd', 'e', '4', '3', 0,
    /* 28 */ 0,   ' ', 'v', 'f', 't', 'r', '5', 0,
    /* 30 */ 0,   'n', 'b', 'h', 'g', 'y', '6', 0,
    /* 38 */ 0,   0,   'm', 'j', 'u', '7', '8', 0,
    /* 40 */ 0,   ',', 'k', 'i', 'o', '0', '9', 0,
    /* 48 */ 0,   '.', '/', 'l', ';', 'p', '-', 0,
    /* 50 */ 0,   0,   '\'', 0,   '[', '=', 0,   0,
    /* 58 */ 0,   0,   '\n', ']', 0,   '\\', 0,  0,
    /* 60 */ 0,   0,   0,   0,   0,   0,   0,   0,
    /* 68 */ 0,   0,   0,   0,   0,   0,   0,   0,
    /* 70 */ 0,   0,   0,   0,   0,   0,   0,   0,
    /* 78 */ 0,   0,   0,   0,   0,   0,   0,   0
};

static const char keymap_shift[128] = {
    /* 00 */ 0,   0,   0,   0,   0,   0,   0,   0,
    /* 08 */ 0,   0,   0,   0,   0, '~', 0,   0,
    /* 10 */ 0,   0,   0,   0,   0, 'Q', '!', 0,
    /* 18 */ 0,   0,   'Z', 'S', 'A', 'W', '@', 0,
    /* 20 */ 0,   'C', 'X', 'D', 'E', '$', '#', 0,
    /* 28 */ 0,   ' ', 'V', 'F', 'T', 'R', '%', 0,
    /* 30 */ 0,   'N', 'B', 'H', 'G', 'Y', '^', 0,
    /* 38 */ 0,   0,   'M', 'J', 'U', '&', '*', 0,
    /* 40 */ 0,   '<', 'K', 'I', 'O', ')', '(', 0,
    /* 48 */ 0,   '>', '?', 'L', ':', 'P', '_', 0,
    /* 50 */ 0,   0,   '"', 0,   '{', '+', 0,   0,
    /* 58 */ 0,   0,   '\n', '}', 0,   '|', 0,   0,
    /* 60 */ 0,   0,   0,   0,   0,   0,   0,   0,
    /* 68 */ 0,   0,   0,   0,   0,   0,   0,   0,
    /* 70 */ 0,   0,   0,   0,   0,   0,   0,   0,
    /* 78 */ 0,   0,   0,   0,   0,   0,   0,   0
};

int kbd_event_poll(KbdEvent *e)
{
    static int e0_prefix;
    static int break_next;
    uint32_t st;
    uint8_t code;
    uint32_t ts;

    if (!e) return 0;
    for (;;) {
        st = REG32(KBD_STATUS);
        if ((st & 0x7Fu) == 0) return 0;
        code = (uint8_t)REG32(KBD_CODE);
        ts = REG32(KBD_TS);
        REG32(KBD_POP) = 1;
        if (code == 0xE0) { e0_prefix = 1; continue; }
        if (code == 0xF0) { break_next = 1; continue; }
        last_ts = ts;
        e->code = (e0_prefix ? 0x100u : 0u) | code;
        e->pressed = !break_next;
        e->ts = ts;
        e0_prefix = break_next = 0;
        return 1;
    }
}

void kbd_flush(void)
{
    KbdEvent e;
    while (kbd_event_poll(&e)) { }
}

int kbd_poll(void)
{
    KbdEvent e;
    int k;

    while (kbd_event_poll(&e)) {
        /* shift press/release */
        if (e.code == 0x12 || e.code == 0x59) {
            shift_down = e.pressed;
            continue;
        }
        /* caps lock */
        if (e.code == 0x58) {
            if (e.pressed) caps_lock = !caps_lock;
            continue;
        }
        if (!e.pressed) continue;

        if (e.code & 0x100u) {
            switch (e.code & 0xFFu) {
            case 0x75: return KEY_UP;
            case 0x72: return KEY_DOWN;
            case 0x6B: return KEY_LEFT;
            case 0x74: return KEY_RIGHT;
            default:   continue;
            }
        }

        switch (e.code) {
        case 0x76: return KEY_ESC;
        case 0x5A: return KEY_ENTER;
        case 0x66: return KEY_BACKSPACE;
        case 0x0D: return KEY_TAB;
        default: break;
        }

        k = (int)e.code;
        if (k < 0 || k > 127) continue;
        if (shift_down) {
            if (keymap_shift[k]) return (int)(uint8_t)keymap_shift[k];
            if (keymap[k] >= 'a' && keymap[k] <= 'z') return keymap[k] - 'a' + 'A';
            return (int)(uint8_t)keymap[k];
        }
        if (caps_lock && keymap[k] >= 'a' && keymap[k] <= 'z')
            return keymap[k] - 'a' + 'A';
        if (keymap[k]) return (int)(uint8_t)keymap[k];
    }
    return 0;
}

int kbd_read(void)
{
    int k;
    while ((k = kbd_poll()) == 0) { }
    return k;
}

uint32_t kbd_last_ts(void)
{
    return last_ts;
}

/* ------------------------------------------------------------------ */
/* terminal                                                            */
/* ------------------------------------------------------------------ */
static int term_row;
static int term_col;

static uint8_t text_shadow[TEXT_SIZE];
static inline volatile uint8_t *text_mem(void)
{
    return (volatile uint8_t *)TEXT_BASE;
}

void term_set_cursor(int row, int col)
{
    if (row < 0) row = 0;
    if (row >= TEXT_ROWS) row = TEXT_ROWS - 1;
    if (col < 0) col = 0;
    if (col >= TEXT_COLS) col = TEXT_COLS - 1;
    term_row = row;
    term_col = col;
    REG32(VGA_CURSOR) = (uint32_t)((row << 7) | col);
}

static void term_scroll(void)
{
    volatile uint8_t *t = text_mem();
    for (int i=0; i<TEXT_SIZE-TEXT_COLS; ++i)
        t[i] = text_shadow[i] = text_shadow[i+TEXT_COLS];
    memset(text_shadow+TEXT_SIZE-TEXT_COLS, ' ', TEXT_COLS);
    memset((void *)(t + TEXT_COLS * (TEXT_ROWS - 1)), ' ', TEXT_COLS);
}

void term_clear(void)
{
    memset(text_shadow, ' ', TEXT_SIZE);
    memset((void *)text_mem(), ' ', TEXT_SIZE);
    term_row = 0;
    term_col = 0;
    term_set_cursor(0, 0);
}

void term_putc(char c)
{
    volatile uint8_t *t = text_mem();

    if (c == '\n') {
        term_col = 0;
        term_row++;
        if (term_row >= TEXT_ROWS) {
            term_scroll();
            term_row = TEXT_ROWS - 1;
        }
    }
    else if (c == '\r') {
        term_col = 0;
    }
    else if (c == '\b') {
        if (term_col > 0) {
            term_col--;
        }
        else if (term_row > 0) {
            term_row--;
            term_col = TEXT_COLS - 1;
        }
        else {
            term_set_cursor(term_row, term_col);
            return;
        }
        t[term_row * TEXT_COLS + term_col] = text_shadow[term_row * TEXT_COLS + term_col] = ' ';
    }
    else {
        t[term_row * TEXT_COLS + term_col] = text_shadow[term_row * TEXT_COLS + term_col] = (uint8_t)c;
        term_col++;
        if (term_col >= TEXT_COLS) {
            term_col = 0;
            term_row++;
            if (term_row >= TEXT_ROWS) {
                term_scroll();
                term_row = TEXT_ROWS - 1;
            }
        }
    }
    term_set_cursor(term_row, term_col);
    REG32(IO_SIMCHAR) = (uint32_t)(uint8_t)c;
}

void term_puts(const char *s)
{
    while (*s) term_putc(*s++);
}

static void utoa(unsigned int v, char *buf, int base)
{
    char tmp[33];
    int n = 0;
    if (v == 0) {
        buf[0] = '0';
        buf[1] = 0;
        return;
    }
    while (v) {
        int d = (int)(v % (unsigned int)base);
        tmp[n++] = (char)(d < 10 ? '0' + d : 'a' + d - 10);
        v /= (unsigned int)base;
    }
    for (int i = 0; i < n; i++) buf[i] = tmp[n - 1 - i];
    buf[n] = 0;
}

int vsnprintf(char *out, int cap, const char *fmt, va_list ap)
{
    int n = 0;
    char num[40];

    while (*fmt) {
        if (*fmt != '%') {
            if (n + 1 < cap) out[n] = *fmt;
            n++;
            fmt++;
            continue;
        }
        fmt++;
        if (*fmt == '%') {
            if (n + 1 < cap) out[n] = '%';
            n++; fmt++;
            continue;
        }

        int zero = 0;
        int width = 0;
        if (*fmt == '0') { zero = 1; fmt++; }
        while (*fmt >= '0' && *fmt <= '9') {
            width = width * 10 + (*fmt - '0');
            fmt++;
        }

        char spec = *fmt ? *fmt++ : 0;
        int neg = 0;
        unsigned int uv = 0;
        int is_num = 0;

        if (spec == 'd' || spec == 'i') {
            int v = va_arg(ap, int);
            if (v < 0) { neg = 1; uv = 0u-(unsigned int)v; }
            else       { uv = (unsigned int)v; }
            utoa(uv, num, 10);
            is_num = 1;
        }
        else if (spec == 'u') {
            uv = va_arg(ap, unsigned int);
            utoa(uv, num, 10);
            is_num = 1;
        }
        else if (spec == 'x' || spec == 'X') {
            uv = va_arg(ap, unsigned int);
            utoa(uv, num, 16);
            is_num = 1;
            if (spec == 'X') {
                for (char *p = num; *p; p++) {
                    if (*p >= 'a' && *p <= 'f') *p = (char)(*p - 'a' + 'A');
                }
            }
        }
        else if (spec == 's') {
            const char *s = va_arg(ap, const char *);
            if (!s) s = "(null)";
            while (*s) {
                if (n + 1 < cap) out[n] = *s;
                n++; s++;
            }
            continue;
        }
        else if (spec == 'c') {
            char c = (char)va_arg(ap, int);
            if (n + 1 < cap) out[n] = c;
            n++;
            continue;
        }
        else {
            if (n + 1 < cap) out[n] = spec;
            n++;
            continue;
        }

        int len = (int)strlen(num);
        int total = len + neg;
        if (is_num && total < width) {
            int pad = width - total;
            for (int i = 0; i < pad; i++) {
                if (n + 1 < cap) out[n] = zero ? '0' : ' ';
                n++;
            }
        }
        if (neg) {
            if (n + 1 < cap) out[n] = '-';
            n++;
        }
        for (int i = 0; i < len; i++) {
            if (n + 1 < cap) out[n] = num[i];
            n++;
        }
    }
    if (cap > 0) out[n < cap ? n : cap - 1] = 0;
    return n;
}

void term_printf(const char *fmt, ...)
{
    char buf[256];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, (int)sizeof(buf), fmt, ap);
    va_end(ap);
    term_puts(buf);
}

int snprintf(char *buf, int cap, const char *fmt, ...)
{
    va_list ap;
    int n;
    va_start(ap, fmt);
    n = vsnprintf(buf, cap, fmt, ap);
    va_end(ap);
    return n;
}

int sprintf(char *buf, const char *fmt, ...)
{
    va_list ap;
    int n;
    va_start(ap, fmt);
    n = vsnprintf(buf, 1024, fmt, ap);
    va_end(ap);
    return n;
}

int term_getline(char *buf, int maxlen)
{
    int len = 0;
    int k;

    while (1) {
        k = kbd_read();
        if (k == KEY_ENTER || k == '\n' || k == '\r') {
            term_putc('\n');
            buf[len] = 0;
            return len;
        }
        if (k == KEY_BACKSPACE || k == 0x08) {
            if (len > 0) {
                len--;
                term_putc('\b');
            }
            continue;
        }
        if (k == KEY_ESC) {
            len = 0;
            term_putc('\n');
            continue;
        }
        if (k >= 32 && k < 127 && len < maxlen - 1) {
            buf[len++] = (char)k;
            term_putc((char)k);
        }
    }
}

void term_init(void)
{
    term_clear();
#ifdef HARDWARE_M
    term_puts("  RV32IM System-on-Chip  |  Lab 12 Final Project\n");
#else
    term_puts("  RV32I System-on-Chip  |  Lab 12 Final Project\n");
#endif
    term_puts("  ------------------------------------------------\n");
    term_puts("  Type 'help' for commands, 'game' to play.\n\n");
}
