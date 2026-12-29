package com.isugame.isurecord;

import android.Manifest;
import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.DashPathEffect;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.Surface;
import android.view.View;
import android.view.WindowInsets;
import android.widget.AdapterView;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Spinner;
import android.widget.TextView;

import androidx.lifecycle.Lifecycle;
import androidx.lifecycle.LifecycleOwner;
import androidx.lifecycle.LifecycleRegistry;

import java.text.NumberFormat;
import java.util.HashSet;
import java.util.Set;

final class ScoreScanDialog extends Dialog implements LifecycleOwner {
    static final int CAMERA_REQUEST = 127;
    private static final int TARGET = 100_000;

    interface ApplyScores {
        void apply(Integer[] readings, int deposit);
    }

    private final Activity activity;
    private final String[] winds;
    private final Integer[] scores;
    private final Integer[] initialScores;
    private final ApplyScores applyScores;
    private int deposit;
    private final boolean inactivityTimeoutEnabled;
    private final Set<Integer> recognizedPositions = new HashSet<>();
    private final TextView[] scoreViews;
    private final Handler timer = new Handler(Looper.getMainLooper());
    private final Runnable cancelScan = this::dismiss;
    private final NumberFormat numberFormat = NumberFormat.getIntegerInstance();
    private final LifecycleRegistry lifecycle = new LifecycleRegistry(this);
    private ScoreScanCamera camera;
    private ScoreOcr.Table table = ScoreOcr.Table.REX;
    private ScoreOcr.Reading[] currentStable;
    private boolean stopped;
    private boolean permissionRequested;
    private PreviewPane preview;
    private TextView depositLabel;
    private TextView scanStatus;
    private Button minusDeposit;
    private Button apply;
    private Button rescan;

    ScoreScanDialog(Activity activity, String[] winds, Integer[] scores, int deposit,
                    boolean inactivityTimeoutEnabled, ApplyScores applyScores) {
        super(activity, android.R.style.Theme_Material_Light_NoActionBar);
        this.activity = activity;
        this.winds = winds.clone();
        this.scores = scores.clone();
        initialScores = scores.clone();
        this.deposit = deposit;
        this.inactivityTimeoutEnabled = inactivityTimeoutEnabled;
        this.applyScores = applyScores;
        scoreViews = new TextView[scores.length];
        currentStable = new ScoreOcr.Reading[scores.length];
    }

