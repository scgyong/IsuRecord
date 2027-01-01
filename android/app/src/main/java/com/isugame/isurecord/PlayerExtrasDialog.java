package com.isugame.isurecord;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.os.Build;
import android.graphics.Color;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.View;
import android.speech.RecognitionListener;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import android.view.inputmethod.InputMethodManager;
import android.widget.ImageButton;
import android.os.Bundle;
import android.text.Editable;
import android.text.TextWatcher;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.PopupMenu;
import android.widget.ScrollView;
import android.widget.TextView;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;

final class PlayerExtrasDialog extends SeatEditorWindow.EditorDialog {
    static final class Item {
        final int id;
        final String name;

        Item(int id, String name) {
            this.id = id;
            this.name = name;
        }
    }

    interface OnClose {
        void save(List<Item> gifts, List<Item> yakumans, int stars);
    }

    static final int MICROPHONE_REQUEST = 109;
    private SpeechRecognizer recognizer;
    private List<String> transcripts = java.util.Collections.emptyList();
    private boolean voiceMode;
    private boolean listening;
    private String voiceMessage = "";
    private ImageButton microphone;
    private TextView voiceStatus;
    private final Activity activity;
    private final android.view.View anchor;
    private final int seat;
    private int stars;
    private final PlayerDirectory directory;
    private final ExecutorService worker;
    private final String name;
    private final String wind;
    private final List<Item> gifts;
    private final List<Item> yakumans;
    private final OnClose onClose;
    private final int initialStars;
    private final List<Item> initialGifts;
    private final List<Item> initialYakumans;
    private LinearLayout added;
    private EditText query;
    private boolean updatingQuery;
    private Catalog giftCatalog;
    private Catalog yakumanCatalog;

    PlayerExtrasDialog(Activity activity, android.view.View anchor, int seat,
                       PlayerDirectory directory, ExecutorService worker, String name, String wind,
                       List<Item> gifts, List<Item> yakumans, int stars, OnClose onClose) {
        super(activity);
        this.activity = activity;
        this.anchor = anchor;
        this.seat = seat;
        this.stars = Math.max(0, stars);
        this.directory = directory;
        this.worker = worker;
        this.name = name;
        this.wind = wind;
        this.gifts = new ArrayList<>(gifts);
        this.yakumans = new ArrayList<>(yakumans);
        this.onClose = onClose;
        initialStars = this.stars;
        initialGifts = new ArrayList<>(gifts);
        initialYakumans = new ArrayList<>(yakumans);
    }

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        LinearLayout layout = column();
        layout.setPadding(dp(16), dp(8), dp(16), dp(8));
        layout.setFocusableInTouchMode(true);
        LinearLayout header = row();
        header.addView(createCancelButton(), dp(44), dp(44));
        TextView player = label(name);
        player.setTextSize(22);
        player.setTypeface(null, android.graphics.Typeface.BOLD);
        player.setSingleLine();
        player.setEllipsize(android.text.TextUtils.TruncateAt.END);
        header.addView(SeatEditorWindow.windBadge(activity, wind));
        LinearLayout.LayoutParams nameParams = new LinearLayout.LayoutParams(0, -2, 1);
        nameParams.leftMargin = dp(6);
        header.addView(player, nameParams);
        microphone = SeatEditorWindow.microphoneButton(activity);
        microphone.setOnClickListener(view -> {
            if (listening) finishVoice();
            else beginVoice();
        });
        header.addView(microphone, dp(44), dp(44));
        layout.addView(header);

        ScrollView scroll = new ScrollView(activity);
        LinearLayout body = column();
        scroll.addView(body);
        layout.addView(scroll, new LinearLayout.LayoutParams(-1, 0, 1));
        LinearLayout footer = row();
        footer.setGravity(Gravity.END);
        Button apply = button("적용");
        apply.setOnClickListener(view -> {
            dismiss();
            onClose.save(gifts, yakumans, stars);
        });
        boolean landscape = activity.getResources().getConfiguration().orientation
                == android.content.res.Configuration.ORIENTATION_LANDSCAPE;
        for (int i = 0; i < 2; i++) {
            footer.addView(new View(activity), new LinearLayout.LayoutParams(0, 1, 1));
        }
        apply.setTextSize(ScoreEntryDialog.KEY_TEXT_SIZE);
        LinearLayout.LayoutParams applyParams = new LinearLayout.LayoutParams(
                0, dp(ScoreEntryDialog.keyRowHeight(landscape)), 1);
        applyParams.setMargins(dp(2), 0, dp(2), 0);
        footer.addView(apply, applyParams);
        layout.addView(footer, -1, -2);
        LinearLayout starRow = row();
        TextView starCount = label("별 " + stars);
        starRow.addView(starCount, new LinearLayout.LayoutParams(0, -2, 1));
        Button minus = compactButton("−");
        Button plus = compactButton("+");
        minus.setContentDescription("별 1개 빼기");
        plus.setContentDescription("별 1개 더하기");
        Runnable updateStars = () -> {
            updateOutsideDismiss();
            starCount.setText("별 " + stars);
            minus.setEnabled(stars > 0);
            plus.setEnabled(stars < Integer.MAX_VALUE);
        };
        minus.setOnClickListener(view -> {
            if (stars > 0) stars--;
            updateStars.run();
        });
        plus.setOnClickListener(view -> {
            if (stars < Integer.MAX_VALUE) stars++;
            updateStars.run();
        });
        starRow.addView(minus, dp(42), dp(42));
        starRow.addView(plus, dp(42), dp(42));
        addCapsule(body, starRow);
        updateStars.run();

