#include "SMAudioShim.h"

#include <math.h>
#include <string.h>
#include <stdlib.h>
#include <pthread.h>
#include <AudioToolbox/AudioToolbox.h>

// Include stb_vorbis before miniaudio so miniaudio automatically enables OGG Vorbis decoding
#include "../Vendor/stb_vorbis.c"

#define MA_NO_RUNTIME_LINKING
#define MINIAUDIO_IMPLEMENTATION
#include "../Vendor/miniaudio.h"

static const float kEQFreqs[SM_EQ_BANDS] = {
    31.0f, 62.0f, 125.0f, 250.0f, 500.0f,
    1000.0f, 2000.0f, 4000.0f, 8000.0f, 16000.0f
};

typedef struct {
    float b0, b1, b2, a1, a2;
    float z1L, z2L, z1R, z2R;
} SMBiquad;

static pthread_mutex_t g_lock = PTHREAD_MUTEX_INITIALIZER;
static ma_device g_device;
static bool g_deviceInited = false;
static bool g_playing = false;
static bool g_finished = false;
static float g_volume = 1.0f;

static SMDecoderBackend g_backend = SMDecoderBackendNone;
static ma_decoder g_maDecoder;
static ExtAudioFileRef g_extFile = NULL;
static AudioStreamBasicDescription g_extClientASBD;
static double g_extFileRate = 48000.0;
static uint64_t g_totalFrames = 0;
static uint64_t g_currentFrame = 0;
static uint32_t g_sampleRate = 44100;
static uint32_t g_channels = 2;

static bool g_eqEnabled = true;
static float g_eqGains[SM_EQ_BANDS] = {0};
static float g_bassBoost = 0.0f;
static bool g_volumeBooster = false;
static float g_envPeak = 0.25f;
static float g_smartGain = 1.0f;
static SMBiquad g_biquads[SM_EQ_BANDS];

static float g_fftRing[SM_FFT_SIZE] = {0};
static uint32_t g_fftWriteIdx = 0;

static void update_biquad(int idx, float sampleRate) {
    float freq = kEQFreqs[idx];
    float gain = g_eqGains[idx];
    if (idx <= 1) {
        gain += g_bassBoost * (idx == 0 ? 7.5f : 5.0f);
    }
    if (fabsf(gain) < 0.05f || freq >= sampleRate * 0.48f) {
        g_biquads[idx].b0 = 1.0f;
        g_biquads[idx].b1 = 0.0f;
        g_biquads[idx].b2 = 0.0f;
        g_biquads[idx].a1 = 0.0f;
        g_biquads[idx].a2 = 0.0f;
        return;
    }

    float A = powf(10.0f, gain / 40.0f);
    float w0 = 2.0f * (float)M_PI * freq / sampleRate;
    float cosw0 = cosf(w0);
    float sinw0 = sinf(w0);
    float Q = 1.41f;
    float alpha = sinw0 / (2.0f * Q);

    float b0 = 1.0f + alpha * A;
    float b1 = -2.0f * cosw0;
    float b2 = 1.0f - alpha * A;
    float a0 = 1.0f + alpha / A;
    float a1 = -2.0f * cosw0;
    float a2 = 1.0f - alpha / A;

    g_biquads[idx].b0 = b0 / a0;
    g_biquads[idx].b1 = b1 / a0;
    g_biquads[idx].b2 = b2 / a0;
    g_biquads[idx].a1 = a1 / a0;
    g_biquads[idx].a2 = a2 / a0;
}

static void update_all_biquads(void) {
    for (int i = 0; i < SM_EQ_BANDS; i++) {
        update_biquad(i, (float)g_sampleRate);
    }
}

static void reset_biquad_states(void) {
    for (int i = 0; i < SM_EQ_BANDS; i++) {
        g_biquads[i].z1L = g_biquads[i].z2L = 0.0f;
        g_biquads[i].z1R = g_biquads[i].z2R = 0.0f;
    }
}