    @Override
    public Lifecycle getLifecycle() {
        return lifecycle;
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        lifecycle.setCurrentState(Lifecycle.State.CREATED);
        LinearLayout layout = new LinearLayout(getContext());
        if (Build.VERSION.SDK_INT >= 30) {
            getWindow().setDecorFitsSystemWindows(false);
            layout.setOnApplyWindowInsetsListener((view, insets) -> {
                android.graphics.Insets safe = insets.getInsets(
                        WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                view.setPadding(safe.left, safe.top, safe.right, safe.bottom);
                return insets;
            });
        }
        preview = new PreviewPane(getContext());
        layout.addView(preview);
        layout.addView(results());
        Configuration configuration = getContext().getResources().getConfiguration();
        split(layout, configuration.screenWidthDp > configuration.screenHeightDp);
        layout.addOnLayoutChangeListener((view, left, top, right, bottom, oldLeft, oldTop, oldRight, oldBottom) -> {
            int width = right - left - layout.getPaddingLeft() - layout.getPaddingRight();
            int height = bottom - top - layout.getPaddingTop() - layout.getPaddingBottom();
            boolean wide = width > height;
            if (wide != (layout.getOrientation() == LinearLayout.HORIZONTAL)) split(layout, wide);
            if (camera != null) camera.setRotation(rotation());
        });
        setContentView(layout);
    }

    @Override
    protected void onStart() {
        super.onStart();
        lifecycle.setCurrentState(Lifecycle.State.STARTED);
        if (!stopped) {
            restartInactivityTimer();
            startCamera();
        }
    }

    void resumeCapture() {
        if (!isShowing() || stopped) return;
        restartInactivityTimer();
        startCamera();
    }

    void suspendCapture() {
        timer.removeCallbacks(cancelScan);
        closeCamera();
        if (!stopped) currentStable = new ScoreOcr.Reading[scores.length];
    }

    @Override
    protected void onStop() {
        suspendCapture();
        lifecycle.setCurrentState(Lifecycle.State.CREATED);
        super.onStop();
    }

    @Override
    public void dismiss() {
        super.dismiss();
        if (lifecycle.getCurrentState().isAtLeast(Lifecycle.State.CREATED)) {
            lifecycle.setCurrentState(Lifecycle.State.DESTROYED);
        }
    }

    void cameraPermissionResult(boolean granted) {
        if (!isShowing()) return;
        if (granted) startCamera();
        else preview.showMessage("설정에서 카메라 접근을 허용해 주세요.");
    }

    private void startCamera() {
        if (camera != null) return;
        if (activity.checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            preview.showMessage("카메라 권한이 필요해요.");
            if (!permissionRequested) {
                permissionRequested = true;
                activity.requestPermissions(new String[]{Manifest.permission.CAMERA}, CAMERA_REQUEST);
            }
            return;
        }
        camera = new ScoreScanCamera(activity, this, new ScoreScanCamera.Listener() {
            @Override public void onFrame(Bitmap frame) { preview.showFrame(frame); }
            @Override public void onReadings(ScoreOcr.Reading[] raw, ScoreOcr.Reading[] stable) {
                preview.showReadings(raw);
                currentStable = stable;
                for (int seat = 0; seat < stable.length; seat++) {
                    if (stable[seat] != null) acceptRecognizedScore(seat, stable[seat].score);
                }
                refreshResults();
            }
            @Override public void onError() { preview.showMessage("후면 카메라를 사용할 수 없어요."); }
        });
        camera.setTable(table);
        camera.start(rotation());
    }

    private int rotation() {
        return preview.getDisplay() == null ? Surface.ROTATION_0 : preview.getDisplay().getRotation();
    }

    private void closeCamera() {
        if (camera != null) {
            camera.close();
            camera = null;
        }
    }

    private void acceptRecognizedScore(int position, int score) {
        scores[position] = score;
        scoreViews[position].setText(scoreText(position));
        scoreViews[position].setTextColor(0xFF146653);
        if (recognizedPositions.add(position)) restartInactivityTimer();
    }

    private void restartInactivityTimer() {
        timer.removeCallbacks(cancelScan);
        if (inactivityTimeoutEnabled && recognizedPositions.size() < scores.length) {
            timer.postDelayed(cancelScan, 10_000);
        }
    }

    private void split(LinearLayout layout, boolean wide) {
        layout.setOrientation(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        for (int i = 0; i < layout.getChildCount(); i++) {
            layout.getChildAt(i).setLayoutParams(new LinearLayout.LayoutParams(wide ? 0 : -1, wide ? -1 : 0, 1));
        }
    }

    private View results() {
        LinearLayout panel = column();
        LinearLayout header = new LinearLayout(getContext());
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(16), 0, dp(8), 0);
        TextView title = label("점수 스캔", 18);
        title.setTypeface(null, Typeface.BOLD);
        header.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
        header.addView(button("닫기", this::dismiss));
        panel.addView(header);

        ScrollView scroll = new ScrollView(getContext());
        LinearLayout content = column();
        content.setPadding(dp(12), 0, dp(12), dp(12));
        content.addView(scoreRow(2));
        content.addView(scoreRow(3, 1));
        content.addView(scoreRow(0));

        Spinner tablePicker = new Spinner(getContext(), Spinner.MODE_DROPDOWN);
        ArrayAdapter<ScoreOcr.Table> tables = new ArrayAdapter<>(getContext(),
                android.R.layout.simple_spinner_dropdown_item, ScoreOcr.Table.values());
        tablePicker.setAdapter(tables);
        tablePicker.setContentDescription("탁자");
        tablePicker.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            @Override public void onItemSelected(AdapterView<?> parent, View view, int position, long id) {
                ScoreOcr.Table selected = ScoreOcr.Table.values()[position];
                if (table == selected) return;
                table = selected;
                restartRecognition();
            }
            @Override public void onNothingSelected(AdapterView<?> parent) {}
        });
        content.addView(tablePicker, -1, -2);

        LinearLayout depositRow = new LinearLayout(getContext());
        depositRow.setGravity(Gravity.CENTER_VERTICAL);
        depositLabel = label("", 15);
        depositRow.addView(depositLabel, new LinearLayout.LayoutParams(0, -2, 1));
        minusDeposit = button("−", () -> {
            deposit -= 1000;
            refreshResults();
        });
        minusDeposit.setContentDescription("공탁금 1,000점 빼기");
        depositRow.addView(minusDeposit, dp(48), dp(44));
        Button plusDeposit = button("+", () -> {
            deposit += 1000;
            refreshResults();
        });
        plusDeposit.setContentDescription("공탁금 1,000점 더하기");
        depositRow.addView(plusDeposit, dp(48), dp(44));
        content.addView(depositRow);

