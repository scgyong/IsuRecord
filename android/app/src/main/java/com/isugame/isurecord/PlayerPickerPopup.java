package com.isugame.isurecord;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Rect;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.speech.RecognitionListener;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import android.text.Editable;
import android.text.TextWatcher;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewTreeObserver;
import android.view.WindowManager;
import android.view.inputmethod.InputMethodManager;
import android.widget.ImageButton;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.PopupWindow;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Future;
import java.util.function.Consumer;

final class PlayerPickerPopup {
    enum Mode { RECENT, SEARCH, VOICE }
    static final int MICROPHONE_REQUEST = 41;

    private final Activity activity;
    private final PlayerDirectory directory;
    private final ExecutorService worker;
    private final View anchor;
    private final int seatPosition;
    private final ViewTreeObserver.OnGlobalLayoutListener positionListener = this::reposition;
    private final Consumer<String> onChoose;
    private final PopupWindow window;
    private final LinearLayout content;
    private final LinearLayout rows;
    private final TextView status;
    private final EditText search;
    private final ImageButton microphone;
    private final ImageButton action;
    private final TextView transcript;
    private boolean listening;
    private String voiceMessage;
    private Mode mode;
    private List<String> names;
    private List<String> recent;
    private List<String> transcripts = Collections.emptyList();
    private Map<String, String> dates = Collections.emptyMap();
    private List<List<String>> requestedGroups = Collections.emptyList();
    private SpeechRecognizer recognizer;
    private Future<?> lookup;
    private Rect displayedBounds;

