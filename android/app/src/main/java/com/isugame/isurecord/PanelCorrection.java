package com.isugame.isurecord;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;

// Owned by ScoreScanCamera's serial frame executor, including close().
final class PanelCorrection implements AutoCloseable {
    static { System.loadLibrary("score_panel"); }

    static final int WINDOW = windowSize();
    private static native int windowSize();
    private static native void guides(boolean rex, float[] boxes);
    private static native void readDigits(Bitmap corrected, boolean rex, int[] units, float[] boxes);
    private static native long create(int width, int height, boolean rex);
    private static native int push(long handle, Bitmap input, Bitmap output);
    private static native void destroy(long handle);

    private final Paint paint = new Paint(Paint.FILTER_BITMAP_FLAG);
    private Bitmap input;
    private long handle;
    private int revision;
    private long timestamp;
    private int count;

    int count() { return count; }

    private static RectF rect(float[] boxes, int seat) {
        int offset = seat * 4;
        return new RectF(boxes[offset], boxes[offset+1], boxes[offset+2], boxes[offset+3]);
    }

    static RectF[] guides(boolean rex) {
        float[] boxes = new float[16];
        guides(rex, boxes);
        RectF[] guides = new RectF[4];
        for (int seat=0; seat<4; seat++) guides[seat] = rect(boxes, seat);
        return guides;
    }

    static ScoreOcr.Reading[] read(Bitmap corrected, ScoreOcr.Table table) {
        int[] units = new int[4];
        float[] boxes = new float[16];
        readDigits(corrected, table == ScoreOcr.Table.REX, units, boxes);
        ScoreOcr.Reading[] readings = new ScoreOcr.Reading[4];
        for (int seat=0; seat<4; seat++) {
            RectF box = rect(boxes, seat);
            if (!box.isEmpty()) readings[seat] = new ScoreOcr.Reading(units[seat] * 100, box);
        }
        return readings;
    }

    Bitmap process(Bitmap frame, int generation, long now, ScoreOcr.Table table) {
        if (table == ScoreOcr.Table.JP_COLOR) {
            if (handle != 0) close();
            return null;
        }
        int width = Math.min(frame.getWidth(), 800);
        int height = width * 2 / 5;
        if (input == null || width != input.getWidth() || generation != revision || now - timestamp > 250) {
            close();
            input = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
            handle = create(width, height, table == ScoreOcr.Table.REX);
            revision = generation;
        }
        timestamp = now;
        int top = (frame.getHeight() - frame.getWidth() * 2 / 5) / 2;
        Rect region = new Rect(0, top, frame.getWidth(), frame.getHeight() - top);
        new Canvas(input).drawBitmap(frame, region, new Rect(0, 0, width, height), paint);
        Bitmap output = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
        count = push(handle, input, output);
        return count > 0 ? output : null;
    }

    @Override public void close() {
        destroy(handle);
        handle = 0;
        input = null;
        count = 0;
    }
}
