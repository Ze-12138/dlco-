#include "sys.h"
#include "song_data.h"

#include "levels.h"
#include "line_flow.h"
enum { TAP, HOLD, DRAG, FLICK, SLIDE, SKIP };
static const char *const level_names[]={"IN 13","EZ 4","HD 7"};
static const uint8_t *const levels[]={chart_type,easy_types,normal_types};
static const uint8_t *kinds=chart_type;
static unsigned level;
static int speed10=10;
static unsigned monitor;
enum { WAITING, HELD, DONE, CAUGHT };
enum { PERFECT, GOOD, BAD, MISS };
enum { TITLE, PLAY, FINALE, RESULT };
enum { WHITE, GOLD, ICE, ROSE, DIM, MINT };
static const uint16_t lane_key[] = {SC_D,SC_F,SC_G,SC_H,SC_J};
static const uint16_t upper_key[] = {SC_E,SC_R,SC_T,SC_Y,SC_I};
static const uint16_t arrow_key[] = {SC_LEFT,SC_RIGHT,SC_UP,SC_DOWN};
static uint8_t state[CHART_N], hold_grade[CHART_N], down[5], upper[5], arrows[4];
static uint32_t release_at[5], flash[10], armed_at[5];
// One feedback channel per surface and key. Bits 0:1 grade, 2 sustain, 3 release, 4:6 gesture (1..4).
static uint8_t impact[10];
static int armed[5], first;
static uint32_t score_from, score_time, broken_combo, break_time;
static uint32_t counts[4], points, combo, best, judged_at;
static int last_grade;
// Monotonic for a single attempt, including the heads of unfinished holds.
enum { LINE_AP, LINE_FC, LINE_BROKEN };
static unsigned line_status;
static void update_line(int grade) {
    if(grade>=BAD) line_status=LINE_BROKEN;
    else if(grade==GOOD && line_status==LINE_AP) line_status=LINE_FC;
}
static uint16_t judgement[CHART_N];
#ifndef HOST_TEST
extern void review_save(const uint16_t *,unsigned,unsigned,int);
#endif
#define MM(i) REG32(GFX_CTRL + 4u*(i))
#define LATE 180
#define GRACE 120
#define FINALE_MS 191000u
static int offset_ms,card_mode,card_error,mute_hits,manual_play;
int game_offset_get(void) { return offset_ms; }
void game_offset_set(int value) {
    if (value >= -200 && value <= 200) offset_ms = value;
}
// Selection preferences survive retries and trips to the terminal.
static unsigned options,brightness=5,hits_vol=4,music_vol=4,fx_level=2;
static int delta_sum,last_delta;
static unsigned early,centered,late;
static uint32_t last_tap;
enum { ACTIVE, PAUSED, COUNTDOWN };
static unsigned pause_mode, resume_at, result_ms, blocked;
// Timing coach: a chord contributes one observation, regardless of hand size.
// Retain the original run's offset so applying a suggestion is reversible.
static struct {
    int ready,original,target,median;
    unsigned n,peak,bars[19];
    int stable;
} timing;
#ifndef HOST_TEST
extern int sd_prepare(unsigned);
extern int sd_rewind(unsigned);
extern int sd_pump(void);
extern void sd_clear(void);
#else
static int sd_prepare(unsigned t) {(void)t;return 1;}
static int sd_rewind(unsigned t) {(void)t;return 1;}
static int sd_pump(void) {return 1;}
static void sd_clear(void) {}
#endif
// Music cue, inclusive/exclusive note bounds and short player-facing name.
// Cues leave time to read the chart. No hold straddles a scoring boundary.
static const struct Practice { unsigned base,begin,end; const char *name; } parts[]={
    {0,0,SONG_LEN_MS,"FULL SONG"},
    {56000,60000,74100,"FIREWORKS"},
    {116000,118750,130800,"TWIN LINES"},
    {134400,137500,146650,"CHORDS"},
    {156000,158750,178950,"TILTED HOLDS"}
};
static unsigned part,begin_note,end_note=CHART_N;
static unsigned notes_in_run=CHART_N;
// Each record belongs to one completed manual chart. Keep ACC paired
// with the score that earned it, independent of the eight-run DDR log.
struct Record { unsigned score,acc,valid; };
static struct Record records[3];
static int improved;
static unsigned run_score(void){
    return (points*900u+best*100000u+notes_in_run/2)/notes_in_run;
}
static unsigned accuracy(unsigned n){return n ? (points*10u+n/2)/n : 10000;}
static const char *rating(unsigned v){
    // Custom glyphs 30 and 31 in the HUD font are phi and nu.
    return v==1000000?"\036":v>=960000?"\037":v>=920000?"S":
           v>=880000?"A":v>=820000?"B":v>=700000?"C":"F";
}
static void record_run(void){
    if(!manual_play || part || first!=CHART_N) return;
    struct Record *r=&records[level];
    unsigned score=run_score(),acc=accuracy(notes_in_run);
    if(!r->valid || score>r->score || (score==r->score && acc>r->acc)){
        *r=(struct Record){score,acc,1};
        improved=1;
    }
}
static void select_part(unsigned id){
    part=id;
    kinds=levels[level];
    const struct Practice *p=&parts[id];
    begin_note=0;
    while(begin_note<CHART_N && chart_time[begin_note]<p->begin) ++begin_note;
    end_note=CHART_N;
    while(end_note>begin_note && chart_time[end_note-1]>=p->end) --end_note;
    first=begin_note;
    notes_in_run=end_note-begin_note;
    for(unsigned i=begin_note;i<end_note;i++){
        int skip=kinds[i]==SKIP;
        state[i]=skip ? DONE : WAITING;
        judgement[i]=skip ? 0x800|level : 0;
        notes_in_run-=skip;
    }
}
static unsigned start_word(unsigned id,int pcm){
    unsigned samples=parts[id].base*48;
    return ((samples%15000)<<18) | ((samples/15000)<<8) | (id<<3) | (pcm?5u:1u);
}
static uint32_t chart_clock(uint32_t raw) {
    int value=(int)raw-offset_ms;
    return value>0 ? (uint32_t)value : 0;
}
static void adjust(int dir) {
    int next=offset_ms+dir*5;
    if(next>=-200 && next<=200) offset_ms=next;
}

