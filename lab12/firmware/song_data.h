#ifndef LAB12_SONG_DATA_H
#define LAB12_SONG_DATA_H
#include <stdint.h>
#define SONG_STEPS 1024
#define SONG_STEP_MS 312
#define SONG_LEN_MS 199380
#define CHART_N 731
extern const uint32_t song_pat0[SONG_STEPS];
extern const uint32_t song_pat1[SONG_STEPS];
extern const uint32_t song_pat2[SONG_STEPS];
extern const uint32_t chart_time[CHART_N];
extern const uint8_t  chart_lane[CHART_N];
extern const uint8_t  chart_type[CHART_N];
extern const uint16_t chart_aux[CHART_N];
extern const uint8_t chart_reverse[CHART_N];
#endif
