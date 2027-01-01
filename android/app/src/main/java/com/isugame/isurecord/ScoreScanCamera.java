package com.isugame.isurecord;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Matrix;
import android.os.SystemClock;
import android.util.Log;
import android.util.Size;

import androidx.camera.core.CameraSelector;
import androidx.camera.core.ImageAnalysis;
import androidx.camera.core.ImageProxy;
import androidx.camera.core.resolutionselector.ResolutionSelector;
import androidx.camera.core.resolutionselector.ResolutionStrategy;
import androidx.camera.lifecycle.ProcessCameraProvider;
import androidx.core.content.ContextCompat;
import androidx.lifecycle.LifecycleOwner;

import com.google.mlkit.vision.common.InputImage;
import com.google.mlkit.vision.text.TextRecognition;
import com.google.mlkit.vision.text.TextRecognizer;
import com.google.mlkit.vision.text.latin.TextRecognizerOptions;

import java.util.concurrent.Executor;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ExecutionException;

final class ScoreScanCamera {
    interface Listener {
        void onFrame(Bitmap frame, Bitmap corrected, int frameCount);
        void onReadings(ScoreOcr.Reading[] raw, ScoreOcr.Reading[] stable);
        void onError();
    }

    private final Context context;
    private final LifecycleOwner owner;
    private final Listener listener;
    private final Executor main;
    private final ExecutorService frames = Executors.newSingleThreadExecutor();
    private final TextRecognizer text = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS);
    private final ScoreOcr ocr = new ScoreOcr();
    private final PanelCorrection correction = new PanelCorrection();
    private ProcessCameraProvider provider;
    private ImageAnalysis analysis;
    private volatile int revision;
    private volatile int panelRevision;
    private volatile boolean closed;
    private volatile ScoreOcr.Table table = ScoreOcr.Table.REX;
    private boolean busy;
    private long lastFrame;
    private long lastAnalysis;

    ScoreScanCamera(Context context, LifecycleOwner owner, Listener listener) {
        this.context = context;
        this.owner = owner;
        this.listener = listener;
        main = ContextCompat.getMainExecutor(context);
    }

    void start(int rotation) {
        var future = ProcessCameraProvider.getInstance(context);
        future.addListener(() -> {
            if (closed) return;
            try {
                provider = future.get();
                analysis = new ImageAnalysis.Builder()
                        .setTargetRotation(rotation)
                        .setResolutionSelector(new ResolutionSelector.Builder()
                                .setResolutionStrategy(new ResolutionStrategy(new Size(1280, 720),
                                        ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER))
                                .build())
                        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                        .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
                        .build();
                analysis.setAnalyzer(frames, this::analyze);
                provider.bindToLifecycle(owner, CameraSelector.DEFAULT_BACK_CAMERA, analysis);
            } catch (InterruptedException error) {
                Thread.currentThread().interrupt();
                listener.onError();
            } catch (ExecutionException | RuntimeException error) {
                Log.w("ScoreScan", "카메라를 열지 못했어요.", error);
                listener.onError();
            }
        }, main);
    }

    boolean setRotation(int rotation) {
        if (analysis != null && analysis.getTargetRotation() != rotation) {
            revision++;
            ocr.clear();
            analysis.setTargetRotation(rotation);
            return true;
        }
        return false;
    }

    void setTable(ScoreOcr.Table table) {
        this.table = table;
        revision++;
        ocr.clear();
    }

    private void analyze(ImageProxy image) {
        long now = SystemClock.elapsedRealtime();
        int generation = revision;
        Bitmap oriented;
        try {
            if (closed || (table == ScoreOcr.Table.JP_COLOR && now - lastFrame < 65)) return;
            lastFrame = now;
            Bitmap bitmap = image.toBitmap();
            int degrees = image.getImageInfo().getRotationDegrees();
            if (degrees == 0) {
                oriented = bitmap;
            } else {
                Matrix rotation = new Matrix();
                rotation.postRotate(degrees);
                oriented = Bitmap.createBitmap(bitmap, 0, 0, bitmap.getWidth(), bitmap.getHeight(), rotation, false);
                bitmap.recycle();
            }
        } catch (RuntimeException error) {
            Log.w("ScoreScan", "분석 프레임을 읽지 못했어요.", error);
            return;
        } finally {
            image.close();
        }
        if (closed || revision != generation) return;
        ScoreOcr.Table current = table;
        Bitmap corrected = correction.process(oriented, generation, now, current);
        int count = correction.count();
        boolean panel = current != ScoreOcr.Table.JP_COLOR;
        boolean ready = !panel || (corrected != null && count == PanelCorrection.WINDOW);
        if (!ready) panelRevision++;
        int reference = panelRevision;
        main.execute(() -> {
            if (closed || revision != generation) return;
            if (!ready) ocr.clear();
            listener.onFrame(oriented, corrected, count);
        });
        if (!ready || closed || busy || now - lastAnalysis < (panel ? 80 : 180)) return;
        lastAnalysis = now;
        if (panel) {
            // General OCR can turn a clipped LED group into a valid-looking
            // number. Keep one source of votes for both segmented displays.
            ScoreOcr.Reading[] readings = PanelCorrection.read(corrected, current);
            main.execute(() -> publish(readings, generation, reference));
            return;
        }
        busy = true;
        text.process(InputImage.fromBitmap(oriented, 0))
                .addOnCompleteListener(main, task -> {
                    if (!closed) frames.execute(() -> busy = false);
                    if (closed || generation != revision || reference != panelRevision || !task.isSuccessful()) return;
                    publish(ScoreOcr.read(task.getResult(), oriented.getWidth(), oriented.getHeight(), current),
                            generation, reference);
                });
    }

    private void publish(ScoreOcr.Reading[] readings, int generation, int reference) {
        if (!closed && revision == generation && panelRevision == reference)
            listener.onReadings(readings, ocr.stabilize(readings, table));
    }

    void close() {
        closed = true;
        if (analysis != null) {
            analysis.clearAnalyzer();
            if (provider != null) provider.unbind(analysis);
        }
        frames.execute(() -> {
            correction.close();
            text.close();
        });
        frames.shutdown();
    }
}