static void tune(int d){
    int v;
    if(options==5){v=speed10+d;if(v>=8 && v<=14)speed10=v;}
    else if(options==6){v=offset_ms+d;if(v>=-200 && v<=200)offset_ms=v;}
    else{
        unsigned *p=options==1?&brightness:options==2?&hits_vol:options==3?&music_vol:&fx_level;
        if(options==2)mute_hits=0;
        v=(int)*p+d;
        if(v>=(options==1?2:0) && v<=(options==1?8:options==4?2:4))*p=v;
    }
}
static void measure_timing(void) {
    unsigned hist[73]={0};
    timing.ready=1;
    timing.original=timing.target=offset_ms;
    if(!manual_play || card_error) return;
    for(unsigned i=begin_note;i<end_note;) {
        unsigned at=chart_time[i];
        int sum=0,n=0;
        do {
            // Gestures measure the second key; catches can be pre-held.
            int encoded=judgement[i]>>2;
            if(kinds[i]<=HOLD && encoded && (judgement[i]&3)!=MISS) {
                sum+=encoded-181;
                ++n;
            }
            ++i;
        } while(i<end_note && chart_time[i]==at);
        if(!n) continue;
        int d=sum/n;
        ++hist[(d+182)/5];
        unsigned count=++timing.bars[(d+189)/20];
        if(count>timing.peak) timing.peak=count;
        ++timing.n;
    }
    if(timing.n<12) return;
    unsigned total=0,near=0;
    int m=0;
    while((total+=hist[m])*2<timing.n) ++m;
    for(int k=0;k<73;k++) if(k>=m-5 && k<=m+5) near+=hist[k];
    timing.median=(m-36)*5;
    if(near*3<timing.n*2) return;
    timing.stable=1;
    if(m>=35 && m<=37) return;
    int target=offset_ms+timing.median;
    timing.target=target>200 ? 200 : target< -200 ? -200 : target;
}

static void toggle_timing(void) {
    if(timing.ready && timing.target!=timing.original)
        offset_ms=offset_ms==timing.original ? timing.target : timing.original;
}

void gfx_set_mode(int on) { REG32(VGA_MODE) = on; }
void gfx_init(void) { gfx_set_mode(0); }

static void reset_game(void) {
    improved=0;
    pause_mode=ACTIVE;
    blocked=0;
    result_ms=2000; // standalone captures show the settled result
    memset(&timing,0,sizeof timing);
    memset(release_at,0,sizeof release_at);
    memset(state,0,sizeof state);
    memset(judgement,0,sizeof judgement);
    select_part(0);
    memset(down,0,sizeof down);
    memset(upper,0,sizeof upper);
    memset(arrows,0,sizeof arrows);
    memset(counts,0,sizeof counts);
    memset(flash,0,sizeof flash);
    memset(impact,0,sizeof impact);
    for (int l=0;l<5;l++) armed[l]=-1;
    first=points=combo=best=judged_at=0;
    score_from=score_time=broken_combo=break_time=0;
    early=centered=late=last_tap=0;
    delta_sum=last_delta=0;
    manual_play=0;
    last_grade=PERFECT;
    line_status=LINE_AP;
}

static void finish(int i,int grade,uint32_t t) {
    if (state[i]==DONE) return;
    update_line(grade);
    // Animate the whole chord together. Only the HUD sees the tween.
    if(t!=score_time){score_from=run_score(); score_time=t;}
    if(grade>=BAD && combo>2){broken_combo=combo; break_time=t;}
    int l=chart_lane[i];
    if (armed[l]==i) armed[l]=-1;
    state[i]=DONE;
    judgement[i]=(judgement[i]&~3u)|(unsigned)grade;
    counts[grade]++;
    points += grade==PERFECT ? 1000 : grade==GOOD ? 650 : 0;
    combo = grade<BAD ? combo+1 : 0;
    if (combo>best) best=combo;
    int a=l+5*chart_reverse[i];
    flash[a]=t;
    int gesture=kinds[i]==FLICK ? chart_aux[i]+1 : kinds[i]==SLIDE ? 3 : 0;
    impact[a]=grade | (kinds[i]==HOLD && grade!=MISS ? 8 : 0) | (gesture<<4);
    last_grade=grade;
    judged_at=t;
}

static int distance_ms(int i,uint32_t t) {
    int dt=(int)chart_time[i]-(int)t;
    return dt<0 ? -dt : dt;
}

static void hit(int i,uint32_t t) {
    int dt=distance_ms(i,t);
    if (dt>LATE || (state[i]!=WAITING && state[i]!=CAUGHT)) return;
    if(kinds[i]>=DRAG && dt>160) return;
    int grade=kinds[i]>=DRAG || dt<=80 ? PERFECT : dt<=160 ? GOOD : BAD;
    if(!mute_hits) REG32(AUD_CTRL+0x14)=1u<<(chart_lane[i]+(kinds[i]==DRAG?5:kinds[i]>=FLICK?10:0));
    // Catch notes can be pre-held. Only time deliberate strikes, once per head.
    if(manual_play && kinds[i]!=DRAG) {
        last_delta=(int)t-(int)chart_time[i];
        judgement[i]=(uint16_t)((last_delta+181)<<2);
        if (kinds[i] <= HOLD) {
            uint32_t d = (uint32_t)last_delta & 0x3ffu;
            REG32(HIT_DELTA) = ((uint32_t)chart_lane[i] << 10) | d;
        }
        last_tap=t;
        delta_sum+=last_delta;
        if(last_delta < -15) ++early;
        else if(last_delta>15) ++late;
        else ++centered;
    }
    if (kinds[i]==HOLD) {
        update_line(grade);
        state[i]=HELD;
        hold_grade[i]=grade;
        int a=chart_lane[i]+5*chart_reverse[i];
        flash[a]=judged_at=t;
        impact[a]=grade|4;
        last_grade=grade;
    } else finish(i,grade,t);
}

// Advance to each FIFO timestamp before applying that key transition.
// This also catches a short press/release pair between two video frames.
static void advance(uint32_t t,int autoplay) {
    for (int i=first;i<(int)end_note && chart_time[i]<=t+45;i++) {
        if (state[i]==DONE) continue;
        int l=chart_lane[i];
        uint32_t start=chart_time[i], end=start+chart_aux[i];
        // Latch a valid early catch, including a short press between frames.
        // Its sound, flash and score belong to the beat, not the leading edge.
        if (state[i]==WAITING && kinds[i]==DRAG && down[l] && t<start)
            state[i]=CAUGHT;
        if ((state[i]==CAUGHT || (autoplay && state[i]==WAITING)) && t>=start)
            hit(i,start);
        if (state[i]==HELD) {
            if (!autoplay && !down[l] && release_at[l]+GRACE<end && t>release_at[l]+GRACE)
                finish(i,MISS,t);
            else if (t>=end) finish(i,hold_grade[i],end);
        } else if (state[i]==WAITING) {
            if (t>start+LATE) finish(i,MISS,t);
            else if (kinds[i]==DRAG && down[l]) hit(i,t);
        }
    }
    while (first<(int)end_note && state[first]==DONE) first++;
}