static void data_callback(ma_device *pDevice, void *pOutput, const void *pInput, ma_uint32 frameCount) {
    (void)pDevice;
    (void)pInput;
    float *out = (float *)pOutput;
    memset(out, 0, sizeof(float) * frameCount * 2);

    if (pthread_mutex_trylock(&g_lock) != 0) {
        return;
    }
    if (!g_playing || g_backend == SMDecoderBackendNone) {
        pthread_mutex_unlock(&g_lock);
        return;
    }

    ma_uint64 framesRead = 0;
    if (g_backend == SMDecoderBackendMiniaudio) {
        ma_decoder_read_pcm_frames(&g_maDecoder, out, frameCount, &framesRead);
    } else if (g_backend == SMDecoderBackendExtAudioFile && g_extFile != NULL) {
        AudioBufferList abl;
        abl.mNumberBuffers = 1;
        abl.mBuffers[0].mNumberChannels = 2;
        abl.mBuffers[0].mDataByteSize = frameCount * 2 * sizeof(float);
        abl.mBuffers[0].mData = out;
        UInt32 ioFrames = frameCount;
        if (ExtAudioFileRead(g_extFile, &ioFrames, &abl) == noErr) {
            framesRead = ioFrames;
        }
    }

    g_currentFrame += framesRead;
    if (framesRead < frameCount) {
        g_playing = false;
        g_finished = true;
    }

    // Apply 10-band biquad EQ + volume + feed FFT ring buffer
    for (ma_uint64 i = 0; i < framesRead; i++) {
        float chL = out[i * 2];
        float chR = out[i * 2 + 1];

        if (g_eqEnabled) {
            for (int b = 0; b < SM_EQ_BANDS; b++) {
                SMBiquad *q = &g_biquads[b];
                float yL = q->b0 * chL + q->z1L;
                q->z1L = q->b1 * chL - q->a1 * yL + q->z2L;
                q->z2L = q->b2 * chL - q->a2 * yL;
                chL = yL;

                float yR = q->b0 * chR + q->z1R;
                q->z1R = q->b1 * chR - q->a1 * yR + q->z2R;
                q->z2R = q->b2 * chR - q->a2 * yR;
                chR = yR;
            }
        }

        // Smart 150% volume booster: lifts quiet tracks up to 1.5x with soft-limiting
        if (g_volumeBooster) {
            float absMax = fmaxf(fabsf(chL), fabsf(chR));
            if (absMax > g_envPeak) {
                g_envPeak += (absMax - g_envPeak) * 0.01f;
            } else {
                g_envPeak += (absMax - g_envPeak) * 0.0002f;
            }
            float desired = 0.42f / fmaxf(0.10f, g_envPeak);
            if (desired < 1.0f) desired = 1.0f;
            if (desired > 1.5f) desired = 1.5f;
            g_smartGain += (desired - g_smartGain) * 0.002f;
            chL *= g_smartGain;
            chR *= g_smartGain;
            // Soft limiter keeps signal safely inside [-0.98, 0.98] without harsh clipping
            if (fabsf(chL) > 0.85f) chL = copysignf(0.85f + 0.13f * tanhf((fabsf(chL) - 0.85f) / 0.13f), chL);
            if (fabsf(chR) > 0.85f) chR = copysignf(0.85f + 0.13f * tanhf((fabsf(chR) - 0.85f) / 0.13f), chR);
        }

        chL *= g_volume;
        chR *= g_volume;
        if (chL > 1.0f) chL = 1.0f; else if (chL < -1.0f) chL = -1.0f;
        if (chR > 1.0f) chR = 1.0f; else if (chR < -1.0f) chR = -1.0f;
        out[i * 2] = chL;
        out[i * 2 + 1] = chR;

        g_fftRing[g_fftWriteIdx % SM_FFT_SIZE] = 0.5f * (chL + chR);
        g_fftWriteIdx++;
    }

    pthread_mutex_unlock(&g_lock);
}

static void close_current_decoder_locked(void) {
    g_playing = false;
    g_finished = false;
    g_currentFrame = 0;
    g_totalFrames = 0;
    if (g_backend == SMDecoderBackendMiniaudio) {
        ma_decoder_uninit(&g_maDecoder);
    } else if (g_backend == SMDecoderBackendExtAudioFile && g_extFile != NULL) {
        ExtAudioFileDispose(g_extFile);
        g_extFile = NULL;
    }
    g_backend = SMDecoderBackendNone;
    memset(g_fftRing, 0, sizeof(g_fftRing));
}

static bool open_device_locked(void) {
    if (g_deviceInited) return true;

    ma_device_config cfg = ma_device_config_init(ma_device_type_playback);
    cfg.playback.format = ma_format_f32;
    cfg.playback.channels = 2;
    cfg.sampleRate = 48000;
    cfg.dataCallback = data_callback;

    if (ma_device_init(NULL, &cfg, &g_device) != MA_SUCCESS) {
        return false;
    }
    g_deviceInited = true;
    g_sampleRate = g_device.sampleRate > 0 ? g_device.sampleRate : 48000;
    return true;
}

