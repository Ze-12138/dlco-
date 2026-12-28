#include "sys.h"
#include "song_data.h"

// The register port holds exactly one 64-bit transfer. No unbounded waits.
#define PORT(i) REG32(0x00370000u+4u*(i))
#define BUSY 1u
#define DONE 2u
#define ERR 4u
#define READY 8u
#define PRESENT 16u
#define UNDERRUN 32u
#define STRIDE 768u
#define SLOTS 9u   // Eight committed songs plus one unpublished work area.
#define SCRATCH 8160u
#define MAGIC 0x484e4200u
typedef struct {uint32_t lo,hi;} Pair;
static uint32_t next,count;
static int failed;

#ifndef REVIEW_MODEL
static int transfer(unsigned index,int write,Pair *v) {
    unsigned guard=8192;
    if((PORT(3)&(PRESENT|READY|BUSY))!=(PRESENT|READY)) return 0;
    PORT(0)=index;
    if(write) {PORT(1)=v->lo; PORT(2)=v->hi;}
    PORT(3)=write?3:1;
    while(--guard){
        unsigned status=PORT(3);
        if(!(status&BUSY) && (status&DONE)){
            if(status&ERR) return 0;
            if(!write){v->lo=PORT(4);v->hi=PORT(5);}
            return 1;
        }
    }
    return 0;
}
#else
static int transfer(unsigned,int,Pair *);
#endif
static unsigned check(unsigned sum,Pair v){
    return ((sum<<7)|(sum>>25)) ^ v.lo ^ (v.hi*0x9e3779b1u);
}

// Low bits: grade, signed head error biased by 181 (zero = no sample).
// Upper word is the event time; include the chart index and key as guards.
void review_save(const uint16_t *events,unsigned score,unsigned combo,int offset){
    if(!(PORT(3)&PRESENT)) return;
    failed=1;
    unsigned base=next*STRIDE;
    Pair info={score,combo|((unsigned)(offset+200)<<16)};
    unsigned sum=check(MAGIC,info);
    if(!transfer(base+1,1,&info)) return;
    for(unsigned i=0;i<CHART_N;i++){
        Pair e={events[i]|((unsigned)chart_lane[i]<<12)|(i<<16),chart_time[i]};
        if(!transfer(base+2+i,1,&e)) return;
        sum=check(sum,e);
    }
    Pair seal={MAGIC|next,sum};
    if(!transfer(base,1,&seal)) return;
    next=(next+1)%SLOTS;
    if(count<8) ++count;
    failed=0;
}

void review_show(int age){
    if(!(PORT(3)&PRESENT)){term_puts("  review needs the DDR2 build\n");return;}
    if(failed) term_puts("  last save failed, showing committed runs only\n");
    if(!count){term_puts("  finish a manual game first\n");return;}
    if(age<1 || (unsigned)age>count){term_printf("  review 1..%u (1 is latest)\n",count);return;}
    unsigned slot=(next+SLOTS-(unsigned)age)%SLOTS,base=slot*STRIDE;
    unsigned hits[5][4]={{0}},n[5]={0},skipped=0,level_id=0;
    int dt[5]={0};
    Pair seal,info;
    if(!transfer(base,0,&seal) || !transfer(base+1,0,&info) || seal.lo!=(MAGIC|slot)) goto bad;
    unsigned sum=check(MAGIC,info);
    for(unsigned i=0;i<CHART_N;i++){
        Pair e;
        if(!transfer(base+2+i,0,&e) || (e.lo>>16)!=i || e.hi!=chart_time[i]) goto bad;
        unsigned key=(e.lo>>12)&15, deviation=(e.lo>>2)&511;
        if(key!=chart_lane[i] || key>=5 || deviation>361) goto bad;
        sum=check(sum,e);
        if(e.lo&0x800){ ++skipped;level_id=e.lo&3;continue; }
        ++hits[key][e.lo&3];
        if(deviation){dt[key]+=(int)deviation-181; ++n[key];}
    }
    if(sum!=seal.hi) goto bad;
    if(skipped) term_printf("  %s / %u notes\n",level_id==1?"EZ 4":"HD 7",CHART_N-skipped);
    term_printf("  DDR2 run %u/%u  score %07u  combo %u  offset %d ms\n",
                (unsigned)age,count,info.lo,info.hi&65535,(int)(info.hi>>16)-200);
    term_puts("  KEY    PERFECT   GOOD   BAD   MISS   TIMED   AVG(ms)\n");
    for(int l=0;l<5;l++){
        term_printf("   %c       %03u     %03u   %03u   %03u    %03u     ",
                    "DFGHJ"[l],hits[l][0],hits[l][1],hits[l][2],hits[l][3],n[l]);
        if(n[l]) term_printf("%d\n",dt[l]/(int)n[l]);
        else term_puts("--\n");
    }
    term_puts("  Negative = early, positive = late. Catches excluded from AVG.\n");
    return;
bad:
    term_puts("  DDR2 history read or integrity failure\n");
}

void ddr_test(void){
    unsigned s=PORT(3);
    if(!(s&PRESENT)){term_puts("  DDR2 unavailable on this build\n");return;}
    if(!(s&READY)){term_puts("  DDR2 still loading\n");return;}
    unsigned t=REG32(TIMER_CYCLES);
    for(int pass=0;pass<2;pass++) for(unsigned i=0;i<32;i++){
        Pair expect={0x55aa55aau^(i*0x01010101u),0xa5f00f5au^(1u<<i)},v=expect;
        if(pass) v.lo=v.hi=0;
        if(!transfer(SCRATCH+i,!pass,&v) || v.lo!=expect.lo || v.hi!=expect.hi){
            term_printf("  DDR2 FAIL pass %d word %u\n",pass,i);return;
        }
    }
    unsigned elapsed=REG32(TIMER_CYCLES)-t;
    term_printf("  DDR2 PASS 32x64 write+read  %u cycles  VGA fault %u\n",
                elapsed,!!(PORT(3)&UNDERRUN));
}