static void key_event(KbdEvent e) {
    uint32_t t=e.ts;
    advance(t,0);
    for (int l=0;l<5;l++) {
        if (e.code==lane_key[l]) {
            if(blocked&(1u<<l)){
                if(!e.pressed) blocked&=~(1u<<l);
                return;
            }
            if (down[l]==e.pressed) return; // PS/2 typematic
            down[l]=e.pressed;
            if (!e.pressed) { release_at[l]=t; return; }
            int nearest=-1, delta=LATE+1;
            for (int i=first;i<(int)end_note && chart_time[i]<=t+LATE;i++) {
                if (state[i]!=WAITING || chart_lane[i]!=l || kinds[i]==DRAG) continue;
                int d=distance_ms(i,t);
                if (d<delta) { nearest=i; delta=d; }
            }
            if (nearest>=0) {
                if (kinds[nearest]>=FLICK) {
                    armed[l]=nearest;
                    armed_at[l]=t;
                } else hit(nearest,t);
            }
            advance(t,0);
            return;
        }
        if (e.code==upper_key[l]) {
            if (upper[l]==e.pressed) return;
            upper[l]=e.pressed;
            int i=armed[l];
            if (e.pressed && i>=0 && kinds[i]==SLIDE && t-armed_at[l]<=150) hit(i,t);
            return;
        }
    }
    for (int d=0;d<4;d++) if (e.code==arrow_key[d]) {
        if (arrows[d]==e.pressed) return;
        arrows[d]=e.pressed;
        if (!e.pressed) return;
        for (int l=0;l<5;l++) {
            int i=armed[l];
            if (i>=0 && kinds[i]==FLICK && chart_aux[i]==d && t-armed_at[l]<=150) {
                hit(i,t);
                return;
            }
        }
    }
}

static void label(int row,int col,int color,const char *s) {
    if (col<0) col=(40-(int)strlen(s))/2;
    while (*s && col<40) {
        MM(1024+row*40+col)=(color<<8)|(uint8_t)*s++;
        col++;
    }
}
static void draw_options(void){
    static const char *const names[]={"BACKGROUND","HIT VOLUME","MUSIC VOLUME","EFFECTS","NOTE SPEED","OFFSET"};
    static const char *const quality[]={"LOW","MEDIUM","HIGH"};
    char b[24];
    label(0,0,WHITE,"SETTINGS");
    label(1,0,ICE,"[S] BACK    [0] DEFAULTS");
    label(2,0,DIM,"UP/DOWN  SELECT     LEFT/RIGHT  ADJUST");
    for(unsigned i=1;i<=6;i++){
        int color=options==i?GOLD:WHITE;
        label(i+2,0,color,names[i-1]);
        if(i<=3)sprintf(b,"%d%%",i==1?brightness*10:i==2?(mute_hits?0:hits_vol*25):music_vol*25);
        if(i==5)sprintf(b,"%d.%dX",speed10/10,speed10%10);
        if(i==6)sprintf(b,"%d MS",offset_ms);
        label(i+2,20,color,i==4?quality[fx_level]:b);
    }
}
static void draw_timing(void) {
    if(!timing.ready) measure_timing();
    if(!timing.n) return;
    label(11,3,ICE,"EARLY");
    label(11,32,ROSE,"LATE");
    for(int j=0;j<19;j++) {
        unsigned count=timing.bars[j];
        unsigned level=count ? 1+(count*19+timing.peak/2)/timing.peak : 0;
        int color=j==9 ? GOLD : j<9 ? ICE : ROSE;
        MM(1024+11*40+10+j)=(color<<8)|(1+level);
    }
    char msg[48];
    if(timing.n<12) label(12,-1,DIM,"NEED 12 TAP OR HOLD BEATS");
    else if(!timing.stable) label(12,-1,DIM,"TIMING VARIES   /   KEEP OFFSET");
    else if(offset_ms!=timing.original) label(12,-1,ICE,"OFFSET APPLIED    [C] UNDO");
    else if(timing.target==timing.original)
        label(12,-1,GOLD,timing.median>=-5 && timing.median<=5 ?
              "ON BEAT   /   KEEP OFFSET" : "OFFSET LIMIT");
    else {
        int early_side=timing.median<0;
        sprintf(msg,"%d MS %s   [C] SET OFFSET %d MS",
                early_side ? -timing.median : timing.median,
                early_side ? "EARLY":"LATE",timing.target);
        label(12,-1,early_side ? ICE : ROSE,msg);
    }
}
// Principal keyboard surface and two independent RPE line projections.
// All tracks are random-access so jumping to a section needs no replay.
struct MainPose {uint16_t at; int8_t y,slope;};
struct AxisPose {uint16_t at,lo,hi;};
#include "motion.h"
#define COUNT(a) (sizeof(a)/sizeof((a)[0]))
static int interp(int a,int b,int u) {return a+((b-a)*u)/1024;}
static int fraction(unsigned t,unsigned a,unsigned b){
    if(t<=4*a) return 0;
    if(t>=4*b) return 1024;
    return (t-4*a)*256/(b-a);
}
static void pose(unsigned t,int *y,int *slope){
    int l=0,r=COUNT(main_pose)-1;
    while(r-l>1){
        int m=(l+r)/2;
        if(4u*main_pose[m].at<=t) l=m; else r=m;
    }
    const struct MainPose *a=main_pose+l,*b=a+1;
    int u=fraction(t,a->at,b->at);
    *y=400+interp(a->y,b->y,u);
    *slope=interp(a->slope,b->slope,u);
}
// Signed Q4 distance to a nearby event. The unsigned accumulator wraps
// every 4096 px, much farther than a visible head or end cap.
static unsigned floor_at(unsigned t){
    unsigned k=t*2/625, rem=t*2-k*625;
    unsigned delta=(uint16_t)(floor_q4[k+1]-floor_q4[k]);
    return floor_q4[k]+(delta*rem+312)/625;
}
static int travel8(unsigned t,unsigned now){
    return (int16_t)(floor_at(t)-now)*speed10/20;
}
static int travel(unsigned t,unsigned now){return travel8(t,now)/8;}
static void project(int reg,int x,int y,int d,int power){
    MM(reg)=((unsigned)x&1023)|(((unsigned)y&1023)<<10)|((unsigned)power<<20);
    MM(reg+1)=(unsigned)(d*255);
}
static int signed9(unsigned v){return (int)(v&511)-((v&256)?512:0);}
static void axis(int reg,const struct AxisPose *table,int n,unsigned t){
    int l=0,r=n-1;
    while(r-l>1){
        int m=(l+r)/2;
        if(4u*table[m].at<=t) l=m; else r=m;
    }
    const struct AxisPose *a=table+l,*b=a+1;
    int u=fraction(t,a->at,b->at);
    unsigned p=a->lo+((unsigned)a->hi<<16),q=b->lo+((unsigned)b->hi<<16);
    int power=interp(p>>28,q>>28,u);
    if(!power){project(reg,0,0,0,0);return;}
    if(!(p>>28))p=q;
    if(!(q>>28))q=p;
    int x=interp(signed9(p),signed9(q),u);
    int y=interp(signed9(p>>9),signed9(q>>9),u);
    int d=interp((p>>18)&1023,(q>>18)&1023,u)-512;
    // Never interpolate through a zero normal at a hard cut.
    project(reg,x,y,d,x*x+y*y<40000 ? 0:power);
}
static int crescendo(unsigned t){
    if(!((t>=60000 && t<79000) || (t>=137500 && t<157500) ||
         (t>=158125 && t<178125))) return 0;
    unsigned phase=(t+1875)%2500,elapsed=phase%625;
    int peak=phase<625 ? 56:phase>=1250 && phase<1875 ? 34:18;
    return elapsed>=375 ? 0 : peak*(375-elapsed)/375;
}
// Use song time directly, so practice seeks and pauses need no particle state.
// The centre answers on beats 1/3, the two sides alternate on beats 2/4.
static void fireworks(unsigned t){
    unsigned start=t>=158125?158125:t>=138125?138125:60625;
    unsigned end=start==60625?79000:start==138125?157500:178125;
    // In the last chorus the three launches close into a fan on every
    // other bar. Each fourth bar opens with one full-width shell.
    for(unsigned j=0;j<3;j++){
        unsigned delay=j==1?0:j==0?625:1875;
        if(start==158125 && j!=1)delay=j==0?156:312;
        unsigned tick=start+delay, word=0;
        unsigned period=j==1?1250:2500;
        unsigned rocket=0;
        if(t+400>=tick && t<end){
            unsigned n=(t+400-tick)/period, when=tick+n*period;
            if(t<when && when<end){
                unsigned top=8+((n*29+j*41)%84);
                int big=j==1 && start==158125 && !(n&3);
                rocket=top+(big?212:106)+(when-t)*(big?3:5)/8;
            }
        }
        MM(60+j)=rocket;
        if(t>=tick && t<end+1600){
            unsigned dt=t-tick;
            unsigned seq=dt/period, age=dt%period;
            if(t-age<end && age<1600){
                unsigned top=8+((seq*29+j*41)%84);
                word=0x80000000u | (age/16) | (top<<8) | (((seq+j)%3)<<16);
                if(j==1 && start==158125 && !(seq&3)) word|=1u<<18;
            }
        }
        MM(56+j)=word;
    }
}
static int fan_strength(int t,int center) {
    int d=t-center;
    if (d< -1750 || d>=1700) return 0;
    if (d< -750) return (d+1750)*15/1000;
    if (d>500) return (1700-d)*15/1200;
    return 15;
}
static int encoded_y(int y) { return y < -256 ? 0 : y+256; }