    PlayerPickerPopup(Activity activity, PlayerDirectory directory, ExecutorService worker,
                      View anchor, int seatPosition, Mode mode, Consumer<String> onChoose) {
        this.activity = activity;
        this.directory = directory;
        this.worker = worker;
        this.anchor = anchor;
        this.seatPosition = seatPosition;
        this.mode = mode;
        this.onChoose = onChoose;
        names = directory.members();
        recent = directory.recent();

        content = new LinearLayout(activity);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(12), dp(8), dp(12), dp(8));
        LinearLayout header = new LinearLayout(activity);
        header.setGravity(Gravity.CENTER_VERTICAL);
        microphone = headerButton();
        header.addView(microphone, dp(44), dp(44));
        status = new TextView(activity);
        status.setGravity(Gravity.CENTER);
        status.setPadding(dp(6), 0, dp(6), 0);
        header.addView(status, new LinearLayout.LayoutParams(0, dp(44), 1));
        action = headerButton();
        header.addView(action, dp(44), dp(44));
        content.addView(header);
        transcript = new TextView(activity);
        transcript.setGravity(Gravity.CENTER);
        transcript.setTextColor(0xFF146653);
        content.addView(transcript);
        ScrollView scroll = new ScrollView(activity);
        rows = new LinearLayout(activity);
        rows.setOrientation(LinearLayout.VERTICAL);
        scroll.addView(rows);
        content.addView(scroll, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1));
        search = new EditText(activity);
        search.setSingleLine(true);
        search.setHint("이름 또는 초성 검색");
        search.setTextSize(15);
        search.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) { update(); }
            @Override public void afterTextChanged(Editable s) {}
        });
        content.addView(search);
        window = new PopupWindow(content, dp(266), ViewGroup.LayoutParams.WRAP_CONTENT, true);
        GradientDrawable background = new GradientDrawable();
        background.setColor(Color.WHITE);
        background.setCornerRadius(dp(8));
        window.setBackgroundDrawable(background);
        window.setElevation(dp(8));
        window.setOutsideTouchable(true);
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
        window.setOnDismissListener(() -> {
            anchor.getViewTreeObserver().removeOnGlobalLayoutListener(positionListener);
            stopVoice();
            if (lookup != null) lookup.cancel(true);
        });
    }

    void show() {
        window.setInputMethodMode(mode == Mode.SEARCH
                ? PopupWindow.INPUT_METHOD_NEEDED : PopupWindow.INPUT_METHOD_NOT_NEEDED);
        search.setVisibility(mode == Mode.SEARCH ? View.VISIBLE : View.GONE);
        Rect position = popupPosition();
        displayedBounds = position;
        window.setWidth(position.width());
        window.setHeight(position.height());
        window.showAtLocation(anchor, Gravity.TOP | Gravity.LEFT, position.left, position.top);
        anchor.getViewTreeObserver().addOnGlobalLayoutListener(positionListener);
        update();
        if (mode == Mode.SEARCH) openSearch();
        if (mode == Mode.VOICE) startVoice();
        worker.submit(() -> {
            directory.refresh();
            List<String> updatedNames = directory.members();
            List<String> updatedRecent = directory.recent();
            activity.runOnUiThread(() -> {
                if (!window.isShowing()) return;
                names = updatedNames;
                recent = updatedRecent;
                update();
            });
        });
    }

    private void reposition() {
        if (!window.isShowing()) return;
        Rect position = popupPosition();
        if (position.equals(displayedBounds)) return;
        displayedBounds = position;
        window.update(position.left, position.top, position.width(), position.height());
    }

    private Rect popupPosition() {
        Rect visible = new Rect();
        anchor.getWindowVisibleDisplayFrame(visible);
        int margin = dp(8);
        int width = Math.min(dp(266), Math.max(1, visible.width() - 2 * margin));
        int height = Math.min(dp(mode == Mode.SEARCH ? 270 : 220), Math.max(1, visible.height() - 2 * margin));
        int[] location = new int[2];
        anchor.getLocationOnScreen(location);
        int x = location[0] + (anchor.getWidth() - width) / 2;
        int y = location[1] + (anchor.getHeight() - height) / 2;

        switch (seatPosition) {
            case 0: y = location[1] - height - margin; break;
            case 1: x = location[0] - width - margin; break;
            case 2: y = location[1] + anchor.getHeight() + margin; break;
            case 3: x = location[0] + anchor.getWidth() + margin; break;
            default: break;
        }

        x = Math.max(visible.left + margin, Math.min(x, visible.right - width - margin));
        y = Math.max(visible.top + margin, Math.min(y, visible.bottom - height - margin));
        return new Rect(x, y, x + width, y + height);
    }

    void dismiss() { window.dismiss(); }

    void resumeVoiceAfterPermission(boolean granted) {
        if (!window.isShowing() || mode != Mode.VOICE) return;
        if (granted) startVoice();
        else { voiceMessage = "마이크 권한이 필요해요"; update(); }
    }

    private void openSearch() {
        stopVoice();
        mode = Mode.SEARCH;
        search.setText("");
        search.setVisibility(View.VISIBLE);
        window.setInputMethodMode(PopupWindow.INPUT_METHOD_NEEDED);
        reposition();
        update();
        search.requestFocus();
        search.post(() -> activity.getSystemService(InputMethodManager.class)
                .showSoftInput(search, InputMethodManager.SHOW_IMPLICIT));
    }

    private void startVoice() {
        stopVoice();
        mode = Mode.VOICE;
        transcripts = Collections.emptyList();
        voiceMessage = null;
        activity.getSystemService(InputMethodManager.class).hideSoftInputFromWindow(search.getWindowToken(), 0);
        search.clearFocus();
        search.setVisibility(View.GONE);
        window.setInputMethodMode(PopupWindow.INPUT_METHOD_NOT_NEEDED);
        reposition();
        update();
        if (Build.VERSION.SDK_INT < 31 || !SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)) {
            voiceMessage = "오프라인 음성 인식을 사용할 수 없어요";
            update();
            return;
        }
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            activity.requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, MICROPHONE_REQUEST);
            return;
        }
        SpeechRecognizer active = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity);
        recognizer = active;
        listening = true;
        update();
        active.setRecognitionListener(new RecognitionListener() {
            @Override public void onReadyForSpeech(Bundle params) {}
            @Override public void onBeginningOfSpeech() {}
            @Override public void onRmsChanged(float rmsdB) {}
            @Override public void onBufferReceived(byte[] buffer) {}
            @Override public void onEndOfSpeech() {}
            @Override public void onEvent(int eventType, Bundle params) {}
            @Override public void onError(int error) {
                if (recognizer != active) return;
                stopVoice();
                if (transcripts.isEmpty()) voiceMessage = "한국어 인식을 완료하지 못했어요";
                update();
            }
            @Override public void onResults(Bundle results) {
                if (recognizer == active) accept(results, true);
            }
            @Override public void onPartialResults(Bundle results) {
                if (recognizer == active) accept(results, false);
            }
        });
        Intent intent = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ko-KR")
                .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5);
        try {
            active.startListening(intent);
        } catch (RuntimeException error) {
            stopVoice();
            voiceMessage = "음성 인식을 시작할 수 없어요";
            update();
            return;
        }
        content.postDelayed(() -> {
            if (recognizer == active && window.isShowing()) finishVoice();
        }, 8000);
    }

    private void finishVoice() {
        SpeechRecognizer active = recognizer;
        if (active == null || !listening) return;
        listening = false;
        active.stopListening();
        update();
        content.postDelayed(() -> {
            if (recognizer != active) return;
            stopVoice();
            if (transcripts.isEmpty()) voiceMessage = "이름을 인식하지 못했어요";
            update();
        }, 2000);
    }

    private void accept(Bundle result, boolean finished) {
        if (!window.isShowing() || mode != Mode.VOICE) return;
        List<String> values = result.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
        if (values != null && !values.isEmpty()) transcripts = values;
        if (finished) stopVoice();
        update();
    }

    private void stopVoice() {
        listening = false;
        if (recognizer == null) return;
        recognizer.destroy();
        recognizer = null;
    }

    private void update() {
        if (!window.isShowing()) return;
        status.setText(mode == Mode.RECENT ? "최근 작사" : mode == Mode.SEARCH ? "작사 검색"
                : listening ? "듣는 중…" : "음성 검색");
        microphone.setImageResource(listening ? R.drawable.ic_voice_waveform : android.R.drawable.ic_btn_speak_now);
        microphone.setContentDescription(listening ? "듣는 중" : "음성 인식 시작");
        microphone.setEnabled(!listening);
        microphone.setOnClickListener(view -> startVoice());
        action.setImageResource(listening ? android.R.drawable.ic_menu_close_clear_cancel : android.R.drawable.ic_menu_search);
        action.setContentDescription(listening ? "음성 인식 종료" : "이름 또는 초성으로 검색");
        action.setOnClickListener(view -> {
            if (listening) finishVoice();
            else openSearch();
        });
        String message = mode == Mode.VOICE
                ? (voiceMessage != null ? voiceMessage : transcripts.isEmpty() ? "" : transcripts.get(0))
                : "";
        transcript.setText(message);
        transcript.setVisibility(message.isEmpty() ? View.GONE : View.VISIBLE);

        List<String> candidates = new ArrayList<>();
        List<List<String>> groups = new ArrayList<>();
        if (mode == Mode.RECENT || mode == Mode.SEARCH) {
            String query = mode == Mode.SEARCH ? search.getText().toString().trim() : "";
            if (query.isEmpty()) {
                for (String name : recent) if (names.contains(name)) candidates.add(name);
            } else {
                for (String name : names) if (PlayerDirectory.matches(name, query)) candidates.add(name);
                if (candidates.size() >= 2 && candidates.size() <= 3) addLookup(groups, candidates);
                sortByRecency(candidates, candidates.size() <= 3);
            }
        } else {
            Map<Integer, List<String>> ranked = new java.util.TreeMap<>(Collections.reverseOrder());
            for (String name : names) {
                int best = 0;
                for (int index = 0; index < transcripts.size(); index++) {
                    best = Math.max(best, PlayerDirectory.speechScore(name, transcripts.get(index)) - index * 6);
                }
                if (best >= 45) ranked.computeIfAbsent(best, key -> new ArrayList<>()).add(name);
            }
            for (List<String> tied : ranked.values()) {
                if (tied.size() >= 2 && tied.size() <= 3) {
                    if (recognizer == null) addLookup(groups, tied);
                    sortByRecency(tied, true);
                }
                candidates.addAll(tied);
            }
        }

        rows.removeAllViews();
        if (candidates.isEmpty()) {
            TextView empty = new TextView(activity);
            empty.setText("표시할 작사가 없어요");
            rows.addView(empty);
        }
        for (String name : candidates) {
            TextView row = new TextView(activity);
            row.setText(name);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setMinHeight(dp(44));
            row.setOnClickListener(view -> {
                window.dismiss();
                onChoose.accept(name);
            });
            rows.addView(row);
        }
        if (!requestedGroups.equals(groups)) {
            requestedGroups = groups;
            dates = Collections.emptyMap();
            if (lookup != null) lookup.cancel(true);
            if (!groups.isEmpty()) {
                lookup = worker.submit(() -> {
                    Map<String, String> fetched = new HashMap<>();
                    for (List<String> group : groups) fetched.putAll(directory.latestDates(group));
                    activity.runOnUiThread(() -> {
                        if (!window.isShowing() || requestedGroups != groups) return;
                        dates = fetched;
                        update();
                    });
                });
            }
        }
    }

    private void addLookup(List<List<String>> groups, List<String> candidates) {
        List<String> missing = new ArrayList<>(candidates);
        missing.removeAll(recent);
        if (missing.size() >= 2) {
            Collections.sort(missing);
            groups.add(missing);
        }
    }

    private void sortByRecency(List<String> candidates, boolean compareDates) {
        Map<String, Integer> order = new LinkedHashMap<>();
        for (String name : recent) order.putIfAbsent(name, order.size());
        candidates.sort((left, right) -> {
            Integer a = order.get(left);
            Integer b = order.get(right);
            if ((a == null) != (b == null)) return a == null ? 1 : -1;
            if (!compareDates) return 0;
            if (a != null) return Integer.compare(a, b);
            return dates.getOrDefault(right, "").compareTo(dates.getOrDefault(left, ""));
        });
    }

    private ImageButton headerButton() {
        ImageButton button = new ImageButton(activity);
        button.setColorFilter(0xFF146653);
        button.setBackgroundColor(Color.TRANSPARENT);
        return button;
    }

    private int dp(int value) {
        return Math.round(value * activity.getResources().getDisplayMetrics().density);
    }
}