bool sm_audio_init(void) {
    pthread_mutex_lock(&g_lock);
    bool ok = open_device_locked();
    update_all_biquads();
    pthread_mutex_unlock(&g_lock);
    return ok;
}

void sm_audio_shutdown(void) {
    pthread_mutex_lock(&g_lock);
    close_current_decoder_locked();
    bool wasInited = g_deviceInited;
    g_deviceInited = false;
    pthread_mutex_unlock(&g_lock);
    if (wasInited) {
        ma_device_uninit(&g_device);
    }
}

bool sm_audio_load_file(const char *path, double *outDuration, uint32_t *outSampleRate, uint32_t *outChannels) {
    if (!path) return false;
    pthread_mutex_lock(&g_lock);
    open_device_locked();
    close_current_decoder_locked();
    reset_biquad_states();
    g_envPeak = 0.25f;
    g_smartGain = 1.0f;

    uint32_t targetRate = g_deviceInited && g_device.sampleRate > 0 ? g_device.sampleRate : 48000;
    g_sampleRate = targetRate;

    // Decode & automatically resample to targetRate via miniaudio (MP3, FLAC, WAV, OGG Vorbis)
    ma_decoder_config decCfg = ma_decoder_config_init(ma_format_f32, 2, targetRate);
    if (ma_decoder_init_file(path, &decCfg, &g_maDecoder) == MA_SUCCESS) {
        g_backend = SMDecoderBackendMiniaudio;
        g_channels = g_maDecoder.outputChannels > 0 ? g_maDecoder.outputChannels : 2;
        ma_uint64 len = 0;
        ma_decoder_get_length_in_pcm_frames(&g_maDecoder, &len);
        g_totalFrames = len;
    } else {
        // Fallback to CoreAudio ExtAudioFile (M4A, AAC, ALAC, AIFF, CAF) resampled to targetRate
        CFStringRef cfPath = CFStringCreateWithCString(kCFAllocatorDefault, path, kCFStringEncodingUTF8);
        CFURLRef url = CFURLCreateWithFileSystemPath(kCFAllocatorDefault, cfPath, kCFURLPOSIXPathStyle, false);
        OSStatus st = ExtAudioFileOpenURL(url, &g_extFile);
        if (cfPath) CFRelease(cfPath);
        if (url) CFRelease(url);

        if (st == noErr && g_extFile != NULL) {
            AudioStreamBasicDescription fileASBD = {0};
            UInt32 propSize = sizeof(fileASBD);
            ExtAudioFileGetProperty(g_extFile, kExtAudioFileProperty_FileDataFormat, &propSize, &fileASBD);
            g_channels = (fileASBD.mChannelsPerFrame > 0) ? (uint32_t)fileASBD.mChannelsPerFrame : 2;

            SInt64 fileFrames = 0;
            propSize = sizeof(fileFrames);
            ExtAudioFileGetProperty(g_extFile, kExtAudioFileProperty_FileLengthFrames, &propSize, &fileFrames);
            double fileRate = (fileASBD.mSampleRate > 0) ? fileASBD.mSampleRate : (double)targetRate;
            g_extFileRate = fileRate;
            g_totalFrames = (fileFrames > 0) ? (uint64_t)((double)fileFrames * ((double)targetRate / fileRate)) : 0;

            memset(&g_extClientASBD, 0, sizeof(g_extClientASBD));
            g_extClientASBD.mSampleRate = targetRate;
            g_extClientASBD.mFormatID = kAudioFormatLinearPCM;
            g_extClientASBD.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
            g_extClientASBD.mBytesPerPacket = 8;
            g_extClientASBD.mFramesPerPacket = 1;
            g_extClientASBD.mBytesPerFrame = 8;
            g_extClientASBD.mChannelsPerFrame = 2;
            g_extClientASBD.mBitsPerChannel = 32;
            ExtAudioFileSetProperty(g_extFile, kExtAudioFileProperty_ClientDataFormat, sizeof(g_extClientASBD), &g_extClientASBD);
            g_backend = SMDecoderBackendExtAudioFile;
        }
    }

    if (g_backend == SMDecoderBackendNone) {
        pthread_mutex_unlock(&g_lock);
        return false;
    }

    update_all_biquads();

    double dur = (g_sampleRate > 0) ? ((double)g_totalFrames / (double)g_sampleRate) : 0.0;
    if (outDuration) *outDuration = dur;
    if (outSampleRate) *outSampleRate = g_sampleRate;
    if (outChannels) *outChannels = g_channels;
    pthread_mutex_unlock(&g_lock);
    return true;
}

