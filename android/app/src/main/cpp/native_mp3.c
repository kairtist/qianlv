//
// LAME 的 JNI 包装。只做「PCM 进、MP3 出」这一件事，
// 解码交给 Java 层的 MediaCodec，这里不碰容器和标签。
//
#include <jni.h>
#include <stdlib.h>
#include <string.h>
#include "lame.h"

typedef struct {
    lame_global_flags *gfp;
    int channels;
} mp3_encoder;

JNIEXPORT jlong JNICALL
Java_cn_yokawa_biyin_Mp3Encoder_nativeCreate(
        JNIEnv *env, jobject thiz,
        jint sampleRate, jint channels, jint bitrate) {
    lame_global_flags *gfp = lame_init();
    if (gfp == NULL) return 0;

    lame_set_in_samplerate(gfp, sampleRate);
    lame_set_num_channels(gfp, channels);
    lame_set_mode(gfp, channels == 1 ? MONO : JOINT_STEREO);
    lame_set_brate(gfp, bitrate);
    lame_set_VBR(gfp, vbr_off);
    // 2 = 较慢但质量最好。手机上转码本来就是后台行为，不在乎多两秒。
    lame_set_quality(gfp, 2);
    lame_set_write_id3tag_automatic(gfp, 0);

    if (lame_init_params(gfp) < 0) {
        lame_close(gfp);
        return 0;
    }

    mp3_encoder *enc = (mp3_encoder *) calloc(1, sizeof(mp3_encoder));
    if (enc == NULL) {
        lame_close(gfp);
        return 0;
    }
    enc->gfp = gfp;
    enc->channels = channels;
    return (jlong) (intptr_t) enc;
}

JNIEXPORT jbyteArray JNICALL
Java_cn_yokawa_biyin_Mp3Encoder_nativeEncode(
        JNIEnv *env, jobject thiz,
        jlong handle, jshortArray pcm, jint samplesPerChannel) {
    mp3_encoder *enc = (mp3_encoder *) (intptr_t) handle;
    if (enc == NULL || samplesPerChannel <= 0) {
        return (*env)->NewByteArray(env, 0);
    }

    jsize len = (*env)->GetArrayLength(env, pcm);
    jshort *buf = (*env)->GetShortArrayElements(env, pcm, NULL);
    if (buf == NULL) return (*env)->NewByteArray(env, 0);

    int capacity = samplesPerChannel * 5 / 4 + 7200;
    unsigned char *out = (unsigned char *) malloc(capacity);
    if (out == NULL) {
        (*env)->ReleaseShortArrayElements(env, pcm, buf, JNI_ABORT);
        return (*env)->NewByteArray(env, 0);
    }

    int written;
    if (enc->channels == 1) {
        written = lame_encode_buffer(enc->gfp, buf, buf, samplesPerChannel, out, capacity);
    } else {
        int frames = len / 2;
        if (frames > samplesPerChannel) frames = samplesPerChannel;
        written = lame_encode_buffer_interleaved(enc->gfp, buf, frames, out, capacity);
    }

    jbyteArray result;
    if (written < 0) {
        written = 0;
    }
    result = (*env)->NewByteArray(env, written);
    if (result != NULL && written > 0) {
        (*env)->SetByteArrayRegion(env, result, 0, written, (const jbyte *) out);
    }

    free(out);
    (*env)->ReleaseShortArrayElements(env, pcm, buf, JNI_ABORT);
    return result;
}

JNIEXPORT jbyteArray JNICALL
Java_cn_yokawa_biyin_Mp3Encoder_nativeFlush(
        JNIEnv *env, jobject thiz, jlong handle) {
    mp3_encoder *enc = (mp3_encoder *) (intptr_t) handle;
    if (enc == NULL) return (*env)->NewByteArray(env, 0);

    unsigned char out[7200];
    int written = lame_encode_flush(enc->gfp, out, sizeof(out));
    if (written < 0) written = 0;

    jbyteArray result = (*env)->NewByteArray(env, written);
    if (result != NULL && written > 0) {
        (*env)->SetByteArrayRegion(env, result, 0, written, (const jbyte *) out);
    }
    return result;
}

JNIEXPORT void JNICALL
Java_cn_yokawa_biyin_Mp3Encoder_nativeClose(
        JNIEnv *env, jobject thiz, jlong handle) {
    mp3_encoder *enc = (mp3_encoder *) (intptr_t) handle;
    if (enc == NULL) return;
    if (enc->gfp != NULL) lame_close(enc->gfp);
    free(enc);
}
