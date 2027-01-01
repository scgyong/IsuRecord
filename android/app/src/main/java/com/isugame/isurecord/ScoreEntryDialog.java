package com.isugame.isurecord;

import android.Manifest;
import android.animation.Animator;
import android.animation.AnimatorListenerAdapter;
import android.animation.ValueAnimator;
import android.app.Activity;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.content.res.Configuration;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Build;
import android.os.Bundle;
import android.speech.RecognitionListener;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.animation.DecelerateInterpolator;
import android.widget.Button;
import android.widget.ImageButton;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import java.text.NumberFormat;
import java.util.ArrayList;

final class ScoreEntryDialog extends SeatEditorWindow.EditorDialog {
    interface OnApply {
        void accept(int score, boolean usedRemainder);
    }
    static final int MICROPHONE_REQUEST = 110;
    private static final String[] PLACE_NAMES = {"만 자리", "천 자리", "백 자리"};

    private final Activity activity;
    private final View anchor;
    private final int seat;
    private final String name;
    private final String wind;
    private final Integer remaining;
    private final OnApply onApply;
    private final ScoreEntry entry;
    private final int initialScore;
    private final NumberFormat format = NumberFormat.getIntegerInstance();
    private final DigitColumn[] wheels = new DigitColumn[3];
    private Button sign;
    private TextView voiceStatus;
    private TextView currentScore;
    private ImageButton microphone;
    private SpeechRecognizer recognizer;
    private Integer partialScore;
    private int voiceStartScore;
    private boolean voiceStartNegative;
    private boolean finishing;

    ScoreEntryDialog(Activity activity, View anchor, int seat, String name, String wind, int score,
                     Integer remaining, OnApply onApply) {
        super(activity);
        this.activity = activity;
        this.anchor = anchor;
        this.seat = seat;
        this.name = name;
        this.wind = wind;
        this.remaining = remaining;
        this.onApply = onApply;
        entry = new ScoreEntry(score);
        initialScore = entry.score();
    }

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        boolean landscape = activity.getResources().getConfiguration().orientation == Configuration.ORIENTATION_LANDSCAPE;
        ScrollView scroll = new ScrollView(activity);
        scroll.setFillViewport(landscape);
        LinearLayout layout = new LinearLayout(activity);
        layout.setOrientation(LinearLayout.VERTICAL);
        int verticalPadding = dp(landscape ? 4 : 12);
        layout.setPadding(dp(12), verticalPadding, dp(12), verticalPadding);
        scroll.addView(layout);

        LinearLayout header = row();
        header.addView(createCancelButton(), dp(44), dp(44));
        TextView title = label(name, 22);
        title.setTypeface(null, Typeface.BOLD);
        title.setSingleLine();
        title.setEllipsize(android.text.TextUtils.TruncateAt.END);
        LinearLayout player = row();
        player.addView(SeatEditorWindow.windBadge(activity, wind));
        LinearLayout.LayoutParams titleParams = new LinearLayout.LayoutParams(-2, -2);
        titleParams.leftMargin = dp(4);
        player.addView(title, titleParams);
        player.setGravity(Gravity.CENTER);
        header.addView(player, new LinearLayout.LayoutParams(0, -2, 1));
        header.setMinimumHeight(dp(landscape ? 44 : 54));
        microphone = SeatEditorWindow.microphoneButton(activity);
        microphone.setOnClickListener(view -> {
            if (recognizer != null) finishVoice();
            else requestVoice();
        });
        header.addView(microphone, dp(44), dp(44));
        layout.addView(header);

        LinearLayout wheelPanel = layout;
        LinearLayout keypadPanel = layout;
        if (landscape) {
            LinearLayout panels = row();
            wheelPanel = new LinearLayout(activity);
            wheelPanel.setOrientation(LinearLayout.VERTICAL);
            keypadPanel = new LinearLayout(activity);
            keypadPanel.setOrientation(LinearLayout.VERTICAL);
            panels.addView(wheelPanel, new LinearLayout.LayoutParams(0, -2, 2));
            LinearLayout.LayoutParams keypadParams = new LinearLayout.LayoutParams(0, -2, 3);
            keypadParams.setMarginStart(dp(12));
            keypadParams.height = -1;
            panels.addView(keypadPanel, keypadParams);
            panels.setMinimumHeight(4 * dp(keyRowHeight(true)));
            layout.addView(panels, new LinearLayout.LayoutParams(-1, 0, 1));
        }

        currentScore = label("", 20);
        currentScore.setTypeface(Typeface.MONOSPACE, Typeface.BOLD);
        currentScore.setGravity(Gravity.CENTER);
        currentScore.setSingleLine();
        wheelPanel.addView(currentScore, -1, dp(landscape ? 27 : 38));

