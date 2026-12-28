/* Host-side harness for game.c: same C, MMIO backed by memory.
 * Emulates a perfect 5-lane performance, including the two-key
 * slide/flick gestures, to validate judging, combo and scoring. */
#define HOST_TEST
#include "game.c"
#include <assert.h>
#include "song_data.h"
#include <stdio.h>
#include <stdlib.h>


void game_run(void);
void game_preview(void);

static uint32_t mem[1u << 22];
uint32_t *host_mmio_ptr(uint32_t a) { return &mem[(a & 0x00FFFFFCu) >> 2]; }

typedef struct { uint32_t ts; uint16_t code; uint8_t pressed; } Ev;
#define EV_MAX (4 * CHART_N + 16)
static Ev ev[EV_MAX];
static int ev_count;

static void add_ev(uint32_t ts, uint16_t code, uint8_t pressed)
{
    int i;
    if (ev_count >= EV_MAX) return;
    if (ts > 0x7FFFFFFFu) ts = 0;
    i = ev_count++;
    while (i > 0 && ev[i - 1].ts > ts) { ev[i] = ev[i - 1]; i--; }
    ev[i].ts = ts; ev[i].code = code; ev[i].pressed = pressed;
}

static const uint16_t lane_code[5]  = { SC_D, SC_F, SC_G, SC_H, SC_J };
static const uint16_t upper_code[5] = { SC_E, SC_R, SC_T, SC_Y, SC_I };
static const uint16_t arrow_code[4] = { SC_LEFT, SC_RIGHT, SC_UP, SC_DOWN };

static void build_events(void)
{
    int i;
    for (i = 0; i < CHART_N; i++) {
        uint32_t t = chart_time[i];
        uint32_t d = chart_aux[i];
        int lane = chart_lane[i];
        int typ = kinds[i];
        if(typ==SKIP || i<(int)begin_note || i>=(int)end_note) continue;
        assert(lane < 5);
        uint16_t k = lane_code[lane];
        switch (typ) {
        case 0: /* tap */
            add_ev(t, k, 1); add_ev(t + 30, k, 0);
            break;
        case 1: /* hold */
            add_ev(t, k, 1); add_ev(t + d + 40, k, 0);
            break;
        case 2: /* drag */
            add_ev(t > 30 ? t - 30 : 0, k, 1);
            add_ev(t + 40, k, 0);
            break;
        case 3: /* flick: lane + arrow */
            add_ev(t, k, 1);
            add_ev(t + 30, arrow_code[d & 3], 1);
            add_ev(t + 60, k, 0);
            add_ev(t + 60, arrow_code[d & 3], 0);
            break;
        case 4: /* slide: lane + upper */
            add_ev(t, k, 1);
            add_ev(t + 30, upper_code[lane], 1);
            add_ev(t + 60, k, 0);
            add_ev(t + 60, upper_code[lane], 0);
            break;
        default:
            break;
        }
    }
    fprintf(stderr, "host: %d chart notes, %d key events\n", CHART_N, ev_count);
}

uint32_t time_ms(void) {return 0;}
int kbd_event_poll(KbdEvent *e) {(void)e; return 0;}
void kbd_flush(void) {}

static void dump(const char *file, int page, uint32_t t) {
    scene(page,t,0);
    FILE *fp=fopen(file,"w");
    assert(fp);
    for(int i=0;i<2048;i++) fprintf(fp,"%08x\n",MM(i));
    fclose(fp);
}

// Check the actual descriptor words emitted by the firmware, not a separate
// copy of the cue table. Freeze immediately before the first event in a chord.
static void check_surfaces(void) {
    reset_game();
    FILE *capture=fopen("arrivals.hex","w");
    assert(capture);
    int rising=0,total=0,mirrored_frames=0,min_gap=600,multi=0,groups=0;
    for(int i=0;i<CHART_N;) {
        unsigned t=chart_time[i];
        int end=i;
        while(end<CHART_N && chart_time[end]==t) end++;
        unsigned lanes=0;
        for(int j=i;j<end;j++) lanes|=1u<<chart_lane[j];
        unsigned chord=(lanes&(lanes-1))!=0;
        groups+=chord;
        first=i;
        scene(PLAY,t,0);
        for(int j=i;j<end;j++) {
            unsigned obj=MM(32+j-i),rev=chart_reverse[j];
            assert((obj>>31) && ((obj>>28)&1)==rev && ((obj>>20)&7)==chart_lane[j]);
            assert(((obj>>29)&1)==chord);
            multi+=chord;
            unsigned bank=16+5*rev+chart_lane[j];
            assert((obj&1023)==256+(MM(bank)&1023));
            assert(MM(bank)&1024);
            fprintf(capture,"%08x\n",chart_lane[j] | (rev<<3) | ((MM(bank)&1023)<<4) | (chord<<14));
            for(int w=0;w<64;w++) fprintf(capture,"%08x\n",MM(w));
            if(rev) {
                assert(chart_type[j]==DRAG && (MM(11)>>31));
                rising++;
            }
            total++;
        }
        scene(PLAY,t-500,0);
        for(int j=i;j<end;j++) {
            int side=chart_reverse[j],a=16+5*side+chart_lane[j];
            unsigned obj=MM(32+j-i);
            assert((obj>>31) && ((obj>>28)&1)==(unsigned)side);
            assert(((obj>>29)&1)==chord_head(j));
            assert((obj&1023)+70 < 256+(MM(a)&1023));
        }
        i=end;
    }
    first=CHART_N;
    for(int t=0;t<191000;t++) {
        scene(PLAY,t,0);
        if(!(MM(11)>>31)) continue;
        ++mirrored_frames;
        for(int l=0;l<5;l++) {
            int top=MM(16+l)&1023, bottom=599-(MM(21+l)&1023), seam=MM(11)&1023;
            assert(top+15<seam && bottom-15>seam && bottom<=599);
            if(bottom-top<min_gap) min_gap=bottom-top;
        }
    }
    assert(rising==59 && total==CHART_N);
    printf("CHORD PASS %d simultaneous groups, %d highlighted events, %d single events\n",groups,multi,total-multi);
    fclose(capture);
    printf("SURFACE PASS %d arrivals, %d rising, 191000 ms checked, %d dual ms, minimum center gap %d px\n",
            total,rising,mirrored_frames,min_gap);
}