        scanStatus = label("", 14);
        content.addView(scanStatus);
        LinearLayout actions = new LinearLayout(getContext());
        actions.setGravity(Gravity.END);
        rescan = button("다시 스캔", this::restartRecognition);
        actions.addView(rescan);
        apply = button("점수 적용", () -> {
            Integer[] recognized = new Integer[scores.length];
            for (int seat : recognizedPositions) recognized[seat] = scores[seat];
            applyScores.apply(recognized, deposit);
            dismiss();
        });
        actions.addView(apply);
        content.addView(actions);
        refreshResults();
        scroll.addView(content);
        panel.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));
        return panel;
    }

    private void restartRecognition() {
        stopped = false;
        recognizedPositions.clear();
        currentStable = new ScoreOcr.Reading[scores.length];
        System.arraycopy(initialScores, 0, scores, 0, scores.length);
        for (int seat = 0; seat < scores.length; seat++) {
            scoreViews[seat].setText(scoreText(seat));
            scoreViews[seat].setTextColor(0xFF182B25);
        }
        preview.showReadings(new ScoreOcr.Reading[0]);
        if (camera == null) startCamera();
        else camera.setTable(table);
        restartInactivityTimer();
        refreshResults();
    }

    private void refreshResults() {
        int total = deposit;
        boolean complete = true;
        for (ScoreOcr.Reading reading : currentStable) {
            if (reading == null) {
                complete = false;
                break;
            }
            total += reading.score;
        }
        if (complete && total == TARGET && !stopped) {
            stopped = true;
            closeCamera();
        }
        depositLabel.setText("공탁금  " + numberFormat.format(deposit));
        minusDeposit.setEnabled(deposit >= 1000);
        String status = "점수창을 사각형 안에 맞춰 주세요.";
        if (complete) status = "반영 합계  " + numberFormat.format(total) + " / " + numberFormat.format(TARGET);
        scanStatus.setText(status);
        apply.setEnabled(!recognizedPositions.isEmpty());
        rescan.setVisibility(stopped ? View.VISIBLE : View.GONE);
    }

    private View scoreRow(int... positions) {
        LinearLayout row = new LinearLayout(getContext());
        row.setGravity(Gravity.CENTER);
        for (int position : positions) {
            if (position == 1) row.addView(new View(getContext()), dp(16), 1);
            TextView value = label(scoreText(position), 16);
            scoreViews[position] = value;
            value.setGravity(Gravity.CENTER);
            value.setTypeface(null, Typeface.BOLD);
            value.setSingleLine();
            value.setPadding(dp(8), 0, dp(8), 0);
            GradientDrawable surface = new GradientDrawable();
            surface.setColor(0xFFE5E9E8);
            surface.setCornerRadius(dp(8));
            value.setBackground(surface);
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(-2, dp(32));
            params.bottomMargin = dp(6);
            row.addView(value, params);
        }
        return row;
    }

    private String scoreText(int position) {
        Integer score = scores[position];
        return winds[position] + "  " + (score == null ? "—" : numberFormat.format(score));
    }

    private LinearLayout column() {
        LinearLayout layout = new LinearLayout(getContext());
        layout.setOrientation(LinearLayout.VERTICAL);
        return layout;
    }

    private TextView label(String value, int size) {
        TextView text = new TextView(getContext());
        text.setText(value);
        text.setTextSize(size);
        return text;
    }

    private Button button(String title, Runnable action) {
        Button button = new Button(getContext());
        button.setText(title);
        button.setAllCaps(false);
        button.setOnClickListener(view -> action.run());
        return button;
    }

    private int dp(int value) {
        return Math.round(value * getContext().getResources().getDisplayMetrics().density);
    }

    private final class PreviewPane extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
        private final DashPathEffect dashed = new DashPathEffect(new float[]{dp(5), dp(4)}, 0);
        private Bitmap bitmap;
        private ScoreOcr.Reading[] boxes = new ScoreOcr.Reading[0];
        private String message = "카메라를 여는 중…";

        PreviewPane(Context context) {
            super(context);
            setContentDescription("점수판 카메라 프리뷰");
        }

        void showFrame(Bitmap frame) {
            bitmap = frame;
            invalidate();
        }

        void showReadings(ScoreOcr.Reading[] readings) {
            boxes = readings;
            invalidate();
        }

        void showMessage(String text) {
            bitmap = null;
            message = text;
            invalidate();
        }

        @Override
        protected void onDraw(Canvas canvas) {
            canvas.drawColor(0xFF171717);
            if (bitmap == null) {
                paint.setColor(Color.WHITE);
                paint.setTextSize(dp(14));
                paint.setTextAlign(Paint.Align.CENTER);
                canvas.drawText(message, getWidth() / 2f, getHeight() / 2f, paint);
                return;
            }
            float scale = Math.min((float) getWidth() / bitmap.getWidth(), (float) getHeight() / bitmap.getHeight());
            float width = bitmap.getWidth() * scale;
            float height = bitmap.getHeight() * scale;
            float left = (getWidth() - width) / 2;
            float top = (getHeight() - height) / 2;
            RectF display = new RectF(left, top, left + width, top + height);
            paint.setAlpha(255);
            canvas.drawBitmap(bitmap, null, display, paint);
            for (int seat = 0; seat < ScoreOcr.GUIDES.length; seat++) {
                ScoreOcr.Reading reading = seat < boxes.length ? boxes[seat] : null;
                RectF rect = reading == null ? ScoreOcr.GUIDES[seat] : reading.rect;
                paint.setColor(reading == null ? 0xB3FFFFFF : 0xFF44E183);
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeWidth(dp(2));
                paint.setPathEffect(reading == null ? dashed : null);
                canvas.drawRoundRect(left + rect.left * width, top + rect.top * height,
                        left + rect.right * width, top + rect.bottom * height, dp(3), dp(3), paint);
            }
            paint.setPathEffect(null);
            paint.setStyle(Paint.Style.FILL);
        }
    }
}
