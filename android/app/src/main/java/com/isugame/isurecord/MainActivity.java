package com.isugame.isurecord;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.text.InputType;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.ImageButton;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.text.NumberFormat;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class MainActivity extends Activity {
    private static final String[] WINDS = {"東", "南", "西", "北"};
    private static final String[] SEAT_NAMES = {"동가", "남가", "서가", "북가"};
    private static final int TEAL = 0xFF146653;
    private static final int INK = 0xFF182B25;

    private final String[] names = {"", "", "", ""};
    private final Integer[] scores = new Integer[4];
    private final NumberFormat numberFormat = NumberFormat.getIntegerInstance();
    private int east;
    private int deposit;
    private LinearLayout content;
    private final ExecutorService directoryWorker = Executors.newSingleThreadExecutor();
    private PlayerDirectory directory;
    private PlayerPickerPopup picker;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        directory = new PlayerDirectory(this);
        if (state != null) {
            System.arraycopy(state.getStringArray("names"), 0, names, 0, names.length);
            int[] savedScores = state.getIntArray("scores");
            for (int position = 0; position < scores.length; position++) {
                scores[position] = savedScores[position] == Integer.MIN_VALUE ? null : savedScores[position];
            }
            east = state.getInt("east");
            deposit = state.getInt("deposit");
        }
        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setFitsSystemWindows(true);
        scroll.setBackgroundColor(0xFFF1F6F3);
        content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(16), dp(16), dp(16), dp(16));
        scroll.addView(content);
        setContentView(scroll);
        render();
    }

    @Override
    protected void onResume() {
        super.onResume();
        directoryWorker.submit(directory::refresh);
    }

    @Override
    protected void onStop() {
        if (picker != null) picker.dismiss();
        super.onStop();
    }

    @Override
    protected void onDestroy() {
        directoryWorker.shutdownNow();
        super.onDestroy();
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] results) {
        super.onRequestPermissionsResult(requestCode, permissions, results);
        if (requestCode == PlayerPickerPopup.MICROPHONE_REQUEST && picker != null) {
            picker.resumeVoiceAfterPermission(results.length > 0 && results[0] == PackageManager.PERMISSION_GRANTED);
        }
    }

    @Override
    protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putStringArray("names", names);
        int[] savedScores = new int[scores.length];
        for (int position = 0; position < scores.length; position++) {
            savedScores[position] = scores[position] == null ? Integer.MIN_VALUE : scores[position];
        }
        state.putIntArray("scores", savedScores);
        state.putInt("east", east);
        state.putInt("deposit", deposit);
    }

    private void render() {
        content.removeAllViews();
        content.addView(label("새 대국", 24, true));
        addRow(2);
        addRow(3, 1);
        addRow(0);
        content.addView(label("점수 합계  " + total(), 16, true));

        LinearLayout depositRow = new LinearLayout(this);
        depositRow.setGravity(Gravity.CENTER_VERTICAL);
        depositRow.addView(label("공탁금", 16, false),
                new LinearLayout.LayoutParams(0, dp(48), 1));
        Button minus = new Button(this);
        minus.setText("−");
        minus.setContentDescription("공탁금 1,000점 빼기");
        minus.setEnabled(deposit > 0);
        minus.setOnClickListener(view -> { deposit -= 1000; render(); });
        depositRow.addView(minus, dp(48), dp(48));
        depositRow.addView(label(numberFormat.format(deposit), 16, true));
        Button plus = new Button(this);
        plus.setText("+");
        plus.setContentDescription("공탁금 1,000점 더하기");
        plus.setOnClickListener(view -> { deposit += 1000; render(); });
        depositRow.addView(plus, dp(48), dp(48));
        content.addView(depositRow);
    }

    private void addRow(int... positions) {
        LinearLayout row = new LinearLayout(this);
        row.setGravity(Gravity.CENTER);
        for (int position : positions) {
            LinearLayout.LayoutParams params = positions.length == 1
                    ? new LinearLayout.LayoutParams(dp(156), ViewGroup.LayoutParams.WRAP_CONTENT)
                    : new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1);
            params.setMargins(dp(4), dp(5), dp(4), dp(5));
            row.addView(card(position), params);
        }
        content.addView(row, ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
    }

    private LinearLayout card(int position) {
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(8), dp(6), dp(8), dp(6));
        card.setBackground(background(Color.WHITE, 0xFFD2E0D9, 12));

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
        top.addView(direction, dp(44), dp(44));

        TextView score = label(scores[position] == null ? "—" : numberFormat.format(scores[position]), 17, true);
        score.setGravity(Gravity.CENTER);
        score.setContentDescription(wind + " 점수 " + score.getText());

        top.addView(score, new LinearLayout.LayoutParams(0, dp(48), 1));
        card.addView(top);

        LinearLayout nameRow = new LinearLayout(this);
        nameRow.setGravity(Gravity.CENTER_VERTICAL);
        ImageButton microphone = pickerIcon(android.R.drawable.ic_btn_speak_now, "음성으로 작사 찾기");
        microphone.setOnClickListener(view -> showPicker(position, nameRow, PlayerPickerPopup.Mode.VOICE));
        nameRow.addView(microphone, dp(44), dp(48));

        TextView name = label(names[position].isEmpty() ? SEAT_NAMES[windIndex] : names[position], 14, false);
        name.setTextColor(TEAL);
        name.setGravity(Gravity.CENTER);
        name.setSingleLine();
        name.setOnClickListener(view -> showPicker(position, nameRow, PlayerPickerPopup.Mode.RECENT));
        nameRow.addView(name, new LinearLayout.LayoutParams(0, dp(48), 1));

        ImageButton details = pickerIcon(android.R.drawable.ic_menu_more, "작사 상세 편집");
        details.setOnClickListener(view -> edit(position));
        nameRow.addView(details, dp(44), dp(48));
        card.addView(nameRow);
        card.setOnClickListener(view -> showPicker(position, nameRow, PlayerPickerPopup.Mode.RECENT));
        score.setOnClickListener(view -> showPicker(position, nameRow, PlayerPickerPopup.Mode.RECENT));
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
        picker = new PlayerPickerPopup(this, directory, directoryWorker, anchor, (position - east + WINDS.length) % WINDS.length, mode, name -> {
            names[position] = name;
            render();
        });
        picker.show();
    }

    private void edit(int position) {
        LinearLayout fields = new LinearLayout(this);
        fields.setOrientation(LinearLayout.VERTICAL);
        fields.setPadding(dp(24), 0, dp(24), 0);
        fields.addView(label(names[position].isEmpty() ? "카드에서 작사를 선택하세요" : names[position], 15, true));

        EditText score = new EditText(this);
        score.setHint("점수 (100점 단위)");
        score.setInputType(InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_SIGNED);
        if (scores[position] != null) {
            score.setText(Integer.toString(scores[position] / 100));
        }
        fields.addView(score);

        AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle("작사 편집")
                .setView(fields)
                .setNegativeButton("취소", null)
                .setPositiveButton("완료", null)
                .create();
        dialog.setOnShowListener(ignored -> dialog.getButton(AlertDialog.BUTTON_POSITIVE)
                .setOnClickListener(view -> {
                    String input = score.getText().toString();
                    Integer value;
                    try {
                        value = input.isEmpty() ? null : Integer.valueOf(input);
                        if (value != null && (value < -9999 || value > 9999)) {
                            score.setError("−9,999부터 9,999까지 입력하세요");
                            return;
                        }
                    } catch (NumberFormatException exception) {
                        score.setError("100점 단위로 입력하세요");
                        return;
                    }
                    scores[position] = value == null ? null : value * 100;
                    dialog.dismiss();
                    render();
                }));
        dialog.show();
    }

    private String total() {
        int total = 0;
        for (Integer score : scores) {
            if (score == null) {
                return "—";
            }
            total += score;
        }
        return numberFormat.format(total);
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