        LinearLayout search = row();
        search.addView(label("후원"), -2, -2);
        query = new EditText(activity);
        query.setHint("이름 검색");
        query.setTextSize(17);
        query.setSingleLine(true);
        query.setBackgroundColor(Color.TRANSPARENT);
        query.setPadding(dp(4), 0, dp(4), 0);
        search.addView(query, new LinearLayout.LayoutParams(0, dp(44), 1));
        Button reload = compactButton("↻");
        reload.setContentDescription("후원 목록 새로고침");
        search.addView(reload, dp(38), dp(42));
        addCapsule(body, search);
        voiceStatus = label("");
        body.addView(voiceStatus);
        giftCatalog = new Catalog(true, body, reload);

        Button retry = button("역만 목록 다시 불러오기");
        yakumanCatalog = new Catalog(false, body, retry);
        added = column();
        body.addView(added);
        renderAdded();

        query.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) {
                if (updatingQuery) return;
                switchToText();
                giftCatalog.selected = null;
                giftCatalog.render();
            }
            @Override public void afterTextChanged(Editable s) {}
        });

        query.setOnFocusChangeListener((view, focused) -> {
            if (focused && voiceMode) {
                switchToText();
                giftCatalog.selected = null;
                giftCatalog.render();
            }
        });

        SeatEditorWindow.configure(this, anchor, layout, seat);
        layout.requestFocus();
        giftCatalog.load(false);
        yakumanCatalog.load(false);
    }

    private void beginVoice() {
        stopVoice();
        voiceMode = true;
        transcripts = java.util.Collections.emptyList();
        voiceMessage = "";
        giftCatalog.selected = null;
        setQuery("");
        activity.getSystemService(InputMethodManager.class).hideSoftInputFromWindow(query.getWindowToken(), 0);
        query.clearFocus();
        if (Build.VERSION.SDK_INT < 31 || !SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)) {
            voiceMessage = "이 기기에서는 오프라인 음성 인식을 사용할 수 없어요.";
        } else if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            activity.requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, MICROPHONE_REQUEST);
        } else {
            startVoice();
        }
        giftCatalog.render();
    }

    void resumeVoiceAfterPermission(boolean granted) {
        if (!voiceMode) return;
        if (granted) startVoice();
        else voiceMessage = "마이크 권한이 필요해요.";
        giftCatalog.render();
    }

    private void startVoice() {
        if (Build.VERSION.SDK_INT < 31) return;
        try {
            SpeechRecognizer active = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity);
            recognizer = active;
            listening = true;
            active.setRecognitionListener(new RecognitionListener() {
                @Override public void onReadyForSpeech(Bundle params) {}
                @Override public void onBeginningOfSpeech() {}
                @Override public void onRmsChanged(float rmsdB) {}
                @Override public void onBufferReceived(byte[] buffer) {}
                @Override public void onEndOfSpeech() {}
                @Override public void onEvent(int eventType, Bundle params) {}
                @Override public void onError(int error) {
                    if (recognizer == active) completeVoice();
                }
                @Override public void onResults(Bundle results) {
                    if (recognizer != active) return;
                    acceptVoice(results);
                    completeVoice();
                }
                @Override public void onPartialResults(Bundle results) {
                    if (recognizer == active) acceptVoice(results);
                }
            });
            Intent intent = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ko-KR")
                    .putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                    .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                    .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 5);
            active.startListening(intent);
            query.postDelayed(() -> {
                if (recognizer == active && listening) finishVoice();
            }, 8000);
        } catch (RuntimeException error) {
            stopVoice();
            voiceMessage = "음성 인식을 시작할 수 없어요.";
        }
    }

    private void acceptVoice(Bundle results) {
        List<String> values = results.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
        if (values != null && !values.isEmpty()) {
            transcripts = values;
            setQuery(transcripts.get(0));
        }
        giftCatalog.render();
    }

    private void setQuery(String text) {
        updatingQuery = true;
        query.setText(text);
        query.setSelection(query.length());
        updatingQuery = false;
    }

    private void finishVoice() {
        SpeechRecognizer active = recognizer;
        if (active == null || !listening) return;
        listening = false;
        active.stopListening();
        giftCatalog.render();
        query.postDelayed(() -> {
            if (recognizer == active) completeVoice();
        }, 2000);
    }

    private void completeVoice() {
        stopVoice();
        if (transcripts.isEmpty()) voiceMessage = "후원 이름을 인식하지 못했어요.";
        giftCatalog.render();
    }

    private void stopVoice() {
        listening = false;
        SpeechRecognizer active = recognizer;
        recognizer = null;
        if (active != null) active.destroy();
    }

    private void switchToText() {
        stopVoice();
        voiceMode = false;
    }

    @Override
    protected void onStop() {
        stopVoice();
        super.onStop();
    }

    private int voiceScore(Item item) {
        int best = 0;
        for (int i = 0; i < transcripts.size(); i++) {
            best = Math.max(best, PlayerDirectory.speechScore(item.name, transcripts.get(i)) - i * 6);
        }
        return best;
    }

    private final class Catalog {
        private final boolean gift;
        private final LinearLayout suggestions = column();
        private final TextView chosenGift = label("");
        private final LinearLayout selectedRow = row();
        private final Button dropdown = compactButton("역만 추가 ▾");
        private final TextView status = label("");
        private final Button add;
        private final Button reload;
        private List<Item> items = java.util.Collections.emptyList();
        private Item selected;
        private boolean loading;
        private boolean failed;

        Catalog(boolean gift, LinearLayout body, Button reload) {
            this.gift = gift;
            this.reload = reload;
            status.setTextSize(14);
            add = button("추가");
            add.setContentDescription(gift ? "후원 추가" : "역만 추가");
            if (gift) {
                body.addView(status);
                body.addView(suggestions);
                selectedRow.addView(chosenGift, new LinearLayout.LayoutParams(0, -2, 1));
                selectedRow.addView(add, -2, dp(42));
                body.addView(selectedRow);
            } else {
                dropdown.setGravity(Gravity.START | Gravity.CENTER_VERTICAL);
                dropdown.setSingleLine();
                dropdown.setEllipsize(android.text.TextUtils.TruncateAt.END);
                selectedRow.addView(dropdown, new LinearLayout.LayoutParams(0, dp(44), 1));
                selectedRow.addView(add, -2, dp(42));
                addCapsule(body, selectedRow);
                dropdown.setOnClickListener(view -> showYakumanMenu());
                body.addView(status);
                body.addView(reload);
            }
            reload.setOnClickListener(view -> load(gift));
            add.setOnClickListener(view -> {
                if (selected == null) return;
                (gift ? gifts : yakumans).add(selected);
                selected = null;
                if (gift) {
                    switchToText();
                    setQuery("");
                    activity.getSystemService(InputMethodManager.class)
                            .hideSoftInputFromWindow(query.getWindowToken(), 0);
                    query.clearFocus();
                }
                renderAdded();
                render();
            });
        }

        void load(boolean force) {
            if (loading) return;
            loading = true;
            failed = false;
            render();
            worker.execute(() -> {
                try {
                    List<Item> loaded = directory.fetchExtras(gift, force);
                    activity.runOnUiThread(() -> {
                        items = loaded;
                        if (selected != null) {
                            int selectedId = selected.id;
                            selected = loaded.stream().filter(item -> item.id == selectedId).findFirst().orElse(null);
                        }
                        finishLoading(false);
                    });
                } catch (IOException | JSONException error) {
                    activity.runOnUiThread(() -> finishLoading(true));
                }
            });
        }

        private void finishLoading(boolean failure) {
            loading = false;
            failed = failure;
            if (isShowing()) render();
        }

        private void showYakumanMenu() {
            PopupMenu menu = new PopupMenu(activity, dropdown);
            for (Item item : items) {
                menu.getMenu().add(item.name).setOnMenuItemClickListener(entry -> {
                    selected = item;
                    render();
                    return true;
                });
            }
            menu.show();
        }

        void render() {
            boolean searching = gift && (voiceMode ? !transcripts.isEmpty()
                    : !query.getText().toString().trim().isEmpty());
            suggestions.removeAllViews();
            if (gift) {
                microphone.setImageResource(listening ? R.drawable.ic_editor_stop : android.R.drawable.ic_btn_speak_now);
                microphone.setContentDescription(listening ? "후원 음성 인식 종료" : "음성으로 후원 검색");
                query.setHint(listening ? "듣는 중…" : "이름 검색");
                String voiceText = voiceMode && selected == null ? voiceMessage : "";
                voiceStatus.setText(voiceText);
                voiceStatus.setVisibility(voiceText.isEmpty() ? View.GONE : View.VISIBLE);
                chosenGift.setText(selected == null ? "" : selected.name);
                selectedRow.setVisibility(selected == null ? View.GONE : View.VISIBLE);
                if (searching && selected == null) {
                    String filter = query.getText().toString();
                    List<Item> matches = new ArrayList<>();
                    for (Item item : items) {
                        if (voiceMode ? voiceScore(item) >= 45 : PlayerDirectory.matches(item.name, filter)) {
                            matches.add(item);
                        }
                    }
                    if (voiceMode) matches.sort(java.util.Comparator.comparingInt(PlayerExtrasDialog.this::voiceScore).reversed());
                    for (Item item : matches) {
                        Button choice = button(item.name);
                        choice.setOnClickListener(view -> {
                            stopVoice();
                            activity.getSystemService(InputMethodManager.class)
                                    .hideSoftInputFromWindow(query.getWindowToken(), 0);
                            query.clearFocus();
                            selected = item;
                            render();
                        });
                        suggestions.addView(choice, -1, -2);
                    }
                }
            } else {
                dropdown.setText(selected == null ? "역만 추가 ▾" : selected.name);
                dropdown.setEnabled(!loading && !items.isEmpty());
            }
            boolean noMatches = searching && selected == null && suggestions.getChildCount() == 0;
            String message = loading ? "불러오는 중…" : failed ? "목록을 불러오지 못했어요."
                    : noMatches ? "검색 결과가 없어요." : "";
            status.setText(message);
            status.setVisibility(message.isEmpty() ? android.view.View.GONE : android.view.View.VISIBLE);
            reload.setEnabled(!loading);
            if (!gift) reload.setVisibility(failed ? android.view.View.VISIBLE : android.view.View.GONE);
            add.setVisibility(selected == null ? View.GONE : View.VISIBLE);
            add.setEnabled(!loading && selected != null);
        }
    }

    private void updateOutsideDismiss() {
        setEdited(stars != initialStars || !gifts.equals(initialGifts)
                || !yakumans.equals(initialYakumans));
    }

    private void renderAdded() {
        updateOutsideDismiss();
        added.removeAllViews();
        showAdded(gifts, "");
        showAdded(yakumans, "역만 - ");
    }

    private void showAdded(List<Item> items, String prefix) {
        for (int i = 0; i < items.size(); i++) {
            int index = i;
            Item item = items.get(i);
            LinearLayout row = new LinearLayout(activity);
            row.setGravity(android.view.Gravity.CENTER_VERTICAL);
            String addedName = prefix + item.name;
            row.addView(label(addedName), new LinearLayout.LayoutParams(0, -2, 1));
            Button remove = button("삭제");
            remove.setContentDescription(addedName + " 삭제");
            remove.setOnClickListener(view -> {
                items.remove(index);
                renderAdded();
            });
            row.addView(remove);
            added.addView(row);
        }
    }

    static List<Item> readItems(JSONArray rows) throws JSONException {
        List<Item> items = new ArrayList<>();
        for (int i = 0; i < rows.length(); i++) {
            JSONObject row = rows.getJSONObject(i);
            items.add(new Item(row.getInt("id"), row.getString("name")));
        }
        return items;
    }

    static JSONArray encodeItems(List<Item> items) throws JSONException {
        JSONArray result = new JSONArray();
        for (Item item : items) result.put(new JSONObject().put("id", item.id).put("name", item.name));
        return result;
    }

    private LinearLayout row() {
        LinearLayout row = new LinearLayout(activity);
        row.setGravity(Gravity.CENTER_VERTICAL);
        return row;
    }

    private void addCapsule(LinearLayout parent, LinearLayout row) {
        GradientDrawable border = new GradientDrawable();
        border.setColor(Color.TRANSPARENT);
        border.setCornerRadius(dp(24));
        border.setStroke(dp(1), 0xFF929A98);
        row.setBackground(border);
        row.setPadding(dp(12), 0, dp(8), 0);
        row.setMinimumHeight(dp(44));
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(-1, -2);
        params.bottomMargin = dp(6);
        parent.addView(row, params);
    }

    private Button compactButton(String title) {
        Button button = button(title);
        button.setAllCaps(false);
        button.setBackgroundColor(Color.TRANSPARENT);
        button.setMinWidth(0);
        button.setMinimumWidth(0);
        button.setPadding(0, 0, 0, 0);
        return button;
    }

    private LinearLayout column() {
        LinearLayout column = new LinearLayout(activity);
        column.setOrientation(LinearLayout.VERTICAL);
        return column;
    }

    private TextView label(String text) {
        TextView label = new TextView(activity);
        label.setText(text);
        label.setTextSize(18);
        return label;
    }

    private Button button(String title) {
        Button button = new Button(activity);
        button.setText(title);
        return button;
    }

    private int dp(int value) {
        return Math.round(value * activity.getResources().getDisplayMetrics().density);
    }
}
