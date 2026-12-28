#ifndef LAB12_SYS_H
#define LAB12_SYS_H

#include <stdint.h>
#include <stddef.h>
#include <stdarg.h>

#ifdef HOST_TEST
uint32_t *host_mmio_ptr(uint32_t a);
#define REG32(a) (*host_mmio_ptr((uint32_t)(a)))
#define REG8(a)  (*((volatile uint8_t *)host_mmio_ptr((uint32_t)(a))))
#else
#define REG32(a) (*(volatile uint32_t *)(a))
#define REG8(a)  (*(volatile uint8_t  *)(a))
#endif

/* text layer */
#define TEXT_BASE       0x00200000u
#define TEXT_COLS       70
#define TEXT_ROWS       30
#define TEXT_SIZE       (TEXT_COLS * TEXT_ROWS)

/* text / display control */
#define VGA_CTRL        0x00210000u
#define VGA_CURSOR      (VGA_CTRL + 0x0)
#define VGA_MODE        (VGA_CTRL + 0x4)

/* keyboard */
#define KBD_BASE        0x00300000u
#define KBD_STATUS      (KBD_BASE + 0x0)
#define KBD_CODE        (KBD_BASE + 0x4)
#define KBD_TS          (KBD_BASE + 0x8)
#define KBD_POP         (KBD_BASE + 0xC)

/* timer */
#define TIMER_MS        0x00310000u
#define TIMER_CYCLES    0x00310004u

/* audio */
#define AUD_CTRL        0x00330000u
#define AUD_LOOP        (AUD_CTRL + 0x4)
#define AUD_SONG_MS     (AUD_CTRL + 0x8)
#define AUD_STEP        (AUD_CTRL + 0xC)
#define AUD_RUN         (AUD_CTRL + 0x10)
#define AUD_PAUSE       (AUD_CTRL + 0x18)
#define AUD_PAT(ch)     (AUD_CTRL + 0x1000u * ((ch) + 1u))

/* graphics */
#define GFX_CTRL        0x00350000u
#define GFX_STATUS      (GFX_CTRL + 0x4)
#define GFX_FRAME       (GFX_CTRL + 0xC)
#define AXI_BASE        0x00A00000u

/* board extensions (Encore) */
#define EXT_BASE        0x00380000u
#define HIT_DELTA       (EXT_BASE + 0x00u)
#define CAL_CTRL        (EXT_BASE + 0x04u)
#define CAL_STATE       (EXT_BASE + 0x08u)
#define CAL_T0          (EXT_BASE + 0x0Cu)
#define MOTION          (EXT_BASE + 0x10u)

/* board I/O */
#define IO_SW           0x00F00000u
#define IO_DEBUG        0x00F00004u
#define IO_BTN          0x00F00008u
#define IO_SIMCHAR      0x00F0000Cu

/* special keys returned by kbd_read() */
#define KEY_UP          0x100
#define KEY_DOWN        0x101
#define KEY_LEFT        0x102
#define KEY_RIGHT       0x103
#define KEY_ESC         0x104
#define KEY_ENTER       0x105
#define KEY_BACKSPACE   0x106
#define KEY_TAB         0x107
#define KEY_NONE        0

/* terminal */
void term_init(void);
void term_clear(void);
void term_putc(char c);
void term_puts(const char *s);
void term_printf(const char *fmt, ...);
void term_set_cursor(int row, int col);
int  term_getline(char *buf, int maxlen);

/* keyboard ---------------------------------------------------------- */
/* raw set-2 scancodes used by the game; E0-prefixed keys have bit 8 set */
#define SC_D        0x23
#define SC_F        0x2B
#define SC_G        0x34
#define SC_H        0x33
#define SC_J        0x3B
#define SC_E        0x24
#define SC_R        0x2D
#define SC_T        0x2C
#define SC_Y        0x35
#define SC_I        0x43
#define SC_LEFT     0x16B
#define SC_RIGHT    0x174
#define SC_UP       0x175
#define SC_DOWN     0x172
#define SC_ENTER    0x5A
#define SC_ESC      0x76

typedef struct {
    uint16_t code;              /* raw scancode, 0x100|code for E0 */
    uint8_t  pressed;           /* 1 = make, 0 = break */
    uint32_t ts;                /* 1 kHz timestamp */
} KbdEvent;

int  kbd_event_poll(KbdEvent *e); /* 1 if event, 0 if empty */
void kbd_flush(void);             /* drain pending events */
int  kbd_poll(void);              /* ASCII/terminal key, 0 if none */
int  kbd_read(void);              /* blocking */
uint32_t kbd_last_ts(void);

/* timer / misc */
uint32_t time_ms(void);
void delay_ms(uint32_t ms);

/* graphics */
void gfx_init(void);
void gfx_set_mode(int graphics);
int  game_offset_get(void);
void game_offset_set(int value);
/* libc-ish */
void *memcpy(void *dst, const void *src, size_t n);
void *memset(void *dst, int c, size_t n);
void *memmove(void *dst, const void *src, size_t n);
int   memcmp(const void *a, const void *b, size_t n);
size_t strlen(const char *s);
int   strcmp(const char *a, const char *b);
int   strncmp(const char *a, const char *b, size_t n);
char *strcpy(char *d, const char *s);
int   atoi(const char *s);
#ifdef HOST_TEST
#include <stdio.h>
#else
int   sprintf(char *buf, const char *fmt, ...);
#endif
#ifndef HOST_TEST
int   vsnprintf(char *buf, int cap, const char *fmt, va_list ap);
int   snprintf(char *buf, int cap, const char *fmt, ...);
#endif

#endif
