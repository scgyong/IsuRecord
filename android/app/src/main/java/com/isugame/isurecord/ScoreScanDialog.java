package com.isugame.isurecord;

import android.Manifest;
import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.res.ColorStateList;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.DashPathEffect;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.StateListDrawable;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.Surface;
import android.view.View;
import android.view.WindowInsets;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.ScrollView;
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
    private static final int GREEN = 0xFF0A6B57;
    private static final String LAST_TABLE = "scoreScan.lastTable";

    interface ApplyScores {
        void apply(Integer[] readings, int deposit);
    }

    private final Activity activity;
    private final SharedPreferences settings;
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
        settings = activity.getSharedPreferences("isurecord_settings", Context.MODE_PRIVATE);
        String last = settings.getString(LAST_TABLE, "");
        for (ScoreOcr.Table option : ScoreOcr.Table.values()) {
            if (option.name().equals(last)) table = option;
        }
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
            if (camera != null && camera.setRotation(rotation())) {
                preview.clearFrames();
                clearReadings();
                refreshResults();
            }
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
        if (!stopped) {
            preview.clearFrames();
            currentStable = new ScoreOcr.Reading[scores.length];
        }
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
            @Override public void onFrame(Bitmap frame, Bitmap corrected, int count) {
                if (table != ScoreOcr.Table.JP_COLOR && count < PanelCorrection.WINDOW
                        && !recognizedPositions.isEmpty()) {
                    clearReadings();
                    refreshResults();
                }
                preview.showFrame(frame, corrected, count);
            }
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

        content.addView(tablePicker(), -1, dp(48));

        LinearLayout depositRow = new LinearLayout(getContext());
        depositRow.setGravity(Gravity.CENTER_VERTICAL);
        depositRow.setPadding(dp(4), dp(8), dp(4), dp(6));
        TextView caption = label("공탁금", 18);
        depositRow.addView(caption, new LinearLayout.LayoutParams(0, -2, 1));
        minusDeposit = depositButton("−", "공탁금 1,000점 빼기", () -> {
            deposit -= 1000;
            refreshResults();
        });
        depositRow.addView(minusDeposit, dp(48), dp(48));
        depositLabel = label("", 18);
        depositLabel.setGravity(Gravity.CENTER);
        depositLabel.setTypeface(null, Typeface.BOLD);
        depositLabel.setMinWidth(dp(84));
        depositLabel.setPadding(dp(8), 0, dp(8), 0);
        depositRow.addView(depositLabel, -2, dp(48));
        Button plusDeposit = depositButton("+", "공탁금 1,000점 더하기", () -> {
            deposit += 1000;
            refreshResults();
        });
        depositRow.addView(plusDeposit, dp(48), dp(48));
        content.addView(depositRow);

        scanStatus = label("", 14);
        content.addView(scanStatus);
        LinearLayout actions = new LinearLayout(getContext());
        actions.setGravity(Gravity.END);
        rescan = button("다시 스캔", this::restartRecognition);
        actions.addView(rescan);
        apply = button("점수 적용", this::applyAndClose);
        actions.addView(apply);
        content.addView(actions);
        refreshResults();
        scroll.addView(content);
        panel.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));
        return panel;
    }

    private RadioGroup tablePicker() {
        RadioGroup group = new RadioGroup(getContext());
        group.setOrientation(RadioGroup.HORIZONTAL);
        group.setPadding(dp(3), dp(3), dp(3), dp(3));
        group.setBackground(rounded(0xFFE5E9E8, 10));
        group.setContentDescription("탁자");
        int[] checked = {android.R.attr.state_checked};
        for (ScoreOcr.Table option : ScoreOcr.Table.values()) {
            RadioButton segment = new RadioButton(getContext());
            segment.setId(View.generateViewId());
            segment.setTag(option);
            segment.setButtonDrawable(null);
            segment.setGravity(Gravity.CENTER);
            segment.setPadding(0, 0, 0, 0);
            segment.setText(option.title);
            segment.setSingleLine();
            segment.setTextSize(14);
            segment.setTypeface(null, Typeface.BOLD);
            segment.setTextColor(new ColorStateList(new int[][]{checked, {}},
                    new int[]{Color.WHITE, 0xFF182B25}));
            StateListDrawable fill = new StateListDrawable();
            fill.addState(checked, rounded(GREEN, 8));
            fill.addState(new int[0], rounded(Color.TRANSPARENT, 8));
            segment.setBackground(fill);
            group.addView(segment, new RadioGroup.LayoutParams(0, -1, 1));
            if (option == table) group.check(segment.getId());
        }
        group.setOnCheckedChangeListener((row, id) -> {
            if (id == View.NO_ID) return;
            ScoreOcr.Table selected = (ScoreOcr.Table) row.findViewById(id).getTag();
            if (selected == table) return;
            table = selected;
            settings.edit().putString(LAST_TABLE, selected.name()).apply();
            restartRecognition();
        });
        return group;
    }

    private GradientDrawable rounded(int color, int radius) {
        GradientDrawable drawable = new GradientDrawable();
        drawable.setColor(color);
        drawable.setCornerRadius(dp(radius));
        return drawable;
    }

    private Button depositButton(String title, String description, Runnable action) {
        Button button = button(title, action);
        button.setContentDescription(description);
        button.setPadding(0, 0, 0, 0);
        button.setTextSize(24);
        button.setTextColor(Color.WHITE);
        StateListDrawable fill = new StateListDrawable();
        fill.addState(new int[]{android.R.attr.state_pressed}, rounded(0xFF084D40, 8));
        fill.addState(new int[]{android.R.attr.state_enabled}, rounded(GREEN, 8));
        fill.addState(new int[0], rounded(0xFF616665, 8));
        button.setBackground(fill);
        return button;
    }

    private void applyAndClose() {
        if (!isShowing()) return;
        stopped = true;
        closeCamera();
        Integer[] recognized = new Integer[scores.length];
        for (int seat : recognizedPositions) recognized[seat] = scores[seat];
        applyScores.apply(recognized, deposit);
        dismiss();
    }

    private void clearReadings() {
        recognizedPositions.clear();
        currentStable = new ScoreOcr.Reading[scores.length];
        System.arraycopy(initialScores, 0, scores, 0, scores.length);
        for (int seat = 0; seat < scores.length; seat++) {
            scoreViews[seat].setText(scoreText(seat));
            scoreViews[seat].setTextColor(0xFF182B25);
        }
    }

    private void restartRecognition() {
        stopped = false;
        clearReadings();
        preview.clearFrames();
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
            if (table != ScoreOcr.Table.JP_COLOR) {
                applyAndClose();
                return;
            }
            stopped = true;
            closeCamera();
        }
        depositLabel.setText(numberFormat.format(deposit));
        minusDeposit.setEnabled(deposit >= 1000);
        String status = table == ScoreOcr.Table.JP_COLOR ? "점수창을 사각형 안에 맞춰 주세요."
                : "위 화면의 흰 선에 점수판을 맞춰 주세요. 아래 보정 화면에서 읽은 숫자를 초록색으로 표시합니다.";
        if (complete) status = "공탁 포함 합계  " + numberFormat.format(total) + " / " + numberFormat.format(TARGET);
        scanStatus.setText(status);
        apply.setEnabled(!recognizedPositions.isEmpty());
        rescan.setVisibility(recognizedPositions.isEmpty() ? View.GONE : View.VISIBLE);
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
        private final Paint guidePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path rexOutline = new Path();
        private final Path chinaOutline = new Path();
        private final Path chinaWindows = new Path();
        private final Path chinaControls = new Path();
        private final Path rexWindows = new Path();
        private final Path arrow = new Path();
        private final Path shade = new Path();
        private final DashPathEffect dashed = new DashPathEffect(new float[]{dp(5), dp(4)}, 0);
        private Bitmap bitmap;
        private Bitmap corrected;
        private int frameCount;
        private ScoreOcr.Reading[] boxes = new ScoreOcr.Reading[0];
        private String message = "카메라를 여는 중…";

        PreviewPane(Context context) {
            super(context);
            setContentDescription("점수판 카메라 프리뷰");
            guidePaint.setTextAlign(Paint.Align.CENTER);
            guidePaint.setTypeface(Typeface.DEFAULT_BOLD);
            // Same 1000 × 180 faceplates as the SwiftUI live preview.
            chinaOutline.moveTo(0, 180);
            chinaOutline.lineTo(0, 95);
            chinaOutline.quadTo(0, 0, 95, 0);
            chinaOutline.lineTo(905, 0);
            chinaOutline.quadTo(1000, 0, 1000, 95);
            chinaOutline.lineTo(1000, 180);
            chinaOutline.close();
            for (int x : new int[]{164, 396, 597}) {
                chinaWindows.addRoundRect(x, 100, x + 140, 156, 5, 5, Path.Direction.CW);
            }
            chinaWindows.addRoundRect(396, 18, 536, 74, 5, 5, Path.Direction.CW);
            chinaControls.addRoundRect(68, 48, 100, 126, 6, 6, Path.Direction.CW);
            chinaControls.addRoundRect(790, 88, 974, 162, 8, 8, Path.Direction.CW);
            chinaControls.moveTo(882, 88);
            chinaControls.lineTo(882, 162);
            chinaControls.moveTo(790, 125);
            chinaControls.lineTo(974, 125);
            rexOutline.moveTo(0, 180);
            rexOutline.quadTo(23, 18, 170, 12);
            rexOutline.quadTo(500, -12, 830, 12);
            rexOutline.quadTo(977, 18, 1000, 180);
            rexOutline.close();
            rexWindows.addRoundRect(174, 47, 374, 107, 5, 5, Path.Direction.CW);
            rexWindows.addRoundRect(400, 10, 600, 65, 5, 5, Path.Direction.CW);
            rexWindows.addRoundRect(626, 47, 826, 107, 5, 5, Path.Direction.CW);
            rexWindows.addRoundRect(382, 73, 618, 136, 5, 5, Path.Direction.CW);
            rexWindows.addCircle(146, 56, 9, Path.Direction.CW);
            arrow.moveTo(-9, -7);
            arrow.lineTo(9, -7);
            arrow.lineTo(0, 9);
            arrow.close();
        }

        void showFrame(Bitmap frame, Bitmap result, int count) {
            if (count < PanelCorrection.WINDOW && frameCount == PanelCorrection.WINDOW)
                boxes = new ScoreOcr.Reading[0];
            bitmap = frame;
            corrected = result;
            frameCount = count;
            invalidate();
        }

        void clearFrames() {
            boxes = new ScoreOcr.Reading[0];
            message = "카메라를 여는 중…";
            showFrame(null, null, 0);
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

        private void guideLabel(Canvas canvas, String text, float x, float y, float size) {
            guidePaint.setTextSize(size);
            canvas.drawText(text, x, y - (guidePaint.ascent() + guidePaint.descent()) / 2, guidePaint);
        }

        private void drawChinaMarkings(Canvas canvas, float scale) {
            guidePaint.setStrokeWidth(.8f * dp(1) / scale);
            guidePaint.setColor(0x99FFFFFF);
            canvas.drawPath(chinaControls, guidePaint);
            guidePaint.setStyle(Paint.Style.FILL);
            guidePaint.setColor(0xDEFFFFFF);
            guideLabel(canvas, "選手番号カード", 88, 149, 17);
            guideLabel(canvas, "選手", 363, 94, 19);
            guideLabel(canvas, "本家持点", 466, 168, 18);
            guideLabel(canvas, "TOTAL SCORE", 865, 21, 17);
            guideLabel(canvas, "得点差", 836, 106, 17);
            guideLabel(canvas, "選手", 928, 106, 17);
            guideLabel(canvas, "リセット", 836, 143, 16);
            guideLabel(canvas, "成績", 928, 143, 17);
        }

        private void drawRexMarkings(Canvas canvas) {
            guidePaint.setStyle(Paint.Style.FILL);
            guidePaint.setColor(0xDEFFFFFF);
            guideLabel(canvas, "CHECK", 146, 32, 18);
            guideLabel(canvas, "順位", 358, 164, 20);
            guideLabel(canvas, "万", 500, 149, 19);
            guideLabel(canvas, "千", 560, 149, 19);
            guideLabel(canvas, "百", 620, 149, 19);
            guidePaint.setTextSkewX(-.18f);
            guideLabel(canvas, "AMOS", 845, 148, 26);
            guidePaint.setTextSkewX(0);
            for (int i = 0; i < 4; i++) {
                canvas.save();
                canvas.translate(410 + i * 60, 165);
                canvas.rotate(i * 90);
                canvas.drawPath(arrow, guidePaint);
                canvas.restore();
            }
        }

        private void drawPanelGuide(Canvas canvas, RectF display) {
            boolean rex = table == ScoreOcr.Table.REX;
            // Crop the REX faceplate between CHECK and the M of AMOS.
            float visibleWidth = rex ? 740 : 800;
            float centerX = rex ? 480 : 466;
            float scale = display.width() / visibleWidth;
            if (scale <= 0) return;
            canvas.save();
            canvas.clipRect(display);
            canvas.translate(display.centerX() - centerX * scale, display.centerY() - 90 * scale);
            canvas.scale(scale, scale);
            Path outline = rex ? rexOutline : chinaOutline;
            float dx = visibleWidth / 2, dy = display.height() / (2 * scale);
            shade.rewind();
            shade.setFillType(Path.FillType.EVEN_ODD);
            shade.addRect(centerX - dx, 90 - dy, centerX + dx, 90 + dy, Path.Direction.CW);
            shade.addPath(outline);
            guidePaint.setStyle(Paint.Style.FILL);
            guidePaint.setColor(0x2B000000);
            canvas.drawPath(shade, guidePaint);
            guidePaint.setStyle(Paint.Style.STROKE);
            guidePaint.setColor(0x3D000000);
            guidePaint.setStrokeWidth(dp(3) / scale);
            canvas.drawPath(outline, guidePaint);
            guidePaint.setColor(0xD9FFFFFF);
            guidePaint.setStrokeWidth(dp(3) / (2 * scale));
            canvas.drawPath(outline, guidePaint);
            guidePaint.setStrokeWidth(dp(1) / scale);
            guidePaint.setColor(0xC7FFFFFF);
            canvas.drawPath(rex ? rexWindows : chinaWindows, guidePaint);
            if (rex) drawRexMarkings(canvas);
            else drawChinaMarkings(canvas, scale);
            canvas.restore();
        }

        private void drawBoxes(Canvas canvas, RectF display, boolean showMissing) {
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(dp(2));
            for (int seat = 0; seat < ScoreOcr.GUIDES.length; seat++) {
                ScoreOcr.Reading reading = seat < boxes.length ? boxes[seat] : null;
                if (reading == null && !showMissing) continue;
                RectF rect = reading == null ? ScoreOcr.GUIDES[seat] : reading.rect;
                paint.setColor(reading == null ? 0xB3FFFFFF : 0xFF44E183);
                paint.setPathEffect(reading == null ? dashed : null);
                canvas.drawRoundRect(display.left + rect.left * display.width(),
                        display.top + rect.top * display.height(),
                        display.left + rect.right * display.width(),
                        display.top + rect.bottom * display.height(), dp(3), dp(3), paint);
            }
            paint.setPathEffect(null);
            paint.setStyle(Paint.Style.FILL);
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
            boolean split = table != ScoreOcr.Table.JP_COLOR;
            float pane = split ? getHeight() / 2f : getHeight();
            float scale = Math.min((float) getWidth() / bitmap.getWidth(),
                    pane / (split ? bitmap.getWidth() * .4f : bitmap.getHeight()));
            float width = bitmap.getWidth() * scale;
            float height = bitmap.getHeight() * scale;
            float left = (getWidth() - width) / 2;
            float top = (pane - height) / 2;
            RectF display = new RectF(left, top, left + width, top + height);
            paint.setAlpha(255);
            canvas.save();
            canvas.clipRect(0, 0, getWidth(), pane);
            canvas.drawBitmap(bitmap, null, display, paint);
            if (split) drawPanelGuide(canvas, display);
            else drawBoxes(canvas, display, true);
            canvas.restore();
            if (!split) return;
            paint.setColor(Color.WHITE);
            if (corrected != null) {
                float h = width * corrected.getHeight() / corrected.getWidth();
                float y = pane + (pane - h) / 2;
                RectF strip = new RectF(left, y, left + width, y + h);
                canvas.drawBitmap(corrected, null, strip, paint);
                drawBoxes(canvas, strip, false);
            }
            paint.setColor(0x99FFFFFF);
            canvas.drawRect(0, pane, getWidth(), pane + dp(1), paint);
            String label = corrected == null ? "점수판을 맞춰 주세요" :
                    frameCount < PanelCorrection.WINDOW ? "보정 중  " + frameCount + "/" + PanelCorrection.WINDOW : "보정";
            paint.setTextSize(dp(12));
            paint.setTextAlign(Paint.Align.LEFT);
            paint.setColor(0xAA000000);
            canvas.drawRoundRect(dp(6), pane+dp(6), dp(22)+paint.measureText(label), pane+dp(30),
                    dp(5), dp(5), paint);
            paint.setColor(Color.WHITE);
            canvas.drawText(label, dp(14), pane+dp(22), paint);
        }
    }
}