int main(void) {
    build_events();
    check_surfaces();
    reset_game();
    dump("title.hex",TITLE,920);
    manual_play=1;
    int pos=0;
    for (uint32_t t=0;t<SONG_LEN_MS;t+=17) {
        while (pos<ev_count && ev[pos].ts<=t) {
            Ev a=ev[pos++];
            KbdEvent e={a.code,a.pressed,a.ts};
            key_event(e);
        }
        advance(t,0);
        if(t>=18500 && t<18517) dump("hold.hex",PLAY,t);
        if (t>=70100 && t<70117) dump("game.hex",PLAY,t);
        if (t>=137570 && t<137587) dump("fan.hex",PLAY,t);
        if (t>=120990 && t<121007) dump("mirror.hex",PLAY,t);
        if (t>=160215 && t<160232) dump("chord.hex",PLAY,t);
        if (t>=169430 && t<169447) dump("sweep.hex",PLAY,t);
    }
    printf("Manual events: %u perfect, %u good, %u bad, %u miss, max combo %u\n",
           counts[0],counts[1],counts[2],counts[3],best);
    assert(counts[PERFECT]==CHART_N && best==CHART_N);
    unsigned taps=0;
    for(int i=0;i<CHART_N;i++) taps+=chart_type[i]!=DRAG;
    assert(early+centered+late==taps);
    printf("Timing: %u early, %u centered, %u late, %u excluded catches\n",
            early,centered,late,CHART_N-taps);
    dump("result.hex",RESULT,512);
    dump("finale.hex",FINALE,193900);
    reset_game();
    for(uint32_t t=0;t<SONG_LEN_MS;t+=17) advance(t,1);
    assert(best==CHART_N && points==CHART_N*1000);
    assert(!early && !centered && !late);
    reset_game();
    advance(SONG_LEN_MS,0);
    assert(counts[MISS]==CHART_N && !points);
    for(int i=0;i<CHART_N;i++) if(chart_type[i]==HOLD && chart_aux[i]>250) {
        reset_game();
        KbdEvent e={lane_code[chart_lane[i]],1,chart_time[i]};
        key_event(e);
        assert(state[i]==HELD);
        e.pressed=0;
        e.ts+=30;
        key_event(e);
        advance(e.ts+121,0);
        assert(state[i]==DONE && last_grade==MISS);
        break;
    }
    for(int d=80;d<=81;d++) {
        reset_game();
        KbdEvent e={SC_D,1,chart_time[0]+d};
        key_event(e); key_event(e);
        assert(counts[d==80 ? PERFECT : GOOD]==1 && combo==1);
    }
    puts("PASS autoplay / all misses / early release / 80 ms boundary / typematic");
    for(int i=0;i<50;i++) adjust(1);
    assert(offset_ms==200 && !chart_clock(50) && chart_clock(10825)==10625);
    for(int i=0;i<100;i++) adjust(-1);
    assert(offset_ms==-200 && chart_clock(10425)==10625);
    offset_ms=35; card_mode=1;
    reset_game(); dump("settings.hex",TITLE,920);
    for(int d=-16;d<=16;d++) {
        reset_game(); manual_play=1;
        KbdEvent e={SC_D,1,chart_clock(10625+35+d)};
        REG32(AUD_CTRL+0x14)=0;
        key_event(e); key_event(e);
        assert(early==(d< -15) && late==(d>15) && centered==(d>=-15 && d<=15));
        assert(delta_sum==d && REG32(AUD_CTRL+0x14)==1);
    }
    reset_game(); manual_play=1; mute_hits=1; REG32(AUD_CTRL+0x14)=0;
    key_event((KbdEvent){SC_D,1,chart_clock(10625+35+58)});
    assert(late==1 && !REG32(AUD_CTRL+0x14));
    dump("late.hex",PLAY,10710);
    puts("PASS timing +/-15 ms, offset clamps, repeat suppression, muted hit, AUTO exclusion");
}
