#include "ScorePanel.h"
#include <android/bitmap.h>
#include <jni.h>

namespace {
struct Stream {
    int width, height;
    ScorePanel *panel;
};

void putRect(jfloat *dst, ScorePanelRect rect) {
    dst[0] = rect.x;
    dst[1] = rect.y;
    dst[2] = rect.x + rect.width;
    dst[3] = rect.y + rect.height;
}
}

extern "C" JNIEXPORT jint JNICALL
Java_com_isugame_isurecord_PanelCorrection_windowSize(JNIEnv *, jclass) {
    return scorePanelWindow;
}

extern "C" JNIEXPORT void JNICALL
Java_com_isugame_isurecord_PanelCorrection_guides(JNIEnv *env, jclass, jboolean rex, jfloatArray boxes) {
    jfloat rects[16];
    for (int i=0; i<4; ++i) putRect(rects+4*i, scorePanelGuide(rex,i));
    env->SetFloatArrayRegion(boxes,0,16,rects);
}

extern "C" JNIEXPORT void JNICALL
Java_com_isugame_isurecord_PanelCorrection_readDigits(JNIEnv *env, jclass, jobject corrected,
                                                     jboolean rex, jintArray units, jfloatArray boxes) {
    AndroidBitmapInfo info{};
    if (AndroidBitmap_getInfo(env, corrected, &info) || info.format != ANDROID_BITMAP_FORMAT_RGBA_8888) return;
    void *pixels;
    if (AndroidBitmap_lockPixels(env, corrected, &pixels)) return;
    ScorePanelReading readings[4];
    scorePanelRead(static_cast<const uint8_t *>(pixels), info.width, info.height, info.stride, rex, readings);
    AndroidBitmap_unlockPixels(env, corrected);
    jfloat rects[16];
    jint values[4];
    for (int i=0; i<4; ++i) {
        putRect(rects+4*i, readings[i].rect);
        values[i] = readings[i].units;
    }
    env->SetFloatArrayRegion(boxes,0,16,rects);
    env->SetIntArrayRegion(units,0,4,values);
}

extern "C" JNIEXPORT jlong JNICALL
Java_com_isugame_isurecord_PanelCorrection_create(JNIEnv *, jclass, jint w, jint h, jboolean rex) {
    auto panel = scorePanelCreate(w, h, rex);
    if (!panel) return 0;
    return reinterpret_cast<jlong>(new Stream{w, h, panel});
}

extern "C" JNIEXPORT void JNICALL
Java_com_isugame_isurecord_PanelCorrection_destroy(JNIEnv *, jclass, jlong handle) {
    auto stream = reinterpret_cast<Stream *>(handle);
    if (stream) {
        scorePanelDestroy(stream->panel);
        delete stream;
    }
}

extern "C" JNIEXPORT jint JNICALL
Java_com_isugame_isurecord_PanelCorrection_push(JNIEnv *env, jclass, jlong handle,
                                               jobject camera, jobject result) {
    auto stream = reinterpret_cast<Stream *>(handle);
    AndroidBitmapInfo src{}, dst{};
    if (!stream || AndroidBitmap_getInfo(env, camera, &src) || AndroidBitmap_getInfo(env, result, &dst)
        || src.format != ANDROID_BITMAP_FORMAT_RGBA_8888 || dst.format != src.format
        || src.width != dst.width || src.height != dst.height
        || src.width != unsigned(stream->width) || src.height != unsigned(stream->height)
        || dst.stride != 4*dst.width) return -1;
    void *from, *to;
    if (AndroidBitmap_lockPixels(env, camera, &from)) return -1;
    int count = -1;
    if (AndroidBitmap_lockPixels(env, result, &to) == 0) {
        count = scorePanelPush(stream->panel, static_cast<uint8_t *>(from), src.stride,
                               nullptr, static_cast<uint8_t *>(to));
        AndroidBitmap_unlockPixels(env, result);
    }
    AndroidBitmap_unlockPixels(env, camera);
    return count;
}
