package com.isugame.isurecord;

import android.app.Activity;
import android.app.Dialog;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import java.text.NumberFormat;
import java.util.HashSet;
import java.util.Set;

final class ScoreScanDialog extends Dialog {
    private final String[] winds;
    private final Integer[] scores;
    private final int deposit;
    private final boolean inactivityTimeoutEnabled;
    private final Set<Integer> recognizedPositions = new HashSet<>();
    private final TextView[] scoreViews;
    private final Handler timer = new Handler(Looper.getMainLooper());
    private final Runnable cancelScan = this::dismiss;
    private final NumberFormat numberFormat = NumberFormat.getIntegerInstance();

    ScoreScanDialog(Activity activity, String[] winds, Integer[] scores, int deposit,
                    boolean inactivityTimeoutEnabled) {
        super(activity, android.R.style.Theme_Material_Light_NoActionBar);
        this.winds = winds.clone();
        this.scores = scores.clone();
        this.deposit = deposit;
        this.inactivityTimeoutEnabled = inactivityTimeoutEnabled;
        scoreViews = new TextView[scores.length];
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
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
        View preview = preview();
        View results = results();
        layout.addView(preview);
        layout.addView(results);
        Configuration configuration = getContext().getResources().getConfiguration();
        split(layout, configuration.screenWidthDp > configuration.screenHeightDp);
        layout.addOnLayoutChangeListener((view, left, top, right, bottom, oldLeft, oldTop, oldRight, oldBottom) -> {
            int width = right - left - layout.getPaddingLeft() - layout.getPaddingRight();
            int height = bottom - top - layout.getPaddingTop() - layout.getPaddingBottom();
            boolean wide = width > height;
            if (wide != (layout.getOrientation() == LinearLayout.HORIZONTAL)) {
                split(layout, wide);
            }
        });
        setContentView(layout);
    }

    @Override
    protected void onStart() {
        super.onStart();
        restartInactivityTimer();
    }

    @Override
    protected void onStop() {
        timer.removeCallbacks(cancelScan);
        super.onStop();
    }

    // Analysis results are delivered on the UI thread.
    void acceptRecognizedScore(int position, int score) {
        if (!isShowing() || position < 0 || position >= scores.length) return;
        scores[position] = score;
        scoreViews[position].setText(scoreText(position));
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

    private View preview() {
        FrameLayout preview = new FrameLayout(getContext());
        preview.setBackgroundColor(0xFF171717);
        TextView message = label("카메라 프리뷰 준비 중", 15);
        message.setTextColor(Color.WHITE);
        preview.addView(message, new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER));
        return preview;
    }

    private View results() {
        LinearLayout panel = column();

        LinearLayout header = new LinearLayout(getContext());
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(16), 0, dp(8), 0);
        TextView title = label("점수 스캔", 18);
        title.setTypeface(null, Typeface.BOLD);
        header.addView(title, new LinearLayout.LayoutParams(0, -2, 1));
        Button close = new Button(getContext());
        close.setText("닫기");
        close.setOnClickListener(view -> dismiss());
        header.addView(close);
        panel.addView(header);

        ScrollView scroll = new ScrollView(getContext());
        LinearLayout content = column();
        content.setPadding(dp(12), 0, dp(12), dp(12));
        content.addView(scoreRow(2));
        content.addView(scoreRow(3, 1));
        content.addView(scoreRow(0));

        TextView depositLabel = label("공탁금  " + numberFormat.format(deposit), 15);
        depositLabel.setGravity(Gravity.CENTER);
        content.addView(depositLabel, -1, dp(34));

        scroll.addView(content);
        panel.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));
        return panel;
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

    private int dp(int value) {
        return Math.round(value * getContext().getResources().getDisplayMetrics().density);
    }
}
