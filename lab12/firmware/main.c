#include "sys.h"

extern void game_run(void);
void axi_test(void);
void ddr_test(void);
void review_show(int age);
extern void music_test(void);
extern void csr_test(void);
extern void csr_probe(void);
extern void game_preview(void);
extern void scene_bench(void);
extern void keys_run(void);
extern void cal_run(void);
extern void ext_run(void);
extern const char *calculate(const char *,int *);

static char *skip_spaces(char *s)
{
    while (*s == ' ' || *s == '\t') s++;
    return s;
}

static void trim_tail(char *s)
{
    int n = (int)strlen(s);
    while (n > 0 && (s[n - 1] == ' ' || s[n - 1] == '\t' || s[n - 1] == '\r')) {
        s[--n] = 0;
    }
}

static void cmd_help(void)
{
    term_puts("  hello        - print Hello World!\n");
    term_puts("  time         - show the system time\n");
    term_puts("  fib <n>      - compute Fibonacci(n)\n");
    term_puts("  (9+6*6)-3    - integer math, or calc <expression>\n");
    term_puts("  bench        - time three game scenes in CPU cycles\n");
    term_puts("  game         - play the rhythm game\n");
    term_puts("  demo         - autoplay the song\n");
    term_puts("  music        - play the demo song\n");
    term_puts("  csrtest      - timer interrupt / CSR test\n");
    term_puts("  axitest      - AXI4-Lite register test\n");
    term_puts("  ddrtest      - shared DDR2 write/read test\n");
    term_puts("  review [n]   - manual run by key (1 = latest)\n");
    term_puts("  keys         - keyboard capability test\n");
    term_puts("  cal          - tap calibration (F on 16 beats)\n");
    term_puts("  ext          - Encore diagnostic (SW13 required)\n");
    term_puts("  clear        - clear the screen\n");
    term_puts("  help         - this help\n");
    term_puts("  Unknown commands print 'Unknown Command'.\n");
}

static void cmd_time(void)
{
    uint32_t ms = time_ms();
    uint32_t total = ms / 1000u;
    uint32_t h = total / 3600u;
    uint32_t m = (total / 60u) % 60u;
    uint32_t s = total % 60u;
    term_printf("  The time is %02u:%02u:%02u\n", h, m, s);
}

static void cmd_fib(const char *arg)
{
    int n = atoi(arg);
    uint32_t a = 0, b = 1;
    if (n < 0) {
        term_puts("  fib: n must be >= 0\n");
        return;
    }
    if (n > 46) {
        term_puts("  fib: n too large (max 46 for 32-bit)\n");
        return;
    }
    for (int i = 0; i < n; i++) {
        uint32_t t = a + b;
        a = b;
        b = t;
    }
    term_printf("  fib(%d) = %u\n", n, a);
}

void main(void)
{
    char line[80];

    term_init();
    gfx_init(); game_run(); term_init();

    while (1) {
        term_puts("> ");
        term_getline(line, (int)sizeof(line));
        trim_tail(line);
        char *cmd = skip_spaces(line);
        if (*cmd == 0) continue;

        if (strcmp(cmd, "hello") == 0) {
            term_puts("  Hello World!\n");
        }
        else if (strcmp(cmd, "time") == 0) {
            cmd_time();
        }
        else if (strncmp(cmd, "fib", 3) == 0 && (cmd[3] == ' ' || cmd[3] == 0)) {
            cmd_fib(skip_spaces(cmd + 3));
        }
        else if (strcmp(cmd, "bench") == 0) {
            scene_bench();
        }
        else if ((*cmd>='0' && *cmd<='9') || *cmd=='(' || *cmd=='-' || *cmd=='+' ||
                 (strncmp(cmd,"calc",4)==0 && (cmd[4]==' ' || !cmd[4]))) {
            int answer;
            const char *error=calculate(*cmd=='c' ? cmd+4 : cmd,&answer);
            if(error) term_printf("  calc: %s\n",error);
            else term_printf("  = %d\n",answer);
        }
        else if (strcmp(cmd, "game") == 0) {
            term_puts("  Loading rhythm game...\n");
            game_run();
            term_init();
        }
        else if (strcmp(cmd, "keys") == 0) {
            keys_run();
        }
    else if (strcmp(cmd, "cal") == 0) {
        cal_run();
    }
    else if (strcmp(cmd, "ext") == 0) {
        ext_run();
    }
        else if (strcmp(cmd, "music") == 0) {
            music_test();
        }
        else if (strcmp(cmd, "csrprobe") == 0) {
            csr_probe();
        }
        else if (strcmp(cmd, "csrtest") == 0) {
            csr_test();
        }
        else if (strcmp(cmd,"ddrtest")==0) ddr_test();
        else if (strncmp(cmd,"review",6)==0 && (cmd[6]==0 || cmd[6]==' ')) {
            char *arg=skip_spaces(cmd+6);
            review_show(!*arg ? 1 : arg[0]>='1' && arg[0]<='8' && !arg[1] ? arg[0]-'0' : 0);
        }
        else if (strcmp(cmd, "axitest") == 0) {
            axi_test();
        }
        else if (strcmp(cmd, "demo") == 0) {
            term_puts("  Drawing preview...\n");
            game_preview();
            gfx_set_mode(0);
            term_init();
        }
        else if (strcmp(cmd, "clear") == 0) {
            term_clear();
        }
        else if (strcmp(cmd, "help") == 0) {
            cmd_help();
        }
        else {
            term_puts("  Unknown Command\n");
        }
    }
}