void sm_audio_play(void) {
    pthread_mutex_lock(&g_lock);
    if (g_backend != SMDecoderBackendNone) {
        g_playing = true;
        g_finished = false;
        if (g_deviceInited && !ma_device_is_started(&g_device)) {
            ma_device_start(&g_device);
        }
    }
    pthread_mutex_unlock(&g_lock);
}

void sm_audio_pause(void) {
    pthread_mutex_lock(&g_lock);
    g_playing = false;
    pthread_mutex_unlock(&g_lock);
}

bool sm_audio_is_playing(void) {
    pthread_mutex_lock(&g_lock);
    bool p = g_playing;
    pthread_mutex_unlock(&g_lock);
    return p;
}

bool sm_audio_did_finish(void) {
    pthread_mutex_lock(&g_lock);
    bool f = g_finished;
    pthread_mutex_unlock(&g_lock);
    return f;
}

double sm_audio_get_position(void) {
    pthread_mutex_lock(&g_lock);
    double pos = (g_sampleRate > 0) ? ((double)g_currentFrame / (double)g_sampleRate) : 0.0;
    pthread_mutex_unlock(&g_lock);
    return pos;
}

void sm_audio_seek(double seconds) {
    pthread_mutex_lock(&g_lock);
    if (g_backend != SMDecoderBackendNone && g_sampleRate > 0) {
        if (seconds < 0) seconds = 0;
        uint64_t target = (uint64_t)(seconds * (double)g_sampleRate);
        if (g_totalFrames > 0 && target > g_totalFrames) target = g_totalFrames;

        if (g_backend == SMDecoderBackendMiniaudio) {
            ma_decoder_seek_to_pcm_frame(&g_maDecoder, (ma_uint64)target);
        } else if (g_backend == SMDecoderBackendExtAudioFile && g_extFile != NULL) {
            SInt64 fileTarget = (SInt64)(seconds * (g_extFileRate > 0 ? g_extFileRate : (double)g_sampleRate));
            ExtAudioFileSeek(g_extFile, fileTarget);
        }
        g_currentFrame = target;
        g_finished = false;
        reset_biquad_states();
    }
    pthread_mutex_unlock(&g_lock);
}

void sm_audio_set_volume(float volume) {
    pthread_mutex_lock(&g_lock);
    g_volume = volume < 0.0f ? 0.0f : (volume > 1.0f ? 1.0f : volume);
    pthread_mutex_unlock(&g_lock);
}

void sm_audio_set_eq_enabled(bool enabled) {
    pthread_mutex_lock(&g_lock);
    g_eqEnabled = enabled;
    pthread_mutex_unlock(&g_lock);
}

void sm_audio_set_eq_band(int bandIndex, float gainDB) {
    if (bandIndex < 0 || bandIndex >= SM_EQ_BANDS) return;
    pthread_mutex_lock(&g_lock);
    g_eqGains[bandIndex] = gainDB;
    update_biquad(bandIndex, (float)g_sampleRate);
    pthread_mutex_unlock(&g_lock);
}

void sm_audio_set_bass_boost(float amount) {
    pthread_mutex_lock(&g_lock);
    g_bassBoost = amount < 0.0f ? 0.0f : (amount > 1.0f ? 1.0f : amount);
    update_biquad(0, (float)g_sampleRate);
    update_biquad(1, (float)g_sampleRate);
    pthread_mutex_unlock(&g_lock);
}

void sm_audio_set_volume_booster(bool enabled) {
    pthread_mutex_lock(&g_lock);
    g_volumeBooster = enabled;
    pthread_mutex_unlock(&g_lock);
}

void sm_audio_copy_fft_samples(float *outSamples, int count) {
    if (!outSamples || count <= 0) return;
    if (count > SM_FFT_SIZE) count = SM_FFT_SIZE;
    uint32_t widx = g_fftWriteIdx;
    uint32_t start = (widx - (uint32_t)count) % SM_FFT_SIZE;
    for (int i = 0; i < count; i++) {
        outSamples[i] = g_fftRing[(start + (uint32_t)i) % SM_FFT_SIZE];
    }
}
