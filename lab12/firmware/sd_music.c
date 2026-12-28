// Read-only FAT32 / SDHC player. The writable interface only controls
// the SPI engine: no card erase, format or data-write commands.
#include "sys.h"
#include "song_data.h"
#define IO(n) REG32(0x00360000u+(n))
#define BUSY 0x80000000u
#define FAULT 0x60000000u
#define BLOCKS ((SONG_LEN_MS*48u+511u)/512u+48u)
#define LIMIT 256
static struct Run {uint32_t lba,n;} runs[LIMIT];
static unsigned nr,which,offset;
static uint32_t sectors,first_data,fat_start,fat_size,last_cluster,cached;
static unsigned spc;
#ifdef SD_MODEL
extern int model_sector(uint32_t lba);
extern uint32_t model_word(unsigned addr);
#define word(a) model_word(a)
#define sector(a) model_sector(a)
#else
static unsigned xfer(unsigned byte) {
    IO(0)=byte|512; // 400 kHz
    while(IO(0)&BUSY) {}
    return IO(0)&255;
}
static void deselect(void) {xfer(511);}
static int cmd(unsigned n,unsigned a,unsigned crc) {
    deselect(); xfer(255); xfer(64|n);
    for(int j=24;j>=0;j-=8) xfer((a>>j)&255);
    xfer(crc);
    for(int j=0;j<16;j++) {
        unsigned r=xfer(255);
        if(r<128) return r;
    }
    return 255;
}
static int init_card(void) {
    delay_ms(10);
    for(int j=0;j<12;j++) deselect();
    if(cmd(0,0,0x95)!=1 || cmd(8,0x1aa,0x87)!=1) return 0;
    xfer(255); xfer(255);
    if(xfer(255)!=1 || xfer(255)!=0xaa) return 0;
    uint32_t start=time_ms();
    do {
        if(cmd(55,0,1)>1) return 0;
        if(cmd(41,0x40000000,1)==0) {
            if(cmd(58,0,1)!=0) return 0;
            int ocr=xfer(255);
            xfer(255); xfer(255); xfer(255); deselect();
            return (ocr&0xc0)==0xc0;
        }
        delay_ms(1);
    } while(time_ms()-start<1500);
    return 0;
}
static uint32_t word(unsigned addr) {return IO(1024+(addr&~3u));}
static int sector(uint32_t lba) {
    IO(4)=lba;
    while(IO(12)&BUSY) {}
    return !(IO(12)&FAULT);
}
#endif
static unsigned byte_at(unsigned i) {return (word(i)>>(8*(i&3)))&255;}
static unsigned half(unsigned i) {return byte_at(i)|(byte_at(i+1)<<8);}
static int valid(uint32_t c) {return c>=2 && c<=last_cluster;}
static uint32_t locate(uint32_t c) {return first_data+(c-2)*spc;}
static uint32_t next_cluster(uint32_t c) {
    uint32_t s=c/128;
    if(s>=fat_size) return 0;
    if(cached!=s) {
        if(!sector(fat_start+s)) return 0;
        cached=s;
    }
    return word((c&127)*4)&0x0fffffff;
}
static int bpb(void) {
    return half(510)==0xaa55 && half(11)==512 && !half(17) && !half(22) &&
           half(14) && byte_at(16) && byte_at(16)<=2 && word(36);
}
static int mount_music(void) {
    uint32_t base=0,partition=0xffffffffu;
    if(!sector(0) || half(510)!=0xaa55) return 0;
    if(!bpb()) {
        for(unsigned i=446;i<=494;i+=16) {
            unsigned type=byte_at(i+4);
            if(type==0x0b || type==0x0c) {
                base=half(i+8)|(half(i+10)<<16);
                partition=half(i+12)|(half(i+14)<<16);
                break;
            }
        }
        if(!base || !sector(base) || !bpb()) return 0;
    }
    sectors=word(32); spc=byte_at(13);
    if(!spc || spc>128 || (spc&(spc-1)) || sectors>partition || sectors>0xffffffffu-base) return 0;
    fat_size=word(36);
    if(half(14)>=sectors || fat_size>(sectors-half(14))/byte_at(16)) return 0;
    fat_start=base+half(14);
    first_data=fat_start+fat_size*byte_at(16);
    last_cluster=(base+sectors-first_data)/spc+1;
    if(last_cluster>=0xffffff0 || last_cluster/128>=fat_size) return 0;
    uint32_t root=word(44),file=0;
    for(int step=0;step<128 && valid(root) && !file;step++) {
        for(unsigned s=0;s<spc && !file;s++) {
            if(!sector(locate(root)+s)) return 0;
            for(unsigned j=0;j<512;j+=32) {
                if(!byte_at(j)) return 0;
                if(byte_at(j+11)&0x18) continue;
                if(word(j)!=0x414e4148 || word(j+4)!=0x20204942 || (word(j+8)&0xffffff)!=0x4d4350) continue;
                if(word(j+28)!=(BLOCKS+1)*512) return 0;
                file=(half(j+20)<<16)|half(j+26);
                if(!valid(file)) return 0;
                break;
            }
        }
        if(!file) {cached=~0u; root=next_cluster(root);}
    }
    if(!valid(file) || !sector(locate(file)) || word(0)!=0x31424e48 ||
       word(4)!=24000 || word(8)!=SONG_LEN_MS || word(12)!=BLOCKS) return 0;
    nr=0; cached=~0u;
    for(uint32_t left=BLOCKS+1;left;) {
        if(!valid(file)) return 0;
        uint32_t lba=locate(file),n=left<spc ? left : spc;
        if(nr && runs[nr-1].lba+runs[nr-1].n==lba) runs[nr-1].n+=n;
        else {
            if(nr==LIMIT) return 0;
            runs[nr++]=(struct Run){lba,n};
        }
        left-=n;
        file=next_cluster(file);
    }
    if(file<0xffffff8) return 0;
    // First sector is the format descriptor. Never send it to the DAC.
    runs[0].lba++; runs[0].n--;
    return 1;
}
// Starts are multiples of 32 ms: exactly three 512-byte sectors
// per 32 ms at 24 kHz mono s16. Walk the FAT extents, not physical LBAs.
static int locate_cue(unsigned ms) {
    if(ms%32 || ms>=SONG_LEN_MS) return 0;
    which=0; offset=(ms/32)*3;
    while(which<nr && offset>=runs[which].n) {
        offset-=runs[which].n;
        ++which;
    }
    return which<nr;
}
static uint32_t take_lba(void) {
    while(which<nr && offset==runs[which].n) {which++; offset=0;}
    if(which==nr) return 0;
    return runs[which].lba+offset++;
}
#ifndef SD_MODEL
int sd_pump(void) {
    uint32_t status=IO(12);
    if(status&FAULT) return 0;
    if(!(status&BUSY) && (status&16383)<=7936) {
        uint32_t lba=take_lba();
        if(lba) IO(8)=lba;
    }
    return 1;
}
void sd_clear(void) {IO(16)=1;}
int sd_rewind(unsigned start) {
    sd_clear();
    if(!locate_cue(start)) return 2;
    while((IO(12)&16383)<8192) if(!sd_pump()) return 3;
    return 0;
}
int sd_prepare(unsigned start) {
    sd_clear();
    if(!init_card()) {deselect(); return 1;}
    if(!mount_music()) return 2;
    return sd_rewind(start);
}
#endif