// Check the entire simultaneous group, even after one hand has landed.
// Repeated catches on the same key are only one physical action.
static unsigned chord_head(int i) {
    for(int j=i-1;j>=(int)begin_note && chart_time[j]==chart_time[i];--j)
        if(kinds[j]!=SKIP && chart_lane[j]!=chart_lane[i]) return 1;
    for(int j=i+1;j<(int)end_note && chart_time[j]==chart_time[i];++j)
        if(kinds[j]!=SKIP && chart_lane[j]!=chart_lane[i]) return 1;
    return 0;
}

// The second play surface is mirrored vertically. Both sides can therefore
// use the same local Y coordinates, fall speed, subpixel sampling and effects.
// Smoothstep on entrance/exit; a half-wave occupies four beats (1250 ms).
static int ease(int v) {
    if(v<=0) return 0;
    if(v>=1024) return 1024;
    return ((v*v>>10)*(3072-2*v))>>10;
}
static int unfold(int t,int begin,int end) {
    int u=t-begin, v=end-t;
    return ease(u<v ? u:v);
}
static int swing(int t) {
    int phase=t%5000;
    int p=phase%2500;
    int amp=ease((p<1250?p:2500-p)*1024/1250);
    return phase<2500 ? -amp : amp;
}

// Keys may be released and re-gripped while the music clock is frozen.
// Only sustain heads already in progress need restoring. No attack events.
static void paused_key(KbdEvent e,unsigned now) {
    for(int l=0;l<5;l++) {
        if(e.code==lane_key[l]) {
            int holding=0;
            for(int i=first;i<(int)end_note && chart_time[i]<=now+LATE;i++)
                if(chart_lane[i]==l && state[i]==HELD) holding=1;
            if(e.pressed && !holding) blocked|=1u<<l;
            else blocked&=~(1u<<l);
            down[l]=holding && e.pressed;
            if(!e.pressed) release_at[l]=now;
        }
        if(e.code==upper_key[l]) upper[l]=e.pressed;
    }
    for(int d=0;d<4;d++) if(e.code==arrow_key[d]) arrows[d]=e.pressed;
}
static unsigned fade3(int ms) {return ms<=0 ? 0 : ms>=360 ? 3 : (ms+119)/120;}