        LinearLayout digits = row();
        sign = button("+", () -> {
            clearVoice();
            entry.negative = !entry.negative;
            render();
        });
        digits.addView(sign, dp(44), dp(44));
        for (int i = 0; i < wheels.length; i++) {
            wheels[i] = new DigitColumn(i);
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0, -2, 1);
            params.setMargins(dp(3), 0, dp(3), 0);
            params.height = 3 * dp(WHEEL_ROW_HEIGHT);
            digits.addView(wheels[i], params);
        }
        digits.addView(label("00", 14), dp(24), -2);
        LinearLayout.LayoutParams digitsParams = new LinearLayout.LayoutParams(-1, -2);
        digitsParams.bottomMargin = dp(landscape ? 0 : 14);
        wheelPanel.addView(digits, digitsParams);

        for (int start = 1; start <= 7; start += 3) {
            LinearLayout keys = row();
            for (int digit = start; digit < start + 3; digit++) addKey(keys, numberKey(digit));
            addKeyRow(keypadPanel, keys, landscape);
        }
        LinearLayout keys = row();
        addKey(keys, numberKey(0));
        Button remainder = applyButton(remainderTitle(), () -> {
            if (remaining == null) return;
            entry.setScore(remaining);
            applyScore(true);
        });
        remainder.setEnabled(remaining != null);
        remainder.setContentDescription(remaining == null ? "나머지" : "나머지 " + format.format(remaining) + "점 적용");
        addKey(keys, remainder);
        addKey(keys, applyButton("입력", () -> applyScore(false)));
        addKeyRow(keypadPanel, keys, landscape);
        voiceStatus = label("", 16);
        voiceStatus.setVisibility(View.GONE);
        wheelPanel.addView(voiceStatus);
        SeatEditorWindow.configure(this, anchor, scroll, seat, landscape);
        render();
    }

    private Button numberKey(int digit) {
        return button(Integer.toString(digit), () -> {
            clearVoice();
            if (entry.enter(digit)) applyScore(false);
            else render();
        });
    }

    private String remainderTitle() {
        if (remaining == null || remaining == 25_000) return "나머지";
        if (remaining % 100 == 0) return Integer.toString(remaining / 100);
        return format.format(remaining) + "점";
    }

    private void applyScore(boolean usedRemainder) {
        clearVoice();
        int score = entry.score();
        dismissAfterAnimation(() -> onApply.accept(score, usedRemainder));
    }

    private static final int WHEEL_ROW_HEIGHT = 39;
    static final int KEY_TEXT_SIZE = 19;

    static int keyRowHeight(boolean landscape) {
        return landscape ? 36 : 51;
    }

    private void addKeyRow(LinearLayout layout, LinearLayout keys, boolean landscape) {
        layout.addView(keys, new LinearLayout.LayoutParams(-1, landscape ? 0 : dp(keyRowHeight(false)), landscape ? 1 : 0));
    }

    private void addKey(LinearLayout row, Button key) {
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0, -1, 1);
        params.setMargins(dp(2), 0, dp(2), 0);
        key.setTextSize(KEY_TEXT_SIZE);
        row.addView(key, params);
    }

    private void showVoiceStatus(String status) {
        voiceStatus.setText(status);
        voiceStatus.setVisibility(status.isEmpty() ? View.GONE : View.VISIBLE);
    }

    private void render() {
        setEdited(entry.score() != initialScore || (entry.score() == 0 && entry.negative));
        currentScore.setText(format.format(entry.score()) + " 점");
        sign.setText(entry.negative ? "−" : "+");
        sign.setContentDescription(entry.negative ? "음수, 탭하여 부호 변경" : "양수, 탭하여 부호 변경");
        for (DigitColumn wheel : wheels) wheel.render();
        microphone.setImageResource(recognizer == null ? android.R.drawable.ic_btn_speak_now : R.drawable.ic_editor_stop);
        microphone.setContentDescription(recognizer == null ? "음성으로 점수 입력" : "음성 입력 종료");
    }

    private void requestVoice() {
        if (Build.VERSION.SDK_INT < 31 || !SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)) {
            showVoiceStatus("오프라인 음성 인식을 사용할 수 없어요.");
        } else if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            activity.requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, MICROPHONE_REQUEST);
        } else {
            startVoice();
        }
    }

    void resumeVoiceAfterPermission(boolean granted) {
        if (!isShowing()) return;
        if (granted) requestVoice();
        else showVoiceStatus("마이크 권한이 필요해요.");
    }

    private void startVoice() {
        if (Build.VERSION.SDK_INT < 31) return;
        partialScore = null;
        voiceStartScore = entry.score();
        voiceStartNegative = entry.negative;
        showVoiceStatus("듣는 중…");
        try {
            SpeechRecognizer active = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity);
            recognizer = active;
            render();
            active.setRecognitionListener(new RecognitionListener() {
                @Override public void onReadyForSpeech(Bundle params) {}
                @Override public void onBeginningOfSpeech() {}
                @Override public void onRmsChanged(float rmsdB) {}
                @Override public void onBufferReceived(byte[] buffer) {}
                @Override public void onEndOfSpeech() {}
                @Override public void onEvent(int eventType, Bundle params) {}
                @Override public void onError(int error) {
                    if (recognizer == active) acceptVoice(partialScore);
                }
                @Override public void onResults(Bundle results) {
                    if (recognizer != active) return;
                    acceptVoice(readScore(results, false));
                }
                @Override public void onPartialResults(Bundle results) {
                    if (recognizer != active) return;
                    partialScore = readScore(results, true);
                    if (partialScore != null) {
                        entry.setScore(partialScore);
                        showVoiceStatus(format.format(partialScore) + "점");
                        render();
                    }
                }
            });
            Intent intent = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ko-KR")
                    .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                    .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true);
            active.startListening(intent);
            microphone.postDelayed(() -> {
                if (recognizer == active) finishVoice();
            }, 8000);
        } catch (RuntimeException error) {
            clearVoice();
            showVoiceStatus("음성 인식을 시작할 수 없어요.");
        }
    }

    private Integer readScore(Bundle results, boolean partial) {
        ArrayList<String> transcripts = results.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
        if (transcripts == null) return null;
        for (String transcript : transcripts) {
            Integer value = partial ? ScoreEntry.parsePartial(transcript) : ScoreEntry.parseSpoken(transcript);
            if (value != null) return value;
        }
        return null;
    }

    private void finishVoice() {
        SpeechRecognizer active = recognizer;
        if (active == null || finishing) return;
        finishing = true;
        active.stopListening();
        microphone.postDelayed(() -> {
            if (recognizer == active) acceptVoice(partialScore);
        }, 2000);
    }

    private void acceptVoice(Integer value) {
        clearVoice();
        if (value != null) {
            entry.setScore(value);
        } else {
            entry.setScore(voiceStartScore);
            entry.negative = voiceStartNegative;
        }
        showVoiceStatus(value == null ? "점수를 읽지 못했어요. 숫자로 다시 말해 주세요." : format.format(value) + "점");
        render();
    }

    private void clearVoice() {
        SpeechRecognizer active = recognizer;
        recognizer = null;
        finishing = false;
        if (active != null) active.destroy();
        showVoiceStatus("");
    }

    @Override protected void onStop() {
        clearVoice();
        super.onStop();
    }

    private final class DigitColumn extends View {
        private final int place;
        private final int rowHeight = dp(WHEEL_ROW_HEIGHT);
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final RectF bounds = new RectF();
        private float startY;
        private float position;
        private boolean dragged;
        private ScoreEntry settlingEntry;
        private ValueAnimator animation;

        DigitColumn(int place) {
            super(activity);
            this.place = place;
            setClickable(true);
            setFocusable(true);
        }

        void render() {
            setContentDescription(PLACE_NAMES[place] + " " + entry.digit(place));
            setSelected(entry.focused == place);
            invalidate();
        }

        @Override protected void onDraw(Canvas canvas) {
            boolean focused = entry.focused == place;
            float radius = dp(8);
            bounds.set(0, 0, getWidth(), getHeight());
            paint.setStyle(Paint.Style.FILL);
            paint.setColor(0xFFE5E8E7);
            canvas.drawRoundRect(bounds, radius, radius, paint);

            float midY = getHeight() / 2f;
            paint.setColor(focused ? 0xFFBADDD3 : 0xFFD8DEDC);
            canvas.drawRect(0, midY - rowHeight / 2f, getWidth(), midY + rowHeight / 2f, paint);

            paint.setTextAlign(Paint.Align.CENTER);
            paint.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
            ScoreEntry source = settlingEntry == null ? entry : settlingEntry;
            int nearest = Math.round(position);
            for (int step = nearest - 2; step <= nearest + 2; step++) {
                Integer digit = source.neighbor(place, step);
                if (digit == null) continue;
                float offset = position - step;
                float prominence = Math.max(0, 1 - Math.abs(offset));
                paint.setTextSize((float) ((24 + 6 * prominence) * getResources().getDisplayMetrics().scaledDensity));
                paint.setColor(0xFF182B25);
                paint.setAlpha(Math.round(105 + prominence * 150));
                float baseline = midY + offset * rowHeight - (paint.ascent() + paint.descent()) / 2;
                canvas.drawText(digit.toString(), getWidth() / 2f, baseline, paint);
            }

            float lineWidth = dp(focused ? 3 : 1);
            bounds.inset(lineWidth / 2, lineWidth / 2);
            paint.setStyle(Paint.Style.STROKE);
            paint.setStrokeWidth(lineWidth);
            paint.setColor(focused ? 0xFF0A5245 : 0xFF9AA7A2);
            canvas.drawRoundRect(bounds, radius, radius, paint);
        }

        @Override public boolean onTouchEvent(MotionEvent event) {
            if (animation != null) return true;
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    startY = event.getY();
                    dragged = false;
                    getParent().requestDisallowInterceptTouchEvent(true);
                    clearVoice();
                    entry.focused = place;
                    ScoreEntryDialog.this.render();
                    return true;
                case MotionEvent.ACTION_MOVE:
                    float distance = event.getY() - startY;
                    dragged |= Math.abs(distance) >= dp(3);
                    if (dragged) {
                        position = bounded(distance / rowHeight);
                        invalidate();
                    }
                    return true;
                case MotionEvent.ACTION_UP:
                    if (dragged) {
                        settle(bounded((event.getY() - startY) / rowHeight));
                    } else {
                        float y = event.getY();
                        if (y < rowHeight) settle(1);
                        else if (y >= 2 * rowHeight) settle(-1);
                        else performClick();
                    }
                    return true;
                case MotionEvent.ACTION_CANCEL:
                    settle(0);
                    return true;
                default:
                    return super.onTouchEvent(event);
            }
        }

        private float bounded(float travel) {
            return Math.min(entry.maximumSteps(place), Math.max(entry.minimumSteps(place), travel));
        }

        private void settle(float travel) {
            if (animation != null) return;
            float bounded = bounded(travel);
            int target = (int) Math.copySign(Math.round(Math.abs(bounded)), bounded);
            clearVoice();
            if (position == target) {
                entry.rotate(place, target);
                position = 0;
                ScoreEntryDialog.this.render();
                return;
            }

            settlingEntry = new ScoreEntry(entry.score());
            entry.rotate(place, target);
            animation = ValueAnimator.ofFloat(position, target);
            animation.setDuration(180);
            animation.setInterpolator(new DecelerateInterpolator());
            animation.addUpdateListener(value -> {
                position = (float) value.getAnimatedValue();
                invalidate();
            });
            animation.addListener(new AnimatorListenerAdapter() {
                @Override public void onAnimationEnd(Animator animator) {
                    position = 0;
                    settlingEntry = null;
                    animation = null;
                    render();
                }
            });
            ScoreEntryDialog.this.render();
            animation.start();
        }

        @Override protected void onDetachedFromWindow() {
            if (animation != null) animation.cancel();
            super.onDetachedFromWindow();
        }

        @Override public boolean performClick() {
            super.performClick();
            settle(0);
            return true;
        }

        @Override public void onInitializeAccessibilityNodeInfo(AccessibilityNodeInfo info) {
            super.onInitializeAccessibilityNodeInfo(info);
            info.setScrollable(true);
            if (entry.maximumSteps(place) > 0) info.addAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD);
            if (entry.minimumSteps(place) < 0) info.addAction(AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD);
        }

        @Override public boolean performAccessibilityAction(int action, Bundle arguments) {
            if (action == AccessibilityNodeInfo.ACTION_SCROLL_FORWARD) {
                settle(1);
                return true;
            }
            if (action == AccessibilityNodeInfo.ACTION_SCROLL_BACKWARD) {
                settle(-1);
                return true;
            }
            return super.performAccessibilityAction(action, arguments);
        }
    }

    private LinearLayout row() {
        LinearLayout row = new LinearLayout(activity);
        row.setGravity(Gravity.CENTER_VERTICAL);
        return row;
    }

    private TextView label(String value, int size) {
        TextView text = new TextView(activity);
        text.setText(value);
        text.setTextColor(Color.BLACK);
        text.setTextSize(size);
        return text;
    }

    private Button button(String value, Runnable callback) {
        Button button = new Button(activity);
        button.setAllCaps(false);
        button.setText(value);
        button.setOnClickListener(view -> callback.run());
        return button;
    }

    private Button applyButton(String title, Runnable action) {
        Button button = button(title, action);
        button.setTextColor(Color.WHITE);
        button.setBackgroundTintList(new ColorStateList(
                new int[][]{new int[]{-android.R.attr.state_enabled}, new int[0]},
                new int[]{0xFF869590, 0xFF146653}));
        return button;
    }

    private int dp(int value) {
        return Math.round(value * activity.getResources().getDisplayMetrics().density);
    }
}
