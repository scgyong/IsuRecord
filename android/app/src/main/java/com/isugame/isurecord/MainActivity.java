package com.isugame.isurecord;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.content.res.Configuration;
import android.os.Build;
import android.util.Log;
import android.view.View;
import android.view.WindowInsets;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.ImageButton;
import android.widget.Button;
import java.time.ZonedDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.HashSet;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.text.NumberFormat;
import java.io.IOException;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class MainActivity extends Activity {
    private static final String[] WINDS = {"東", "南", "西", "北"};
    private static final String[] SEAT_NAMES = {"동가", "남가", "서가", "북가"};
    private static final int TEAL = 0xFF146653;
    private static final int INK = 0xFF182B25;

    private static final int STARTING_SCORE = 25_000;
    private static final int REQUIRED_TOTAL = 100_000;
    private static final String LIVE_REGISTRATION = "live_registration";

    private final List<List<PlayerExtrasDialog.Item>> giftsBySeat = emptyExtras();
    private final List<List<PlayerExtrasDialog.Item>> yakumansBySeat = emptyExtras();

    private static List<List<PlayerExtrasDialog.Item>> emptyExtras() {
        List<List<PlayerExtrasDialog.Item>> seats = new ArrayList<>();
        for (int i = 0; i < WINDS.length; i++) seats.add(new ArrayList<>());
        return seats;
    }

    private final String[] names = {"", "", "", ""};
    private final Integer[] scores = {STARTING_SCORE, STARTING_SCORE, STARTING_SCORE, STARTING_SCORE};
    private final NumberFormat numberFormat = NumberFormat.getIntegerInstance();
    private int east;
    private int deposit;
    private LinearLayout content;
    private FrameLayout root;
    private LinearLayout board;
    private FrameLayout wheelOverlay;
    private ScoreWheelView wheelView;
    private int rightInset;
    private int wheelSeat = -1;
    private int wheelScore;
    private TextView totalLabel;
    private Button registerButton;
    private SharedPreferences settings;
    private boolean liveRegistration;
    private CompletableFuture<Boolean> pendingRegistration;
    private AlertDialog registrationProgress;
    private final TextView[] scoreLabels = new TextView[4];
    private final ExecutorService directoryWorker = Executors.newSingleThreadExecutor();
    private PlayerDirectory directory;
    private PlayerPickerPopup picker;
    private PlayerExtrasDialog extrasDialog;
    private ScoreScanDialog scoreScanDialog;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        directory = new PlayerDirectory(this);
        settings = getSharedPreferences("isurecord_settings", MODE_PRIVATE);
        liveRegistration = settings.getBoolean(LIVE_REGISTRATION, false);
        if (state != null) {
            System.arraycopy(state.getStringArray("names"), 0, names, 0, names.length);
            int[] savedScores = state.getIntArray("scores");
            for (int position = 0; position < scores.length; position++) {
                scores[position] = savedScores[position] == Integer.MIN_VALUE ? null : savedScores[position];
            }
            east = state.getInt("east");
            deposit = state.getInt("deposit");
            for (int seat = 0; seat < names.length; seat++) {
                try {
                    giftsBySeat.set(seat, PlayerExtrasDialog.readItems(new JSONArray(state.getString("gifts" + seat, "[]"))));
                    yakumansBySeat.set(seat, PlayerExtrasDialog.readItems(new JSONArray(state.getString("yakumans" + seat, "[]"))));
                } catch (JSONException error) {
                    Log.w("Mavely", "후원·역만 초안을 복원하지 못했어요.");
                }
            }
        }
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        root = new FrameLayout(this);
        ImageView backdrop = new ImageView(this);
        backdrop.setImageResource(R.drawable.saki_bg);
        backdrop.setScaleType(ImageView.ScaleType.CENTER_CROP);
        backdrop.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        root.addView(backdrop, new FrameLayout.LayoutParams(-1, -1));
        root.addView(scroll, new FrameLayout.LayoutParams(-1, -1));
        root.setOnApplyWindowInsetsListener((view, insets) -> {
            int left, top, right, bottom;
            if (Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets safe = insets.getInsets(
                        WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
                left = safe.left;
                top = safe.top;
                right = safe.right;
                bottom = safe.bottom;
            } else {
                left = insets.getSystemWindowInsetLeft();
                top = insets.getSystemWindowInsetTop();
                right = insets.getSystemWindowInsetRight();
                bottom = insets.getSystemWindowInsetBottom();
            }
            rightInset = right;
            scroll.setPadding(left, top, right, bottom);
            if (wheelView != null) wheelView.setRightInset(right);
            return insets;
        });
        content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(16), dp(16), dp(16), dp(16));
        scroll.addView(content);
        setContentView(root);
        Object retained = getLastNonConfigurationInstance();
        if (retained instanceof PendingRegistration) {
            pendingRegistration = ((PendingRegistration) retained).result;
        }
        render();
        if (pendingRegistration != null) observeRegistration(pendingRegistration);
        if (state != null && state.getBoolean("scoreScanOpen")) openScoreScan();
    }

    private static final class PendingRegistration {
        final CompletableFuture<Boolean> result;

        PendingRegistration(CompletableFuture<Boolean> result) {
            this.result = result;
        }
    }

    @Override
    public Object onRetainNonConfigurationInstance() {
        return pendingRegistration == null ? null : new PendingRegistration(pendingRegistration);
    }

    private View registrationModeLabel() {
        TextView label = label(liveRegistration ? "실제\n등록" : "가상\n등록", 16, true);
        label.setGravity(Gravity.CENTER);
        label.setTextColor(Color.WHITE);
        label.setPadding(dp(8), dp(4), dp(8), dp(4));
        label.setContentDescription(liveRegistration ? "실제등록" : "가상등록");
        label.setBackground(background(liveRegistration ? 0xFFAD331A : 0xFF0A5245, Color.TRANSPARENT, 10));
        return label;
    }

    private View registrationSettingsButton() {
        Button button = control("⚙", "설정");
        button.setTextSize(22);
        button.setBackground(background(Color.WHITE, Color.TRANSPARENT, 10));
        button.setOnClickListener(view -> showRegistrationSettings());
        return button;
    }

    private ImageButton cameraButton() {
        ImageButton button = new ImageButton(this);
        button.setImageResource(android.R.drawable.ic_menu_camera);
        button.setColorFilter(Color.BLACK);
        button.setBackground(background(Color.WHITE, Color.TRANSPARENT, 10));
        button.setContentDescription("점수 스캔");
        button.setOnClickListener(view -> openScoreScan());
        return button;
    }

    private void openScoreScan() {
        if (pendingRegistration != null || wheelSeat >= 0 || scoreScanDialog != null) return;
        if (picker != null) picker.dismiss();
        String[] winds = new String[scores.length];
        for (int seat = 0; seat < winds.length; seat++) {
            winds[seat] = WINDS[(seat - east + WINDS.length) % WINDS.length];
        }
        scoreScanDialog = new ScoreScanDialog(this, winds, scores, deposit, false, (readings, scanDeposit) -> {
            for (int seat = 0; seat < readings.length; seat++) {
                if (readings[seat] != null) scores[seat] = readings[seat];
            }
            deposit = scanDeposit;
            render();
        });
        scoreScanDialog.setOnDismissListener(dialog -> scoreScanDialog = null);
        scoreScanDialog.show();
    }

    private void addCardSide(LinearLayout row, View view, int width, int height) {
        FrameLayout side = new FrameLayout(this);
        if (view != null) side.addView(view, new FrameLayout.LayoutParams(width, height, Gravity.CENTER));
        row.addView(side, new LinearLayout.LayoutParams(0, -1, 0.5f));
    }

    private void showRegistrationSettings() {
        if (pendingRegistration != null || wheelSeat >= 0) return;
        int[] pendingChoice = {liveRegistration ? 1 : 0};
        new AlertDialog.Builder(this).setTitle("설정")
                .setSingleChoiceItems(
                        new String[]{"가상등록 · 서버 전송 없이 성공 처리", "실제등록 · Mavely에 업로드"},
                        pendingChoice[0], (dialog, which) -> pendingChoice[0] = which)
                .setNegativeButton("취소", null)
                .setPositiveButton("저장", (dialog, which) -> {
                    liveRegistration = pendingChoice[0] == 1;
                    settings.edit().putBoolean(LIVE_REGISTRATION, liveRegistration).apply();
                    render();
                }).show();
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (scoreScanDialog != null) scoreScanDialog.resumeCapture();
        directoryWorker.submit(() -> {
            directory.refreshRecent();
            JSONObject latest = directory.latestSeats();
            runOnUiThread(() -> prefillNames(latest));
        });
    }

    @Override
    protected void onStop() {
        if (picker != null) picker.dismiss();
        if (scoreScanDialog != null) scoreScanDialog.suspendCapture();
        super.onStop();
    }

    @Override
    protected void onDestroy() {
        if (extrasDialog != null) extrasDialog.dismiss();
        if (scoreScanDialog != null) scoreScanDialog.dismiss();
        if (registrationProgress != null) registrationProgress.dismiss();
        directoryWorker.shutdownNow();
        super.onDestroy();
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] results) {
        super.onRequestPermissionsResult(requestCode, permissions, results);
        if (requestCode == ScoreScanDialog.CAMERA_REQUEST && scoreScanDialog != null) {
            scoreScanDialog.cameraPermissionResult(results.length > 0 && results[0] == PackageManager.PERMISSION_GRANTED);
        }
        if (requestCode == PlayerExtrasDialog.MICROPHONE_REQUEST && extrasDialog != null && extrasDialog.isShowing()) {
            extrasDialog.resumeVoiceAfterPermission(results.length > 0 && results[0] == PackageManager.PERMISSION_GRANTED);
        }
        if (requestCode == PlayerPickerPopup.MICROPHONE_REQUEST && picker != null) {
            picker.resumeVoiceAfterPermission(results.length > 0 && results[0] == PackageManager.PERMISSION_GRANTED);
        }
    }

    @Override
    protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putBoolean("scoreScanOpen", scoreScanDialog != null && scoreScanDialog.isShowing());
        state.putStringArray("names", names);
        int[] savedScores = new int[scores.length];
        for (int position = 0; position < scores.length; position++) {
            savedScores[position] = scores[position] == null ? Integer.MIN_VALUE : scores[position];
        }
        state.putIntArray("scores", savedScores);
        state.putInt("east", east);
        state.putInt("deposit", deposit);
        for (int seat = 0; seat < names.length; seat++) {
            try {
                state.putString("gifts" + seat, PlayerExtrasDialog.encodeItems(giftsBySeat.get(seat)).toString());
                state.putString("yakumans" + seat, PlayerExtrasDialog.encodeItems(yakumansBySeat.get(seat)).toString());
            } catch (JSONException error) {
                Log.w("Mavely", "후원·역만 초안을 보관하지 못했어요.");
            }
        }
    }

    private void render() {
        content.removeAllViews();
        boolean landscape = landscape();
        content.setOrientation(landscape ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        board = new LinearLayout(this);
        board.setOrientation(LinearLayout.VERTICAL);
        LinearLayout.LayoutParams boardParams = new LinearLayout.LayoutParams(
                landscape ? 0 : -1, landscape ? -2 : 0, landscape ? 2 : 1);
        if (landscape) boardParams.rightMargin = dp(20);
        content.addView(board, boardParams);
        addRow(2);
        addRow(3, 1);
        addRow(0);

        LinearLayout summary = new LinearLayout(this);
        summary.setOrientation(LinearLayout.VERTICAL);
        content.addView(summary, new LinearLayout.LayoutParams(landscape ? 0 : -1, -2, landscape ? 1 : 0));
        summary.addView(label("기록 입력", 22, true), -1, dp(42));

        LinearLayout depositRow = new LinearLayout(this);
        depositRow.setGravity(Gravity.CENTER_VERTICAL);
        depositRow.addView(label("공탁금", 16, false), new LinearLayout.LayoutParams(0, dp(48), 1));
        Button minus = control("−", "공탁금 1,000점 빼기");
        minus.setEnabled(deposit > 0);
        minus.setAlpha(deposit > 0 ? 1f : 0.4f);
        minus.setOnClickListener(view -> { deposit -= 1000; render(); });
        depositRow.addView(minus, dp(44), dp(44));
        TextView amount = label(numberFormat.format(deposit), 16, true);
        amount.setGravity(Gravity.CENTER);
        amount.setPadding(dp(8), 0, dp(8), 0);
        depositRow.addView(amount, -2, dp(44));
        Button plus = control("+", "공탁금 1,000점 더하기");
        plus.setOnClickListener(view -> { deposit += 1000; render(); });
        depositRow.addView(plus, dp(44), dp(44));
        summary.addView(depositRow);

        totalLabel = label("", 16, true);
        summary.addView(totalLabel, -1, dp(40));
        String registerLabel = pendingRegistration != null ? "등록 중…"
                : liveRegistration ? "Mavely에 등록" : "가상등록";
        registerButton = control(registerLabel, registerLabel);
        registerButton.setOnClickListener(view -> register());
        summary.addView(registerButton, -1, dp(48));
        if (liveRegistration && !PlayerDirectory.NETWORK_ENABLED) {
            summary.addView(label("카메라 테스트 중에는 실제등록이 꺼져 있어요.", 13, false));
        }
        updateScores();
    }

    private boolean landscape() {
        return getResources().getConfiguration().orientation == Configuration.ORIENTATION_LANDSCAPE;
    }

    private void addRow(int... positions) {
        LinearLayout row = new LinearLayout(this);
        row.setGravity(Gravity.CENTER);
        int rowHeight = dp(106);
        if (positions.length == 1) row.setPadding(dp(4), 0, dp(4), 0);
        // Matching side columns keep the cards the same width across all rows.
        boolean upper = positions.length == 1 && positions[0] == 2;
        if (positions.length == 1) addCardSide(row, upper ? registrationModeLabel() : null, -2, -2);
        for (int position : positions) {
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0, -1, 1);
            params.setMargins(dp(4), dp(4), dp(4), dp(4));
            row.addView(card(position), params);
        }
        if (positions.length == 1) {
            addCardSide(row, upper ? registrationSettingsButton() : cameraButton(), dp(44), dp(44));
        }
        row.setMinimumHeight(rowHeight);
        board.addView(row, new LinearLayout.LayoutParams(-1, rowHeight, landscape() ? 0 : 1));
    }

    private LinearLayout card(int position) {
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(8), dp(6), dp(8), dp(6));
        card.setBackground(background(0xBFFFFFFF, 0xFFB8B8B8, 12));

        LinearLayout top = new LinearLayout(this);
        top.setGravity(Gravity.CENTER_VERTICAL);
        int windIndex = (position - east + WINDS.length) % WINDS.length;
        String wind = WINDS[windIndex];
        TextView direction = label(wind, 16, true);
        direction.setGravity(Gravity.CENTER);
        direction.setTextColor(position == east ? Color.WHITE : TEAL);
        direction.setBackground(background(position == east ? TEAL : Color.WHITE, TEAL, 6));
        direction.setContentDescription(wind + " 자리, 동가로 지정");
        direction.setOnClickListener(view -> { east = position; render(); });
        top.addView(direction, dp(36), dp(32));

        TextView score = label(scores[position] == null ? "—" : numberFormat.format(scores[position]), 17, true);
        score.setGravity(Gravity.CENTER);
        score.setContentDescription(wind + " 점수 " + score.getText());

        score.setBackground(background(0x24146653, Color.TRANSPARENT, 8));
        scoreLabels[position] = score;
        LinearLayout.LayoutParams scoreParams = new LinearLayout.LayoutParams(0, dp(32), 1);
        scoreParams.leftMargin = dp(8);
        top.addView(score, scoreParams);
        card.addView(top);

        LinearLayout nameRow = new LinearLayout(this);
        nameRow.setGravity(Gravity.CENTER_VERTICAL);
        ImageButton microphone = pickerIcon(android.R.drawable.ic_btn_speak_now, "음성으로 작사 찾기");
        microphone.setOnClickListener(view -> showPicker(position, nameRow, PlayerPickerPopup.Mode.VOICE));
        nameRow.addView(microphone, dp(44), -1);

        TextView name = label(names[position].isEmpty() ? SEAT_NAMES[windIndex] : names[position], 14, false);
        name.setTextColor(TEAL);
        name.setGravity(Gravity.CENTER);
        name.setSingleLine();
        name.setOnClickListener(view -> showPicker(position, nameRow, PlayerPickerPopup.Mode.RECENT));
        nameRow.addView(name, new LinearLayout.LayoutParams(0, -1, 1));

        card.addView(nameRow, new LinearLayout.LayoutParams(-1, 0, 1));
        int gifts = giftsBySeat.get(position).size();
        int yakumans = yakumansBySeat.get(position).size();
        TextView extras = label(gifts == 0 && yakumans == 0 ? "역만 / 후원"
                : "역만 " + yakumans + " / 후원 " + gifts, 12, true);
        extras.setGravity(Gravity.CENTER);
        extras.setSingleLine();
        extras.setTextColor(TEAL);
        extras.setBackground(background(0x24146653, Color.TRANSPARENT, 6));
        extras.setOnClickListener(view -> {
            if (picker != null) picker.dismiss();
            extrasDialog = new PlayerExtrasDialog(this, directory, directoryWorker, name.getText().toString(),
                    giftsBySeat.get(position), yakumansBySeat.get(position), (updatedGifts, updatedYakumans) -> {
                giftsBySeat.set(position, updatedGifts);
                yakumansBySeat.set(position, updatedYakumans);
                render();
            });
            extrasDialog.setOnDismissListener(dialog -> extrasDialog = null);
            extrasDialog.show();
        });
        card.addView(extras, -1, dp(24));
        card.setOnClickListener(view -> showPicker(position, nameRow, PlayerPickerPopup.Mode.RECENT));
        score.setOnClickListener(view -> openWheel(position));
        return card;
    }

    private ImageButton pickerIcon(int drawable, String description) {
        ImageButton button = new ImageButton(this);
        button.setImageResource(drawable);
        button.setColorFilter(TEAL);
        button.setBackground(background(0xFFE2F0EB, Color.TRANSPARENT, 8));
        button.setContentDescription(description);
        return button;
    }

    private void showPicker(int position, LinearLayout anchor, PlayerPickerPopup.Mode mode) {
        if (picker != null) picker.dismiss();
        picker = new PlayerPickerPopup(this, directory, directoryWorker, anchor, position, mode, name -> {
            if (!names[position].isEmpty() && !names[position].equals(name)
                    && (!giftsBySeat.get(position).isEmpty() || !yakumansBySeat.get(position).isEmpty())) {
                new AlertDialog.Builder(this).setTitle("작사를 바꿀까요?")
                        .setMessage("이 작사에게 추가한 후원·역만을 현재 초안에서 지웁니다.")
                        .setNegativeButton("취소", null)
                        .setPositiveButton("변경", (dialog, which) -> {
                            giftsBySeat.get(position).clear();
                            yakumansBySeat.get(position).clear();
                            names[position] = name;
                            render();
                        }).show();
                return;
            }
            names[position] = name;
            render();
        });
        picker.show();
    }

    private void openWheel(int seat) {
        if (picker != null) picker.dismiss();
        if (wheelOverlay != null) return;
        wheelSeat = seat;
        wheelScore = scores[seat] == null ? STARTING_SCORE : scores[seat];
        wheelOverlay = new FrameLayout(this);
        wheelOverlay.setOnClickListener(view -> closeWheel(false));
        root.addView(wheelOverlay, new FrameLayout.LayoutParams(-1, -1));
        int width = Math.round(root.getWidth() * (landscape() ? 0.5f : 0.94f));

        wheelView = new ScoreWheelView(this, wheelScore, value -> {
            wheelScore = value;
            updateScores();
        });
        wheelView.setRightInset(rightInset);
        wheelOverlay.addView(wheelView, new FrameLayout.LayoutParams(width, -1, Gravity.RIGHT));

        LinearLayout controls = new LinearLayout(this);
        controls.setOrientation(LinearLayout.VERTICAL);
        controls.setGravity(Gravity.RIGHT);
        Button cancel = control("취소", "점수 변경 취소");
        cancel.setOnClickListener(view -> closeWheel(false));
        controls.addView(cancel, dp(96), dp(50));
        int wind = (seat - east + WINDS.length) % WINDS.length;
        TextView title = label(names[seat].isEmpty() ? SEAT_NAMES[wind] : names[seat], 17, true);
        title.setTextColor(Color.WHITE);
        title.setGravity(Gravity.RIGHT | Gravity.CENTER_VERTICAL);
        controls.addView(title, -1, dp(48));

        Integer remaining = remainingScore(seat);
        Button remainder = control("나머지", "나머지 점수 계산");
        remainder.setEnabled(remaining != null);
        remainder.setOnClickListener(view -> wheelView.setScore(remaining));
        controls.addView(remainder, dp(96), dp(50));
        Button apply = control("적용", "점수 적용");
        apply.setOnClickListener(view -> closeWheel(true));
        LinearLayout.LayoutParams applyParams = new LinearLayout.LayoutParams(dp(96), dp(50));
        applyParams.topMargin = dp(6);
        controls.addView(apply, applyParams);

        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(-2, -2, Gravity.RIGHT | Gravity.CENTER_VERTICAL);
        params.rightMargin = rightInset + dp(16);
        wheelOverlay.addView(controls, params);
        updateScores();
    }

    private void closeWheel(boolean apply) {
        if (wheelOverlay == null) return;
        if (apply) scores[wheelSeat] = wheelScore;
        root.removeView(wheelOverlay);
        wheelOverlay = null;
        wheelView = null;
        wheelSeat = -1;
        updateScores();
    }

    @Override
    public void onBackPressed() {
        if (wheelOverlay != null) closeWheel(false);
        else super.onBackPressed();
    }

    private Integer remainingScore(int seat) {
        int remaining = REQUIRED_TOTAL - deposit;
        for (int position = 0; position < scores.length; position++) {
            if (position == seat) continue;
            if (scores[position] == null) return null;
            remaining -= scores[position];
        }
        return Math.abs(remaining) <= ScoreWheelView.MAX_SCORE ? remaining : null;
    }

    private void updateScores() {
        for (int position = 0; position < scores.length; position++) {
            Integer value = scores[position];
            if (position == wheelSeat) value = wheelScore;
            scoreLabels[position].setText(value == null ? "—" : numberFormat.format(value));
            int wind = (position - east + WINDS.length) % WINDS.length;
            scoreLabels[position].setContentDescription(WINDS[wind] + " 점수 " + scoreLabels[position].getText());
        }
        Integer total = total(true);
        totalLabel.setText("점수 합계  " + (total == null ? "—" : numberFormat.format(total)));
        registerButton.setEnabled(canRegister());
        registerButton.setAlpha(registerButton.isEnabled() ? 1f : 0.45f);
    }

    private Integer total(boolean preview) {
        int sum = deposit;
        for (int position = 0; position < scores.length; position++) {
            Integer score = scores[position];
            if (preview && position == wheelSeat) score = wheelScore;
            if (score == null) return null;
            sum += score;
        }
        return sum;
    }

    private boolean canRegister() {
        return pendingRegistration == null && wheelSeat < 0
                && (!liveRegistration || PlayerDirectory.NETWORK_ENABLED) && Integer.valueOf(REQUIRED_TOTAL).equals(total(false))
                && !Arrays.stream(scores).allMatch(Integer.valueOf(STARTING_SCORE)::equals);
    }

    private void prefillNames(JSONObject latest) {
        if (isFinishing() || isDestroyed() || latest.length() != WINDS.length
                || !Arrays.stream(names).allMatch(String::isEmpty)) return;
        String[] ordered = new String[names.length];
        Set<String> seen = new HashSet<>();
        for (int position = 0; position < ordered.length; position++) {
            String name = latest.optString(WINDS[(position - east + WINDS.length) % WINDS.length], "");
            if (name.isEmpty() || !seen.add(name)) return;
            ordered[position] = name;
        }
        System.arraycopy(ordered, 0, names, 0, names.length);
        if (picker != null) picker.dismiss();
        closeWheel(false);
        render();
    }

    private void register() {
        if (!canRegister()) return;
        Set<String> seen = new HashSet<>();
        JSONArray orderedNames = new JSONArray();
        JSONArray rates = new JSONArray();
        for (int wind = 0; wind < WINDS.length; wind++) {
            int position = (east + wind) % WINDS.length;
            String name = names[position];
            if (name.isEmpty() || !seen.add(name)) {
                new AlertDialog.Builder(this).setTitle("입력 확인")
                        .setMessage(SEAT_NAMES[wind] + "의 작사를 확인해 주세요.")
                        .setPositiveButton("확인", null).show();
                return;
            }
            orderedNames.put(name);
            rates.put(scores[position] - STARTING_SCORE);
        }
        JSONObject body = new JSONObject();
        try {
            body.put("game_id", JSONObject.NULL);
            body.put("date", ZonedDateTime.now(ZoneId.of("Asia/Seoul"))
                    .format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss", java.util.Locale.ROOT)));
            body.put("deposit", deposit);
            body.put("winds", new JSONArray(Arrays.asList(WINDS)));
            body.put("names", orderedNames);
            body.put("rates", rates);
            body.put("stars", new JSONArray(Arrays.asList(0, 0, 0, 0)));
            JSONArray gifts = new JSONArray();
            JSONArray yakumans = new JSONArray();
            for (int wind = 0; wind < WINDS.length; wind++) {
                int position = (east + wind) % WINDS.length;
                for (PlayerExtrasDialog.Item item : giftsBySeat.get(position)) {
                    gifts.put(new JSONObject().put("name", names[position]).put("giftId", item.id));
                }
                for (PlayerExtrasDialog.Item item : yakumansBySeat.get(position)) {
                    yakumans.put(new JSONObject().put("name", names[position]).put("yakumanId", item.id));
                }
            }
            body.put("gifts", gifts);
            body.put("yakumans", yakumans);
            if (!liveRegistration) Log.i("Mavely", "모의 등록 JSON\n" + body.toString(2));
        } catch (JSONException error) {
            Log.e("Mavely", "등록 데이터 생성 실패", error);
            return;
        }

        if (!liveRegistration) {
            finishRegistration("가상등록 성공", "서버 전송 없이 완료했어요. 등록 JSON은 Logcat에서 확인할 수 있어요.");
            return;
        }

        PlayerDirectory registrationClient = directory;
        pendingRegistration = CompletableFuture.supplyAsync(() -> {
            try {
                return registrationClient.register(body, STARTING_SCORE);
            } catch (IOException | JSONException error) {
                throw new java.util.concurrent.CompletionException(error);
            }
        });
        render();
        observeRegistration(pendingRegistration);
    }

    private void observeRegistration(CompletableFuture<Boolean> registration) {
        registrationProgress = new AlertDialog.Builder(this)
                .setTitle("등록 중…")
                .setMessage("Mavely에 대국을 등록하고 있어요.")
                .setCancelable(false)
                .show();
        registration.whenComplete((receiptSaved, error) -> runOnUiThread(() -> {
            if (isDestroyed() || isFinishing() || isChangingConfigurations()
                    || pendingRegistration != registration) return;
            registrationProgress.dismiss();
            registrationProgress = null;
            pendingRegistration = null;
            if (error != null) {
                render();
                new AlertDialog.Builder(this).setTitle("등록 실패")
                        .setMessage("등록 결과를 확인할 수 없어요. 입력한 내용은 유지했어요.")
                        .setPositiveButton("확인", null).show();
                return;
            }
            finishRegistration("등록 성공", receiptSaved ? "Mavely에 대국을 등록했어요."
                    : "대국은 등록됐지만 수정에 필요한 정보는 저장하지 못했어요.");
        }));
    }

    private void finishRegistration(String title, String message) {
        Arrays.fill(names, "");
        Arrays.fill(scores, STARTING_SCORE);
        giftsBySeat.forEach(List::clear);
        yakumansBySeat.forEach(List::clear);
        deposit = 0;
        render();
        new AlertDialog.Builder(this).setTitle(title)
                .setMessage(message)
                .setPositiveButton("확인", null).show();
    }

    private Button control(String text, String description) {
        Button button = new Button(this);
        button.setText(text);
        button.setContentDescription(description);
        button.setAllCaps(false);
        button.setPadding(0, 0, 0, 0);
        button.setTextColor(TEAL);
        button.setBackground(background(0xFFE2F0EB, Color.TRANSPARENT, 8));
        return button;
    }

    private TextView label(String value, int size, boolean bold) {
        TextView label = new TextView(this);
        label.setText(value);
        label.setTextSize(size);
        label.setTextColor(INK);
        label.setGravity(Gravity.CENTER_VERTICAL);
        if (bold) {
            label.setTypeface(null, Typeface.BOLD);
        }
        return label;
    }

    private GradientDrawable background(int fill, int stroke, int radius) {
        GradientDrawable background = new GradientDrawable();
        background.setColor(fill);
        background.setStroke(dp(1), stroke);
        background.setCornerRadius(dp(radius));
        return background;
    }

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }
}