static void scene(int page,uint32_t t,int autoplay) {
    static const char name[]="\026\027\030\031\032\033\034\035";
    static const char *grades[]={"PERFECT","GOOD","BAD","MISS"};
    MM(1)=0; // timestamp the scene without committing it
    char buf[48];
    int jy[10], n=0;
    uint32_t score=run_score();
    uint32_t judged=counts[0]+counts[1]+counts[2]+counts[3];
    uint32_t acc=accuracy(judged);
    for (int i=0;i<600;i++) MM(1024+i)=0;
    MM(4)=page;
    MM(59)=level | (improved<<2);
    const struct Practice *section=&parts[part];
    unsigned progress=t>section->base?t-section->base:0;
    unsigned span=section->end-section->base;
    MM(5)=part ? (progress>=span?800:progress*800u/span) : t*800u/SONG_LEN_MS;
    MM(6)=t/16u;
    MM(2)=t&15;
    MM(3)=0;
    unsigned opening=page==PLAY ? progress : page==RESULT ? result_ms : 500;
    unsigned edge=opening<475 ? 1+2*opening : 0;
    MM(63)=(page==TITLE ? options : 0) | (brightness<<3) | (fx_level<<7) | (edge<<9);
    int intro=page==PLAY && !part && t<8000;
    int stopped=page==PLAY && pause_mode!=ACTIVE;
    int remain=stopped && pause_mode==COUNTDOWN ? (int)(resume_at-time_ms()) : 0;
    unsigned logo=intro ? fade3(t<4000 ? (int)t-1600 : 5570-(int)t) : 0;
    unsigned medal=page==RESULT && judged==notes_in_run && line_status!=LINE_BROKEN ? line_status+1 : 0;
    unsigned rank=page==RESULT ? fade3((int)result_ms-1100) : 0;
    MM(14)=intro | (stopped<<1) | (logo<<2) | (rank<<4) | (medal<<6);
    unsigned width=stopped ? (remain>0 ? (unsigned)remain*200/3000 : 200) :
        intro ? 220*ease(((int)t-1600)/2)/1024 : 0;
    MM(15)=(intro ? (unsigned)ease(t*1024/2000)/4 : 0) | (width<<10);
    if(options) MM(15)=2*(brightness-2) | ((mute_hits?0:3*hits_vol)<<4) |
        (3*music_vol<<8) | (6*fx_level<<12) | ((speed10-8)<<17) | (((offset_ms+200)*3/100)<<20);
    int cy=475,slope=0;
    int dual=0,lower=0,angle=0;
    int crossing=page==PLAY && ((t>=80000 && t<88600) || (t>=91250 && t<106250));
    int reprise=page==PLAY && t>=141250 && t<155625;
    crossing|=reprise;
    int partner=0,tilt2=0;
    if(page==PLAY) {
        pose(t,&cy,&slope);
        if(t<9000){
            int u=ease(((int)t-5000)*1024/4000);
            cy=interp(300,350,u);
            slope=t<7200 ? interp(-107,32,ease(((int)t-5000)*1024/2200)) :
                           interp(32,0,ease((t-7200)*1024/1800));
        }
        if(crossing){
            // Cross on the catches, then trade heights during the hold phrase.
            // Separate pivots and tangents, with smooth joins at both ends.
            int second=t>=91250;
            int u=reprise?unfold(t,141250,155625):second?unfold(t,91250,106250):unfold(t,80000,88600);
            int base=interp(cy,second?399:412,u);
            int wave=swing(t+625),reply=swing(t+2500);
            int original=slope>6?6:slope< -6?-6:slope;
            if(reprise){
                // Opposite lifts with quarter-cycle lead on rotation. Keep
                // the original tangent at both ends, including negative angles.
                wave=swing(t+1875);
                reply=-wave;
                original=slope;
            }
            cy=base+wave*(second?64:39)/1024*u/1024;
            partner=base+reply*(second?55:48)/1024*u/1024;
            int turn=swing(t+3125)*8/1024;
            slope=interp(original,reprise?turn:swing(t+1875)*6/1024,u);
            tilt2=interp(original,reprise?-turn:swing(t+3750)*6/1024,u);
            project(26,-2*slope,255,cy-300,13);
            project(28,-2*tilt2,255,partner-300,13);
        }else if(intro){
            project(26,0,0,0,0);project(28,0,0,0,0);
        }else{
            axis(26,axis0,COUNT(axis0),t);
            axis(28,axis1,COUNT(axis1),t);
        }
    }else{
        project(26,0,0,0,0); project(28,0,0,0,0);
    }
    MM(30)=page==PLAY ? crescendo(t):0;
    fireworks(page==PLAY ? t:0);
    MM(31)=line_status;
    if(page==PLAY) {
        dual=unfold(t,117900,125500)+unfold(t,135400,140900)+unfold(t,156900,178700);
    }
    if(dual) {
        int wave=swing(t+1875);
        int counter=swing(t+2500);
        int beat=(int)((t+1875)%2500);
        int kick=beat<625 ? (1024-ease(beat*1024/625))*13/1024 :
                 beat>=2344 ? ease((beat-2344)*1024/156)*13/1024 : 0;
        cy=interp(cy,234+wave*13/1024-kick,dual);
        lower=interp(0,213+counter*13/1024-kick,dual);
        int swing_size=t>=156900 ? 12:8;
        slope=interp(slope,wave*swing_size/1024,dual);
        angle=counter*swing_size/1024*dual/1024;

    }
    MM(13)=partner|((tilt2&255)<<10);
    MM(7)=(slope&255)|(crossing<<8);
    MM(8)=page==PLAY ? fan_strength(t,60625)+fan_strength(t,138125) : 0;
    MM(9)=cy;
    MM(10)=intro ? 400*ease(((int)t-5350)*1024/1650)/1024 : 400;
    MM(11)=dual ? (1u<<31) | ((255u-dual*255u/1024u)<<18) |
                    ((angle&255u)<<10) | ((cy+599-lower)/2) : 0;
    MM(12)=dual ? lower | ((dual*400/1024)<<10) : 0;
    for (int a=0;a<10;a++) {
        int rev=a>=5, l=rev?a-5:a;
        if(rev && !dual) {MM(16+a)=0; continue;}
        jy[a]=rev ? lower+angle*5*(l-2)/4 :
                    crossing && (l&1) ? partner+tilt2*5*(l-2)/4 :
                    cy+slope*5*(l-2)/4;
        int age=(flash[a] && t>=flash[a] && t-flash[a]<400) ? (t-flash[a])/25 : 16;
        int next=0;
        for (int i=first;i<(int)end_note && chart_time[i]<=t+900;i++)
            if (state[i]!=DONE && chart_lane[i]==l && chart_reverse[i]==rev) {next=1; break;}
        MM(16+a)=jy[a] | (next<<10) | (impact[a]<<11) | (down[l]<<18) | (age<<19);
    }
    if(page==TITLE && options)draw_options();
    else if (page==TITLE) {
        struct Record r=records[level];
        label(0,0,WHITE,"MUSIC SELECT");
        label(0,20,ICE,"01  /  01");
        label(0,29,ICE,"[S] OPTIONS");
        label(1,0,WHITE,name);
        label(1,12,DIM,"DAOKO / K. YONEZU");
        label(2,0,6,level_names[level]+3);
        label(2,5,6,level==1?"EZ":level==2?"HD":"IN");
        label(2,10,ICE,"192 BPM");
        sprintf(buf,"%u NOTES",notes_in_run);
        label(2,20,WHITE,buf);
        label(3,0,WHITE,part?section->name:"FULL SONG");
        label(3,20,DIM,"[1-4] PART  [B] FULL");
        for(unsigned i=0;i<3;i++){
            unsigned j=(i+1)%3;
            label(4,i*6,level==j?WHITE:6,level_names[j]+3);
            label(4,i*6+3,level==j?WHITE:6,j==1?"EZ":j==2?"HD":"IN");
        }
        label(4,20,ICE,"[L] DIFFICULTY");
        label(5,0,DIM,r.valid?"PERSONAL BEST":"NO RECORD");
        sprintf(buf,"%07u",r.score);
        label(5,16,WHITE,buf);
        sprintf(buf,"%u.%02u%%",r.acc/100,r.acc%100);
        label(5,25,ICE,buf);
        label(5,35,GOLD,r.valid?rating(r.score):"-");
        sprintf(buf,"[M] %s   [K] HIT %s",card_mode?"MICRO SD":"SYNTH",(mute_hits||!hits_vol)?"OFF":"ON");
        label(6,0,WHITE,buf);
        sprintf(buf,"[ ]  SPEED  %d.%dX    - / =  OFFSET %d MS",speed10/10,speed10%10,offset_ms);
        label(7,0,DIM,buf);
        if(card_error){
            static const char *why[]={"","NO SDHC CARD","CHECK FAT32 / HANABI.PCM","SD READ ERROR","LOADING SD..."};
            label(8,0,ROSE,why[card_error]);
        }else label(8,0,ICE,"[ESC] BACK      [A] AUTO");
        label(9,0,6,"PLAY");
        label(9,10,6,"SPACE");
        label(10,0,DIM,level==1?"TAP  /  HOLD":level==2?"TAP / HOLD / CATCH":"RED+ERTYI  PINK+ARROW");
    } else if (page==PLAY) {
        if(part && !stopped){
            sprintf(buf,autoplay?"P%u AUTO":"P%u",part);
            label(0,1,ICE,buf);
            if(t<section->begin && section->begin-t>500){
                sprintf(buf,"%s   %u",section->name,(section->begin-t+999)/1000);
                label(5,-1,GOLD,buf);
                label(7,-1,WHITE,"TAB RETRY    B MENU");
            }
        } else if (autoplay) label(0,1,DIM,"AUTO");
        unsigned age=t-score_time, ja=t-judged_at, lost=t-break_time;
        unsigned fade=combo<3 && broken_combo && lost<192;
        unsigned shown_combo=fade ? broken_combo : combo;
        unsigned pop=combo>2 && age<144 ? 3-age/48 : 0;
        unsigned ca=fade ? 2-lost/96 : 3;
        unsigned ga=ja<192 ? 3 : ja<256 ? 2 : 1;
        unsigned drop=ja<96 ? (96-ja)/16 : 0;
        MM(3)=pop | ca<<2 | ga<<4 | drop<<6 | ((monitor && !intro && !stopped)<<9);
        if (shown_combo>2) {sprintf(buf,"%u",shown_combo); label(0,-1,WHITE,buf); label(1,-1,DIM,"COMBO");}
        unsigned shown=score;
        if(age<128) shown-=(((score-score_from)*(128-age))>>7)*(128-age)>>7;
        sprintf(buf,"%07u",shown);
        label(0,32,WHITE,buf);
        sprintf(buf,"HANABI   /   %u.%02u%%",acc/100,acc%100);
        label(14,1,WHITE,buf);
        sprintf(buf,"%s / %02u:%02u",level_names[level],t/60000,(t/1000)%60);
        label(14,24,WHITE,buf);

        if(stopped){
            if(pause_mode==COUNTDOWN){
                sprintf(buf,"R E S U M E     %u",remain>0 ? (remain+999)/1000 : 1);
                label(5,-1,GOLD,buf);
                label(7,-1,WHITE,"[ P ] PAUSE");
            }else{
                label(5,-1,GOLD,"P A U S E D");
                label(7,-1,WHITE,"[ P ] RESUME");
            }
            label(8,-1,ICE,"TAB RETRY    B MENU");
            int pos=0;
            for(int i=first;i<(int)end_note && chart_time[i]<=t+LATE;i++)
                if(state[i]==HELD && !autoplay) buf[pos++]="DFGHJ"[chart_lane[i]];
            buf[pos]=0;
            if(pos){label(9,15,GOLD,"HOLD");label(9,21,WHITE,buf);}
        }else if(intro && t<5570){
            if(t>=2450)label(7,-1,WHITE,"DAOKO   /   KENSHI YONEZU");
            if(t>=3250){sprintf(buf,"%s     /     %u NOTES",level_names[level],notes_in_run);label(9,-1,GOLD,buf);}
        }else if(t>6250 && t<8500) {
            label(5,-1,GOLD,"GET READY");
            label(7,-1,WHITE,"P PAUSE    TAB RETRY    B MENU");
        }
        if (judged_at && t-judged_at<320) {
            if(!autoplay && last_tap==judged_at && (last_delta>15 || last_delta< -15)) {
                sprintf(buf,"%s  %s %dMS",grades[last_grade],last_delta<0?"EARLY":"LATE",
                        last_delta<0 ? -last_delta:last_delta);
                label(2,-1,last_delta<0?ICE:ROSE,buf);
            } else label(2,-1,last_grade==MISS ? ROSE : last_grade==PERFECT ? GOLD : WHITE,grades[last_grade]);
        }
        if(card_error && !autoplay) label(0,1,ROSE,"SD FAIL");
        unsigned floor_now=floor_at(t);
        for (int i=first;i<(int)end_note && chart_time[i]<=t+3900 && n<24;i++) {
            if (state[i]==DONE) continue;
            int l=chart_lane[i], k=kinds[i], rev=chart_reverse[i];
            if(rev && !dual) continue;
            int a=l+5*rev;
            int dist8=travel8(chart_time[i],floor_now);
            if(k==DRAG){
                int slow=(line_flow[i>>1]>>((i&1)*4))&15;
                dist8=(dist8*(64-slow)+32)>>6;
            }
            int y8=jy[a]*8-dist8;
            if(y8< -112*8) continue;
            if (state[i]==HELD) y8=jy[a]*8;
            int y=y8>>3;
            unsigned sub=y8&7;
            // Q3 in spare tail bits on short notes, spare direction + bit 30 on holds.
            unsigned payload=((chart_aux[i]&3u)<<26) | (sub<<17);
            if(k==HOLD){
                int tail8=jy[a]*8-travel8(chart_time[i]+chart_aux[i],floor_now);
                int tail=y-((y8-tail8+4)>>3);
                payload=((sub&4)<<28) | ((sub&3)<<26) | (encoded_y(tail)<<10);
            }
            MM(32+n)=0x80000000u | (chord_head(i)<<29) | (rev<<28) | payload | k<<23 | l<<20 | encoded_y(y);
            n++;
        }
    } else if (page==FINALE) {
        label(12,-1,GOLD,"H A N A B I");
        label(13,-1,WHITE,"TRACK COMPLETE");
    } else {
        label(0,0,WHITE,part?"PRACTICE":"RESULTS");
        sprintf(buf,"%s  /  %s",level_names[level],autoplay?"AUTO":part?section->name:"FULL SONG");
        label(1,0,ICE,buf);
        label(2,0,WHITE,name);
        label(2,10,GOLD,medal==1?"ALL PERFECT":medal==2?"FULL COMBO":"");
        unsigned shown=score*(unsigned)ease(result_ms*1024/1200)/1024;
        sprintf(buf,"%07u",shown);
        label(3,19,WHITE,buf);
        label(3,28,medal==1?GOLD:ICE,rating(score));
        label(3,0,improved?GOLD:DIM,improved?"NEW BEST":"SCORE");
        sprintf(buf,"ACC   %u.%02u%%",acc/100,acc%100);
        label(4,0,ICE,buf);
        sprintf(buf,"MAX COMBO  %u",best);
        label(4,20,WHITE,buf);
        for(int j=0;j<4;j++){
            label(5+j,0,j==0?GOLD:j==1?ICE:j==2?DIM:ROSE,grades[j]);
            sprintf(buf,"%03u",counts[j]);
            label(5+j,12,WHITE,buf);
        }
        unsigned samples=early+centered+late;
        if(!autoplay && samples){
            sprintf(buf,"EARLY %u   ON BEAT %u   LATE %u",early,centered,late);
            label(9,0,WHITE,buf);
            sprintf(buf,"AVG %d MS     OFFSET %d MS",delta_sum/(int)samples,offset_ms);
            label(10,0,DIM,buf);
            draw_timing();
        }else label(12,-1,DIM,autoplay?"AUTO   /   UNRANKED":"NO TIMING SAMPLES");
        label(13,0,WHITE,"[B] SELECT     [A] AUTO    [ESC] BACK");
        label(14,0,6,"RETRY");
        label(14,10,6,"TAB");
    }
    if(monitor && page==PLAY && !intro && !stopped){
        unsigned frame=MM(64),fifo=MM(66),io=MM(67),age=MM(69);
        sprintf(buf,"FPS %u  MISS %u  AGE %uMS",frame&255,frame>>16,age&65535);
        label(5,1,ICE,buf);
        sprintf(buf,"SD %u  LOW %u  EMPTY %u",fifo&16383,fifo>>16&16383,io&65535);
        label(6,1,WHITE,buf);
        sprintf(buf,"CPU %uUS  KEY %uMS  N %u  V %u",MM(65)/40,io>>16,n,age>>16);
        label(7,1,GOLD,buf);
    }
    while (n<24) { MM(32+n)=0; n++; }
    REG32(IO_DEBUG)=score;
    MM(0)=1; // lock staging bank until vertical blank
}

