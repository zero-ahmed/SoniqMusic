#ifndef SMAudioShim_h
#define SMAudioShim_h

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SM_EQ_BANDS 10
#define SM_FFT_SIZE 1024

typedef enum {
    SMDecoderBackendNone = 0,
    SMDecoderBackendMiniaudio = 1,
    SMDecoderBackendExtAudioFile = 2
} SMDecoderBackend;

bool sm_audio_init(void);
void sm_audio_shutdown(void);
bool sm_audio_load_file(const char *path, double *outDuration, uint32_t *outSampleRate, uint32_t *outChannels);
void sm_audio_play(void);
void sm_audio_pause(void);
bool sm_audio_is_playing(void);
bool sm_audio_did_finish(void);
double sm_audio_get_position(void);
void sm_audio_seek(double seconds);
void sm_audio_set_volume(float volume);

// 10-band Parametric EQ (-12.0 dB to +12.0 dB) + Bass Boost (0.0 to 1.0)
void sm_audio_set_eq_enabled(bool enabled);
void sm_audio_set_eq_band(int bandIndex, float gainDB);
void sm_audio_set_bass_boost(float amount);
void sm_audio_set_volume_booster(bool enabled);

// Copy latest 1024 mono float samples for Accelerate FFT visualization
void sm_audio_copy_fft_samples(float *outSamples, int count);

#ifdef __cplusplus
}
#endif

#endif