static void load_song(void) {
    for (int i=0;i<SONG_STEPS;i++) {
        REG32(AUD_PAT(0)+4*i)=song_pat0[i];
        REG32(AUD_PAT(1)+4*i)=song_pat1[i];
        REG32(AUD_PAT(2)+4*i)=song_pat2[i];
    }
    REG32(AUD_LOOP)=SONG_STEPS;
}

static void play(int demo) {
    KbdEvent e;
    int page=TITLE, autoplay=demo, start=demo;
    uint32_t epoch=0, now=0;
    reset_game();
    options=0;
    card_mode=card_error=0;
    kbd_flush();
    load_song();
    while (MM(1)) {}
    scene(TITLE,0,0);
    while (MM(1)) {}
    gfx_set_mode(1);
    int m_down=0,k_down=0,b_down=0,tab_down=0,c_down=0,p_down=0,space_down=0;
    unsigned result_at=0;
    int choice=0,primed=-1;
    unsigned settings_down=0;
    monitor=0;
    for (;;) {
        if(card_mode && (page==PLAY || page==FINALE) && !sd_pump()) {
            card_error=3; card_mode=0;
        }
        while (kbd_event_poll(&e)) {
            if(e.code==0x04){ // PS/2 set 2 F3
                if(!e.pressed)settings_down&=~16u;
                else if(!(settings_down&16)){settings_down|=16;monitor^=1;}
                continue;
            }
            if(e.code==0x1b){
                if(!e.pressed) settings_down&=~8u;
                else if(page==TITLE && !(settings_down&8)){
                    settings_down|=8;
                    options=options?0:1;
                }
                continue;
            }
            if(options && e.pressed){
                if(e.code==SC_UP)options=options==1?6:options-1;
                if(e.code==SC_DOWN)options=options==6?1:options+1;
                if(e.code==SC_LEFT || e.code==SC_RIGHT)tune(e.code==SC_LEFT?-1:1);
                if(e.code==0x45){
                    brightness=5; hits_vol=music_vol=4; fx_level=2;
                    speed10=10; mute_hits=offset_ms=0;
                }
                continue;
            }
            if(e.code==0x4b || e.code==0x54 || e.code==0x5b){
                unsigned mask=e.code==0x4b?1:e.code==0x54?2:4;
                if(!e.pressed) settings_down&=~mask;
                else if(!(settings_down&mask)){
                    settings_down|=mask;
                    if(page==TITLE){
                        if(mask==1){level=(level+1)%3;select_part(choice);}
                        else if(mask==2 && speed10>8) --speed10;
                        else if(mask==4 && speed10<14) ++speed10;
                    }
                }
                continue;
            }
            if(e.code==0x4d || e.code==0x29) {
                int *flag=e.code==0x4d ? &p_down : &space_down;
                if(*flag==e.pressed) continue;
                *flag=e.pressed;
                if(page==PLAY && e.pressed && (e.code==0x4d || pause_mode==PAUSED)){
                    if(!pause_mode){
                        REG32(AUD_PAUSE)=1;
                        now=chart_clock(REG32(AUD_SONG_MS)+parts[part].base);
                        advance(now,autoplay);
                        pause_mode=PAUSED;
                    }else if(pause_mode==PAUSED){
                        resume_at=time_ms()+3000;
                        pause_mode=COUNTDOWN;
                    }else pause_mode=PAUSED;
                    continue;
                }
            }
            if(e.code==0x21) {
                if(page==RESULT && e.pressed && !c_down) toggle_timing();
                c_down=e.pressed;
                continue;
            }
            if(e.code==0x3a || e.code==0x42 || e.code==0x32 || e.code==0x0d) {
                int *flag=e.code==0x3a ? &m_down : e.code==0x42 ? &k_down :
                          e.code==0x32 ? &b_down : &tab_down;
                if(*flag==e.pressed) continue;
                *flag=e.pressed;
            }
            if (e.pressed && e.code==0x76) goto exit_game;
            if (e.pressed && (e.code==0x32 || (page!=TITLE && e.code==0x0d))) {
                if(page==PLAY || page==FINALE) {
                    REG32(AUD_CTRL)=2;
                    sd_clear();
#ifndef HOST_TEST
                    delay_ms(1); // allow UART stop to finish before a fast restart
#endif
                }
                if(e.code==0x0d) {start=1; break;}
                if(page==TITLE) choice=0;
                page=TITLE; start=0;
                reset_game(); select_part(choice);
                continue;
            }
            if (page==TITLE || page==RESULT) {
                if(e.pressed && page==TITLE) {
                    static const uint8_t section_keys[]={0x16,0x1e,0x26,0x25};
                    for(int i=0;i<4;i++) if(e.code==section_keys[i]) {
                        choice=i+1; select_part(choice);
                    }
                    if(e.code==0x4e) adjust(-1);
                    if(e.code==0x55) adjust(1);
                    if(e.code==0x45) offset_ms=0;
                    if(e.code==0x42) mute_hits=!mute_hits;
                    if(e.code==0x3a) {
                        if(card_mode) {sd_clear(); card_mode=card_error=0; primed=-1;}
                        else {
                            while(MM(1)) {}
                            card_error=4; scene(TITLE,time_ms(),0);
                            card_error=sd_prepare(parts[choice].base);
                            card_mode=!card_error; primed=card_mode ? choice : -1;
                        }
                    }
                }
                if (e.pressed && (e.code==0x29 || e.code==0x5a || e.code==0x1c)) {
                    autoplay=e.code==0x1c;
                    start=1; break;
                }
            } else if (page==PLAY && pause_mode) {
                if(!autoplay) paused_key(e,now);
            } else if (page==PLAY && !autoplay) {
                e.ts-=epoch;
                if ((int32_t)e.ts>=0) {
                    e.ts=chart_clock(e.ts+parts[part].base);
                    key_event(e);
                }
            }
        }
        if (start) {
            reset_game(); select_part(choice);
            manual_play=!autoplay;
            if(card_mode && primed!=choice) {
                card_error=sd_rewind(parts[choice].base);
                card_mode=!card_error;
            }
            primed=-1;
            unsigned command=start_word(choice,card_mode);
            REG32(AUD_CTRL+0x1c)=music_vol|(hits_vol<<4);
            epoch=time_ms();
            REG32(AUD_CTRL)=command;
            page=PLAY;
            start=0;
        }
        if(pause_mode==COUNTDOWN && (int32_t)(time_ms()-resume_at)>=0) {
            epoch=time_ms()-REG32(AUD_SONG_MS);
            REG32(AUD_PAUSE)=0;
            pause_mode=ACTIVE;
        }
        if(pause_mode) {
            if(!MM(1)) scene(PLAY,now,autoplay);
            continue;
        }
        if (page==PLAY || page==FINALE) {
            uint32_t raw=REG32(AUD_SONG_MS)+parts[part].base;
            now=chart_clock(raw);
            advance(now,autoplay);
            if (!part && now>=FINALE_MS) page=FINALE;
            if (raw>=(part ? parts[part].end+600 : SONG_LEN_MS)) {
                REG32(AUD_CTRL)=2;
                page=RESULT;
                record_run();
#ifndef HOST_TEST
                if(!part && !autoplay && first==CHART_N)
                    review_save(judgement,run_score(),best,offset_ms);
#endif
                result_at=time_ms(); result_ms=now=0;
            }
        } else {
            now=time_ms();
            if(page==RESULT) {
                result_ms=now-result_at;
                if(result_ms>2000)result_ms=2000;
                now-=result_at;
            }
        }
        if (!MM(1) && (page!=PLAY || !MM(68))) scene(page,now,autoplay);
    }
exit_game:
    REG32(AUD_CTRL)=2;
    sd_clear();
    gfx_set_mode(0);
}
void game_run(void) { play(0); }
void game_preview(void) { play(1); }

#ifndef HOST_TEST
// Terminal mode keeps VGA on the character plane. Submit real scenes to
// the hidden graphics bank. Exclude VS waiting and chart seek from timing.
void scene_bench(void) {
    static const uint32_t times[]={18500,70108,137570};
    uint32_t elapsed[3];
    reset_game();
    for(int j=0;j<3;j++) {
        advance(times[j],1);
        while(MM(1)) {}
        uint32_t a=REG32(TIMER_CYCLES);
        scene(PLAY,times[j],1);
        elapsed[j]=REG32(TIMER_CYCLES)-a;
    }
    term_puts("  HANABI scene build / 663168 cycles per frame\n");
    for(int j=0;j<3;j++)
        term_printf("  %u ms  %u cycles  %u us\n",times[j],elapsed[j],elapsed[j]/40);
    term_puts("  bench done\n");
}
#endif
