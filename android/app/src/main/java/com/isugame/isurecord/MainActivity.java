package com.isugame.isurecord;

import android.app.Activity;
import android.app.AlertDialog;
import android.app.Dialog;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.content.res.Configuration;
import android.os.Build;
import android.util.Log;
import android.view.View;
import android.view.WindowInsets;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.ViewConfiguration;
import android.graphics.Rect;
import android.view.ViewGroup;
import android.webkit.WebView;
import android.webkit.WebViewClient;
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
import android.widget.PopupWindow;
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
    private static final int CARD_CONTROL_HEIGHT = 32;
    private static final int CARD_VERTICAL_PADDING = 6;
    private static final int CARD_ROW_MARGIN = 4;
    private static final String LIVE_REGISTRATION = "live_registration";

    private final List<List<PlayerExtrasDialog.Item>> giftsBySeat = emptyExtras();
    private final List<List<PlayerExtrasDialog.Item>> yakumansBySeat = emptyExtras();

    private static List<List<PlayerExtrasDialog.Item>> emptyExtras() {
        List<List<PlayerExtrasDialog.Item>> seats = new ArrayList<>();
        for (int i = 0; i < WINDS.length; i++) seats.add(new ArrayList<>());
        return seats;
    }

    private final String[] names = {"", "", "", ""};
    private final int[] stars = new int[4];
    private final Integer[] scores = {STARTING_SCORE, STARTING_SCORE, STARTING_SCORE, STARTING_SCORE};
    private final NumberFormat numberFormat = NumberFormat.getIntegerInstance();
    private int east;
    private int deposit;
    private LinearLayout content;
    private LinearLayout board;
    private int landscapeBoardHeight;
    private final View[] seatCards = new View[4];
    private int dragTarget = -1;

    private ScoreEntryDialog scoreEditor;
    private int enteredNames;
    private int enteredScores;
    private int remainderSeat = -1;
    private long editingGameID;
    private boolean editingCanWrite;
    private AlertDialog editingListDialog;
    private TextView totalLabel;
    private Button registerButton;
    private SharedPreferences settings;
    private boolean liveRegistration;
    private CompletableFuture<Boolean> pendingRegistration;
    private String lastRegisteredDraft;
    private Object reloadRequest;
    private List<PlayerDirectory.RecentLineup> reloadLineups;
    private Button reloadButton;
    private PopupWindow reloadTimestampPopup;
    private int reloadIndex;
    private String draftBaseline;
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
        draftBaseline = state == null ? draftFingerprint() : state.getString("draftBaseline", draftFingerprint());
        directory = new PlayerDirectory(this);
        settings = getSharedPreferences("isurecord_settings", MODE_PRIVATE);
        liveRegistration = settings.getBoolean(LIVE_REGISTRATION, false);
        if (state != null) {
            System.arraycopy(state.getStringArray("names"), 0, names, 0, names.length);
            int[] savedScores = state.getIntArray("scores");
            for (int position = 0; position < scores.length; position++) {
                scores[position] = savedScores[position] == Integer.MIN_VALUE ? null : savedScores[position];
            }
            int[] savedStars = state.getIntArray("stars");
            if (savedStars != null) System.arraycopy(savedStars, 0, stars, 0, stars.length);
            east = state.getInt("east");
            deposit = state.getInt("deposit");
            lastRegisteredDraft = state.getString("lastRegisteredDraft");
            remainderSeat = state.getInt("remainderSeat", -1);
            enteredNames = state.getInt("enteredNames");
            enteredScores = state.getInt("enteredScores");
            editingGameID = state.getLong("editingGameID");
            editingCanWrite = state.getBoolean("editingCanWrite");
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
        FrameLayout root = new FrameLayout(this);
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
            if (landscape()) {
                android.view.DisplayCutout cutout = Build.VERSION.SDK_INT >= 28 ? insets.getDisplayCutout() : null;
                int cutoutTop = cutout == null ? 0 : cutout.getSafeInsetTop();
                // The top card sits between the status icons in landscape.
                top = Math.max(cutoutTop, Math.min(top, bottom / 2));
            }
            scroll.setPadding(left, top, right, bottom);
            scroll.post(() -> updateLandscapeBoardHeight(scroll));
            return insets;
        });
        content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        int topPadding = dp(landscape() ? 4 : 16);
        int bottomPadding = dp(landscape() ? 4 : 16);
        content.setPadding(dp(16), topPadding, dp(16), bottomPadding);
        scroll.addView(content);
        scroll.addOnLayoutChangeListener((view, l, t, r, b, oldL, oldT, oldR, oldB) ->
                updateLandscapeBoardHeight(scroll));
        board = new LinearLayout(this);
        board.setOrientation(LinearLayout.VERTICAL);
        board.setClipChildren(false);
        board.setClipToPadding(false);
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

    private View mavelyButton() {
        ImageButton button = new ImageButton(this);
        button.setImageResource(R.drawable.mavely_mark);
        button.setScaleType(ImageView.ScaleType.FIT_CENTER);
        button.setPadding(dp(10), dp(10), dp(10), dp(10));
        button.setBackground(background(Color.WHITE, Color.TRANSPARENT, 10));
        button.setContentDescription("Mavely 열기");
        button.setOnClickListener(view -> showMavely());
        return button;
    }

    private View mavelyControls(boolean horizontal) {
        LinearLayout controls = new LinearLayout(this);
        controls.setOrientation(horizontal ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        controls.addView(mavelyButton(), dp(44), dp(44));
        ImageButton edit = new ImageButton(this);
        edit.setImageResource(android.R.drawable.ic_menu_edit);
        edit.setScaleType(ImageView.ScaleType.FIT_CENTER);
        edit.setPadding(dp(10), dp(10), dp(10), dp(10));
        edit.setColorFilter(Color.BLACK);
        edit.setBackground(background(Color.WHITE, Color.TRANSPARENT, 10));
        edit.setContentDescription("최근 대국 수정");
        edit.setOnClickListener(view -> showEditingRecords());
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(dp(44), dp(44));
        if (horizontal) params.leftMargin = dp(4);
        else params.topMargin = dp(4);
        controls.addView(edit, params);
        return controls;
    }

    private void showEditingRecords() {
        showEditingRecords(null, false);
    }

    private void showEditingRecords(String notice, boolean startNewGameOnClose) {
        if (editingListDialog != null || pendingRegistration != null || reloadRequest != null) return;
        ScrollView scroll = new ScrollView(this);
        LinearLayout rows = new LinearLayout(this);
        rows.setOrientation(LinearLayout.VERTICAL);
        rows.setPadding(dp(16), dp(8), dp(16), dp(8));
        scroll.addView(rows);
        rows.addView(label("최근 대국을 불러오는 중…", 15, false));
        AlertDialog dialog = new AlertDialog.Builder(this).setTitle("최근 대국").setMessage(notice)
                .setView(scroll).setNegativeButton("닫기", null).create();
        editingListDialog = dialog;
        dialog.setOnDismissListener(ignored -> {
            editingListDialog = null;
            if (startNewGameOnClose && editingGameID == 0 && !isChangingConfigurations()
                    && !isFinishing() && !isDestroyed()) {
                beginNewGame(false);
            }
        });
        dialog.show();
        boolean debug = (getApplicationInfo().flags & android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0;
        directoryWorker.submit(() -> {
            try {
                List<PlayerDirectory.EditingRecord> records = directory.fetchEditingRecords(debug);
                runOnUiThread(() -> {
                    if (!dialog.isShowing() || isDestroyed()) return;
                    drawEditingRecords(dialog, rows, records);
                });
            } catch (IOException | JSONException error) {
                runOnUiThread(() -> {
                    if (!dialog.isShowing() || isDestroyed()) return;
                    rows.removeAllViews();
                    rows.addView(label("최근 대국을 불러오지 못했어요.", 15, false));
                });
            }
        });
    }

    private void drawEditingRecords(AlertDialog dialog, LinearLayout rows, List<PlayerDirectory.EditingRecord> records) {
        rows.removeAllViews();
        if (records.isEmpty()) rows.addView(label("수정할 수 있는 최근 대국이 없어요.", 15, false));
        for (PlayerDirectory.EditingRecord record : records) {
            JSONObject game = record.game;
            rows.addView(label(game.optString("date") + " · #" + record.id, 14, true));
            Integer[] order = {1, 2, 3, 4};
            Arrays.sort(order, java.util.Comparator.comparingInt(index -> game.optInt("ranking_" + index, 5)));
            for (int index : order) {
                LinearLayout row = new LinearLayout(this);
                row.setGravity(Gravity.CENTER_VERTICAL);
                String player = game.optInt("ranking_" + index) + "위  " + game.optString("wind_" + index)
                        + "  " + game.optString("name_" + index);
                row.addView(label(player, 14, false), new LinearLayout.LayoutParams(0, dp(30), 1));
                int rate = game.optInt("rate_" + index);
                int starCount = game.optInt("star_" + index);
                String points = (rate > 0 ? "+" : "") + numberFormat.format(rate);
                row.addView(label(points, 13, false), -2, dp(30));
                if (!game.isNull("uma_" + index)) {
                    int uma = game.optInt("uma_" + index);
                    TextView umaLabel = label((uma > 0 ? "+" : "") + numberFormat.format(uma), 13, false);
                    umaLabel.setContentDescription("우마 " + uma);
                    if (uma != 0) umaLabel.setTextColor(uma > 0 ? 0xFFB71C1C : 0xFF0D47A1);
                    LinearLayout.LayoutParams umaParams = new LinearLayout.LayoutParams(-2, dp(30));
                    umaParams.setMarginStart(dp(8));
                    row.addView(umaLabel, umaParams);
                }
                if (starCount > 0) {
                    LinearLayout.LayoutParams starParams = new LinearLayout.LayoutParams(-2, dp(30));
                    starParams.setMarginStart(dp(8));
                    row.addView(label("★" + starCount, 13, false), starParams);
                }
                rows.addView(row);
            }
            int deposit = game.optInt("deposit");
            if (deposit > 0) rows.addView(label("공탁금: " + deposit, 14, false));
            addEditingExtraRows(rows, game.optJSONArray("giftwinner_set"), "gift");
            addEditingExtraRows(rows, game.optJSONArray("awardwinner_set"), "award");
            LinearLayout actions = new LinearLayout(this);
            String editTitle = liveRegistration ? "수정하기" : "가상 수정";
            Button edit = control(editTitle, editTitle);
            String deleteTitle = liveRegistration ? "삭제" : "가상 삭제";
            Button delete = control(deleteTitle, deleteTitle);
            boolean canDelete = !liveRegistration || record.canWrite;
            delete.setEnabled(canDelete);
            delete.setAlpha(canDelete ? 1f : 0.45f);
            delete.setOnClickListener(view -> new AlertDialog.Builder(this).setTitle(deleteTitle + "하시겠습니까?")
                    .setNegativeButton("아니요", null)
                    .setPositiveButton("예", (confirm, which) -> deleteEditingRecord(dialog, rows, records, record, edit, delete))
                    .show());
            edit.setOnClickListener(view -> {
                edit.setEnabled(false);
                delete.setEnabled(false);
                directoryWorker.submit(() -> {
                    try {
                        PlayerDirectory.EditingRecord detail = directory.fetchEditingDetail(record);
                        runOnUiThread(() -> {
                            if (!dialog.isShowing() || isDestroyed()) return;
                            try {
                                loadEditingRecord(detail);
                                dialog.dismiss();
                                render();
                            } catch (JSONException | ArithmeticException error) {
                                showEditingDetailError(edit, delete, canDelete);
                            }
                        });
                    } catch (IOException | JSONException error) {
                        runOnUiThread(() -> {
                            if (dialog.isShowing() && !isDestroyed()) showEditingDetailError(edit, delete, canDelete);
                        });
                    }
                });
            });
            actions.addView(edit, new LinearLayout.LayoutParams(0, dp(42), 1));
            actions.addView(delete, new LinearLayout.LayoutParams(0, dp(42), 1));
            rows.addView(actions);
            if (liveRegistration && !record.canWrite) rows.addView(label("저장과 삭제에는 이 기기에 유효한 작성 토큰이 필요해요.", 12, false));
            View spacer = new View(this);
            rows.addView(spacer, -1, dp(14));
        }
    }

    private void showEditingDetailError(Button edit, Button delete, boolean canDelete) {
        edit.setEnabled(true);
        delete.setEnabled(canDelete);
        new AlertDialog.Builder(this).setTitle("기록을 열 수 없어요")
                .setMessage("대국 상세 내용을 불러오지 못했어요.")
                .setPositiveButton("확인", null).show();
    }

    private boolean isYakuman(JSONObject award) {
        int id = award.optInt("id");
        return "yakuman".equals(award.optString("why"))
                || (id >= 4 && id <= 6) || (id >= 17 && id <= 29);
    }

    private void addEditingExtraRows(LinearLayout rows, JSONArray entries, String key) {
        if (entries == null) return;
        for (int i = 0; i < entries.length(); i++) {
            JSONObject entry = entries.optJSONObject(i);
            if (entry == null) continue;
            JSONObject winner = entry.optJSONObject("winner");
            JSONObject extra = entry.optJSONObject(key);
            if (winner == null || extra == null) continue;
            if ("gift".equals(key)) {
                if ("cancelled".equals(entry.optString("status"))) continue;
            } else {
                if (!isYakuman(extra)) continue;
            }
            rows.addView(label(winner.optString("name") + ": " + extra.optString("name"), 14, false));
        }
    }

    private void deleteEditingRecord(AlertDialog dialog, LinearLayout rows, List<PlayerDirectory.EditingRecord> records,
                                     PlayerDirectory.EditingRecord record, Button edit, Button delete) {
        if (!liveRegistration) {
            Log.i("Mavely", "가상 삭제 DELETE /api/new_games/" + record.id + "/");
            records.remove(record);
            drawEditingRecords(dialog, rows, records);
            return;
        }
        edit.setEnabled(false);
        delete.setEnabled(false);
        directoryWorker.submit(() -> {
            try {
                directory.deleteGame(record.id);
                runOnUiThread(() -> {
                    if (!dialog.isShowing() || isDestroyed()) return;
                    records.remove(record);
                    drawEditingRecords(dialog, rows, records);
                });
            } catch (IOException | JSONException error) {
                runOnUiThread(() -> {
                    if (!dialog.isShowing() || isDestroyed()) return;
                    edit.setEnabled(true);
                    delete.setEnabled(true);
                    new AlertDialog.Builder(this).setTitle("삭제하지 못했어요")
                            .setMessage("기록을 유지했습니다.").setPositiveButton("확인", null).show();
                });
            }
        });
    }

    private void loadEditingRecord(PlayerDirectory.EditingRecord record) throws JSONException {
        JSONObject game = record.game;
        String[] loadedNames = new String[WINDS.length];
        Integer[] loadedScores = new Integer[WINDS.length];
        int[] loadedStars = new int[WINDS.length];
        Set<String> seen = new HashSet<>();
        for (int index = 1; index <= WINDS.length; index++) {
            int wind = Arrays.asList(WINDS).indexOf(game.getString("wind_" + index));
            if (wind < 0) throw new JSONException("Unknown wind");
            int position = (east + wind) % WINDS.length;
            String name = game.getString("name_" + index).trim();
            if (loadedNames[position] != null || name.isEmpty() || !seen.add(name)) {
                throw new JSONException("Invalid player");
            }
            loadedNames[position] = name;
            loadedScores[position] = Math.addExact(STARTING_SCORE, game.getInt("rate_" + index));
            loadedStars[position] = game.optInt("star_" + index);
        }
        int loadedDeposit = game.getInt("deposit");
        List<List<PlayerExtrasDialog.Item>> loadedGifts = loadEditingExtras(game, loadedNames, "giftwinner_set", "gift");
        List<List<PlayerExtrasDialog.Item>> loadedAwards = loadEditingExtras(game, loadedNames, "awardwinner_set", "award");
        resetDraft();
        System.arraycopy(loadedNames, 0, names, 0, names.length);
        System.arraycopy(loadedScores, 0, scores, 0, scores.length);
        System.arraycopy(loadedStars, 0, stars, 0, stars.length);
        for (int position = 0; position < names.length; position++) {
            giftsBySeat.set(position, loadedGifts.get(position));
            yakumansBySeat.set(position, loadedAwards.get(position));
        }
        deposit = loadedDeposit;
        editingGameID = record.id;
        editingCanWrite = record.canWrite;
        Log.d("Mavely", "수정 데이터 적용 ID " + record.id + " · 별 " + Arrays.toString(loadedStars)
                + " · 후원 " + loadedGifts.stream().map(List::size).collect(java.util.stream.Collectors.toList())
                + " · 역만 " + loadedAwards.stream().map(List::size).collect(java.util.stream.Collectors.toList()));
        draftBaseline = draftFingerprint();
    }

    private List<List<PlayerExtrasDialog.Item>> loadEditingExtras(JSONObject game, String[] loadedNames,
            String listKey, String itemKey) throws JSONException {
        List<List<PlayerExtrasDialog.Item>> extras = emptyExtras();
        JSONArray rows = game.optJSONArray(listKey);
        if (rows == null) return extras;
        for (int i = 0; i < rows.length(); i++) {
            JSONObject row = rows.getJSONObject(i);
            JSONObject item = row.optJSONObject(itemKey);
            if (item == null) continue;
            if ("gift".equals(itemKey) && "cancelled".equals(row.optString("status"))) continue;
            if ("award".equals(itemKey) && !isYakuman(item)) continue;
            int seat = Arrays.asList(loadedNames).indexOf(row.getJSONObject("winner").getString("name"));
            if (seat < 0) throw new JSONException("Unknown winner");
            extras.get(seat).add(new PlayerExtrasDialog.Item(item.getInt("id"), item.getString("name")));
        }
        return extras;
    }

    private void showMavely() {
        Dialog modal = new Dialog(this);
        modal.setTitle("Mavely");
        LinearLayout body = new LinearLayout(this);
        body.setOrientation(LinearLayout.VERTICAL);
        LinearLayout header = new LinearLayout(this);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(16), 0, dp(8), 0);
        header.addView(label("Mavely", 18, true), new LinearLayout.LayoutParams(0, -2, 1));
        Button close = control("닫기", "Mavely 닫기");
        close.setOnClickListener(view -> modal.dismiss());
        header.addView(close, -2, dp(48));
        body.addView(header, -1, -2);

        WebView webView = new WebView(this);
        webView.setWebViewClient(new WebViewClient() {
            private boolean seeded;

            @Override public void onPageFinished(WebView view, String url) {
                Uri page = Uri.parse(url);
                if (seeded || !"https".equals(page.getScheme())
                        || !"mavely.isugame.com".equals(page.getHost())
                        || (page.getPort() != -1 && page.getPort() != 443)
                        || !url.equals(view.getUrl())) return;
                try {
                    JSONObject tokens = new RecentRegistrations(MainActivity.this).webWriteTokens();
                    if (tokens.length() == 0) return;
                    seeded = true;
                    String script = "(() => {"
                            + "if (location.origin !== 'https://mavely.isugame.com') return false;"
                            + "let changed = false;"
                            + "try { for (const [key, token] of Object.entries(" + tokens + ")) {"
                            + "if (!localStorage.getItem(key)) { localStorage.setItem(key, token); changed = true; }"
                            + "} } catch {}"
                            + "return changed; })()";
                    view.evaluateJavascript(script, changed -> {
                        if (modal.isShowing() && "true".equals(changed) && url.equals(view.getUrl())) {
                            view.reload();
                        }
                    });
                } catch (JSONException ignored) {
                    // The site remains available when saved receipts cannot be read.
                }
            }
        });
        webView.getSettings().setJavaScriptEnabled(true);
        webView.getSettings().setDomStorageEnabled(true);
        body.addView(webView, new LinearLayout.LayoutParams(-1, 0, 1));
        modal.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE);
        modal.setContentView(body);
        modal.setOnDismissListener(dialog -> {
            body.removeView(webView);
            webView.destroy();
        });
        modal.show();
        if (modal.getWindow() != null) {
            modal.getWindow().setLayout(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT);
        }
        webView.loadUrl("https://mavely.isugame.com");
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
        if (pendingRegistration != null || scoreEditor != null || scoreScanDialog != null) return;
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
        if (pendingRegistration != null || scoreEditor != null) return;
        int[] pendingChoice = {liveRegistration ? 1 : 0};
        String version;
        try {
            version = getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
        } catch (PackageManager.NameNotFoundException error) {
            version = "—";
        }
        LinearLayout heading = new LinearLayout(this);
        heading.setOrientation(LinearLayout.VERTICAL);
        heading.setPadding(dp(24), dp(20), dp(24), dp(8));
        heading.addView(label("설정", 20, true));
        TextView versionInfo = label("버전 " + version + " · 빌드 날짜 " + getString(R.string.build_date), 14, false);
        versionInfo.setPadding(0, dp(8), 0, 0);
        heading.addView(versionInfo);
        new AlertDialog.Builder(this).setCustomTitle(heading)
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
        directoryWorker.submit(directory::pruneRecentRegistrations);
    }

    @Override
    protected void onStop() {
        if (picker != null) picker.dismiss();
        if (scoreScanDialog != null) scoreScanDialog.suspendCapture();
        dismissReloadTimestamp();
        super.onStop();
    }

    @Override
    protected void onDestroy() {
        if (extrasDialog != null) extrasDialog.dismiss();
        if (scoreEditor != null) scoreEditor.dismiss();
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
        if (requestCode == ScoreEntryDialog.MICROPHONE_REQUEST && scoreEditor != null) {
            scoreEditor.resumeVoiceAfterPermission(results.length > 0 && results[0] == PackageManager.PERMISSION_GRANTED);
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
        state.putIntArray("stars", stars);
        state.putInt("east", east);
        state.putInt("deposit", deposit);
        state.putInt("remainderSeat", remainderSeat);
        state.putInt("enteredNames", enteredNames);
        state.putInt("enteredScores", enteredScores);
        state.putLong("editingGameID", editingGameID);
        state.putBoolean("editingCanWrite", editingCanWrite);
        state.putString("lastRegisteredDraft", lastRegisteredDraft);
        state.putString("draftBaseline", draftBaseline);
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
        board.removeAllViews();
        LinearLayout.LayoutParams boardParams = new LinearLayout.LayoutParams(
                landscape ? 0 : -1, -2, landscape ? 2.3f : 1);
        if (landscape) {
            boardParams.rightMargin = dp(20);
            boardParams.gravity = Gravity.TOP;
        }
        content.addView(board, boardParams);
        if (landscape) {
            addLandscapeBoard();
        } else {
            addRow(2);
            addRow(3, 1);
            addRow(0);
        }

        LinearLayout summary = new LinearLayout(this);
        summary.setOrientation(LinearLayout.VERTICAL);
        summary.setPadding(dp(12), dp(8), dp(12), dp(8));
        summary.setBackground(background(0xBFFFFFFF, 0xFFADADAD, 12));
        LinearLayout.LayoutParams summaryParams = new LinearLayout.LayoutParams(
                landscape ? 0 : -1, -2, landscape ? 1 : 0);
        if (landscape) summaryParams.gravity = Gravity.CENTER_VERTICAL;
        else summaryParams.topMargin = dp(8);
        content.addView(summary, summaryParams);
        summary.addView(label("기록 입력", 22, true), -1, dp(42));

        LinearLayout depositRow = new LinearLayout(this);
        if (landscape) {
            summary.addView(label("공탁금", 18, false), -1, dp(28));
            depositRow.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        } else {
            depositRow.setGravity(Gravity.CENTER_VERTICAL);
            depositRow.addView(label("공탁금", 18, false), new LinearLayout.LayoutParams(0, dp(48), 1));
        }
        Button minus = control("−", "공탁금 1,000점 빼기");
        minus.setEnabled(deposit > 0);
        minus.setAlpha(deposit > 0 ? 1f : 0.4f);
        minus.setOnClickListener(view -> adjustDeposit(-1000));
        depositRow.addView(minus, dp(44), dp(44));
        TextView amount = label(numberFormat.format(deposit), 16, true);
        amount.setGravity(Gravity.CENTER);
        amount.setPadding(dp(8), 0, dp(8), 0);
        depositRow.addView(amount, -2, dp(44));
        Button plus = control("+", "공탁금 1,000점 더하기");
        plus.setOnClickListener(view -> adjustDeposit(1000));
        depositRow.addView(plus, dp(44), dp(44));
        summary.addView(depositRow);

        totalLabel = label("", 16, true);
        totalLabel.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        if (landscape) {
            summary.addView(label("점수 합계", 18, false), -1, dp(28));
            summary.addView(totalLabel, -1, dp(30));
        } else {
            LinearLayout totalRow = new LinearLayout(this);
            totalRow.setGravity(Gravity.CENTER_VERTICAL);
            totalRow.addView(label("점수 합계", 18, false), -2, -1);
            totalRow.addView(totalLabel, new LinearLayout.LayoutParams(0, -1, 1));
            summary.addView(totalRow, -1, dp(40));
        }
        String registerLabel = pendingRegistration != null ? (editingGameID == 0 ? "등록 중…" : "수정 중…")
                : editingGameID != 0 ? (liveRegistration ? "기록 수정" : "가상 수정 요청") : liveRegistration ? "Mavely에 등록" : "가상등록";
        registerButton = control(registerLabel, registerLabel);
        int[] enabledState = {android.R.attr.state_enabled};
        int[][] registerStates = {enabledState, {}};
        android.graphics.drawable.StateListDrawable registerBackground =
                new android.graphics.drawable.StateListDrawable();
        registerBackground.addState(enabledState, background(0xFF1565C0, Color.TRANSPARENT, 8));
        registerBackground.addState(new int[0], background(0xFFE2F0EB, Color.TRANSPARENT, 8));
        registerButton.setBackground(registerBackground);
        registerButton.setTextColor(new android.content.res.ColorStateList(
                registerStates, new int[]{Color.WHITE, TEAL}));
        registerButton.setOnClickListener(view -> register());
        summary.addView(registerButton, -1, dp(48));
        if (liveRegistration && editingGameID != 0 && !editingCanWrite) {
            summary.addView(label("이 기기에 유효한 작성 토큰이 있어야 변경사항을 저장할 수 있어요.", 13, false));
        } else if (liveRegistration && !PlayerDirectory.NETWORK_ENABLED) {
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
        int rowHeight = 3 * dp(CARD_CONTROL_HEIGHT) + 2 * dp(CARD_VERTICAL_PADDING) + 2 * dp(CARD_ROW_MARGIN);
        if (positions.length == 1) row.setPadding(dp(4), 0, dp(4), 0);
        // Matching side columns keep the cards the same width across all rows.
        boolean upper = positions.length == 1 && positions[0] == 2;
        if (positions.length == 1) addCardSide(row, upper ? mavelyControls(false) : cameraButton(), dp(44), dp(upper ? 92 : 44));
        for (int position : positions) {
            LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0, -1, 1);
            params.setMargins(dp(4), dp(CARD_ROW_MARGIN), dp(4), dp(CARD_ROW_MARGIN));
            row.addView(card(position), params);
        }
        if (positions.length == 1) {
            addCardSide(row, upper ? registrationSettingsButton() : gameButtons(false), dp(44), upper ? dp(44) : dp(84));
        }
        row.setMinimumHeight(rowHeight);
        board.addView(row, new LinearLayout.LayoutParams(-1, rowHeight, landscape() ? 0 : 1));
    }

    private void updateLandscapeBoardHeight(ScrollView scroll) {
        if (!landscape()) return;
        int height = scroll.getHeight() - scroll.getPaddingTop() - scroll.getPaddingBottom()
                - content.getPaddingTop() - content.getPaddingBottom();
        if (height > 0 && height != landscapeBoardHeight) {
            landscapeBoardHeight = height;
            render();
        }
    }

    private void addLandscapeBoard() {
        int gap = dp(4);
        int minimumCardHeight = 3 * dp(CARD_CONTROL_HEIGHT) + 2 * dp(CARD_VERTICAL_PADDING);
        // Leave space for the camera and new-game buttons beneath the side cards.
        int cardHeight = Math.max(minimumCardHeight,
                Math.min((landscapeBoardHeight - gap) / 2,
                        (landscapeBoardHeight - gap * 2 - dp(44)) * 2 / 3));
        int sideTop = (cardHeight + gap) / 2;
        int controlHeight = dp(44);
        int sideBottom = sideTop + cardHeight;
        int height = Math.max(2 * cardHeight + gap, sideBottom + gap + controlHeight);
        int controlTop = sideBottom + (height - sideBottom - controlHeight) / 2;
        LinearLayout columns = new LinearLayout(this);
        board.addView(columns, -1, height);
        FrameLayout left = landscapeColumn(columns);
        FrameLayout center = landscapeColumn(columns);
        FrameLayout right = landscapeColumn(columns);

        addInColumn(left, card(3), -1, cardHeight, sideTop);
        addInColumn(center, card(2), -1, cardHeight, 0);
        addInColumn(center, card(0), -1, cardHeight, cardHeight + gap);
        addInColumn(right, card(1), -1, cardHeight, sideTop);
        addInColumn(left, mavelyControls(true), dp(92), dp(44), (sideTop - dp(44)) / 2);
        addInColumn(right, registrationSettingsButton(), dp(44), dp(44), (sideTop - dp(44)) / 2);
        addInColumn(left, cameraButton(), dp(44), controlHeight, controlTop);
        addInColumn(right, gameButtons(true), dp(92), controlHeight, controlTop);
    }

    private FrameLayout landscapeColumn(LinearLayout columns) {
        FrameLayout column = new FrameLayout(this);
        LinearLayout.LayoutParams params = new LinearLayout.LayoutParams(0, -1, 1);
        params.setMargins(dp(3), 0, dp(3), 0);
        columns.addView(column, params);
        return column;
    }

    private void addInColumn(FrameLayout column, View content, int width, int height, int top) {
        FrameLayout.LayoutParams params = new FrameLayout.LayoutParams(width, height, Gravity.TOP | Gravity.CENTER_HORIZONTAL);
        params.topMargin = top;
        column.addView(content, params);
    }

    private LinearLayout gameButtons(boolean horizontal) {
        LinearLayout buttons = new LinearLayout(this);
        buttons.setOrientation(horizontal ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        if (horizontal) buttons.setGravity(Gravity.CENTER_VERTICAL);
        Button reload = control("↻", "최근 대국 작사 불러오기");
        reloadButton = reload;
        reload.setTextSize(21);
        reload.setBackground(background(Color.WHITE, Color.TRANSPARENT, 10));
        reload.setEnabled(reloadRequest == null && PlayerDirectory.NETWORK_ENABLED);
        reload.setAlpha(reload.isEnabled() ? 1f : 0.5f);
        reload.setOnClickListener(view -> requestNewGame(true));
        LinearLayout.LayoutParams reloadParams = new LinearLayout.LayoutParams(horizontal ? dp(44) : -1, dp(40));
        if (horizontal) reloadParams.rightMargin = dp(4);
        else reloadParams.bottomMargin = dp(4);
        buttons.addView(reload, reloadParams);

        Button add = control("+", "새 대국");
        add.setTextSize(21);
        add.setBackground(background(Color.WHITE, Color.TRANSPARENT, 10));
        add.setOnClickListener(view -> requestNewGame(false));
        buttons.addView(add, horizontal ? dp(44) : -1, dp(40));
        return buttons;
    }

    private void requestNewGame(boolean reload) {
        if (draftFingerprint().equals(draftBaseline)) {
            beginNewGame(reload);
            return;
        }
        new AlertDialog.Builder(this)
                .setTitle("새 게임을 입력하시겠습니까?")
                .setNegativeButton("취소", null)
                .setPositiveButton("새 게임", (dialog, which) -> beginNewGame(reload))
                .show();
    }

    private void beginNewGame(boolean reload) {
        if (reload) {
            reloadRecentPlayers();
        } else {
            resetDraft();
            draftBaseline = draftFingerprint();
            render();
        }
    }

    private void resetDraft() {
        dismissReloadTimestamp();
        reloadRequest = null;
        reloadLineups = null;
        lastRegisteredDraft = null;
        Arrays.fill(names, "");
        Arrays.fill(scores, STARTING_SCORE);
        Arrays.fill(stars, 0);
        giftsBySeat.forEach(List::clear);
        yakumansBySeat.forEach(List::clear);
        deposit = 0;
        remainderSeat = -1;
        editingGameID = 0;
        editingCanWrite = false;
        enteredNames = 0;
        enteredScores = 0;
    }

    private void enableSeatDrag(View handle, View card, int seat) {
        handle.setOnTouchListener(new View.OnTouchListener() {
            private final int slop = ViewConfiguration.get(MainActivity.this).getScaledTouchSlop();
            private final Rect[] cardBounds = new Rect[seatCards.length];
            private final List<View> raised = new ArrayList<>();
            private final List<Float> previousZ = new ArrayList<>();
            private final Runnable lift = this::liftCard;
            private float downX;
            private float downY;
            private boolean dragging;
            private android.graphics.drawable.Drawable originalForeground;
            private android.animation.ObjectAnimator liftWiggle;

            private void liftCard() {
                if (dragging || reloadRequest != null || pendingRegistration != null) return;
                for (int i = 0; i < seatCards.length; i++) {
                    View other = seatCards[i];
                    cardBounds[i] = new Rect(0, 0, other.getWidth(), other.getHeight());
                    board.offsetDescendantRectToMyCoords(other, cardBounds[i]);
                }
                for (View item = card; item != board && item.getParent() instanceof ViewGroup;
                     item = (View) item.getParent()) {
                    raised.add(item);
                    previousZ.add(item.getTranslationZ());
                    item.setTranslationZ(dp(8));
                    ViewGroup parent = (ViewGroup) item.getParent();
                    parent.setClipChildren(false);
                    parent.setClipToPadding(false);
                }
                dragging = true;
                originalForeground = card.getForeground();
                card.setForeground(dragOutline(3));
                if (android.animation.ValueAnimator.areAnimatorsEnabled()) {
                    liftWiggle = android.animation.ObjectAnimator.ofFloat(card, View.ROTATION, 0f, 5f, -5f, 0f);
                    liftWiggle.setDuration(250);
                    liftWiggle.start();
                }
            }

            @Override public boolean onTouch(View view, MotionEvent event) {
                float dx = event.getRawX() - downX;
                float dy = event.getRawY() - downY;
                switch (event.getActionMasked()) {
                    case MotionEvent.ACTION_DOWN:
                        downX = event.getRawX();
                        downY = event.getRawY();
                        view.getParent().requestDisallowInterceptTouchEvent(true);
                        view.setPressed(true);
                        view.postDelayed(lift, ViewConfiguration.getLongPressTimeout());
                        return true;
                    case MotionEvent.ACTION_MOVE:
                        if (Math.hypot(dx, dy) > slop) {
                            view.removeCallbacks(lift);
                            liftCard();
                        }
                        if (dragging) {
                            card.setTranslationX(dx);
                            card.setTranslationY(dy);
                            previewDragSwap(seat, dragDestination(seat, cardBounds, dx, dy), cardBounds);
                        }
                        return true;
                    case MotionEvent.ACTION_UP:
                    case MotionEvent.ACTION_CANCEL:
                        view.removeCallbacks(lift);
                        view.setPressed(false);
                        view.getParent().requestDisallowInterceptTouchEvent(false);
                        boolean completed = event.getActionMasked() == MotionEvent.ACTION_UP;
                        if (dragging) {
                            int target = completed ? dragDestination(seat, cardBounds, dx, dy) : -1;
                            highlightDragTarget(-1);
                            for (View other : seatCards) {
                                other.animate().cancel();
                                other.setTranslationX(0);
                                other.setTranslationY(0);
                            }
                            if (liftWiggle != null) liftWiggle.cancel();
                            card.setRotation(0);
                            card.setForeground(originalForeground);
                            card.setTranslationX(0);
                            card.setTranslationY(0);
                            for (int i = 0; i < raised.size(); i++) raised.get(i).setTranslationZ(previousZ.get(i));
                            raised.clear();
                            previousZ.clear();
                            dragging = false;
                            if (target >= 0) swapSeatPlayers(seat, target);
                        } else if (completed && Math.hypot(dx, dy) <= slop) {
                            view.performClick();
                        }
                        return true;
                    default:
                        return true;
                }
            }
        });
    }

    private int dragDestination(int source, Rect[] bounds, float dx, float dy) {
        Rect dragged = new Rect(bounds[source]);
        dragged.offset(Math.round(dx), Math.round(dy));
        int target = source;
        int largestOverlap = 0;
        for (int seat = 0; seat < bounds.length; seat++) {
            Rect overlap = new Rect(bounds[seat]);
            if (overlap.intersect(dragged)) {
                int area = overlap.width() * overlap.height();
                if (area > largestOverlap || (area == largestOverlap && seat == source)) {
                    target = seat;
                    largestOverlap = area;
                }
            }
        }
        return target == source ? -1 : target;
    }

    private void swapSeatPlayers(int source, int target) {
        String name = names[source];
        names[source] = names[target];
        names[target] = name;
        int starsAtSource = stars[source];
        stars[source] = stars[target];
        stars[target] = starsAtSource;
        java.util.Collections.swap(giftsBySeat, source, target);
        java.util.Collections.swap(yakumansBySeat, source, target);
        render();
    }

    private void previewDragSwap(int source, int target, Rect[] bounds) {
        if (dragTarget == target) return;
        int previous = dragTarget;
        highlightDragTarget(target);
        if (previous >= 0) animateSeatPreview(seatCards[previous], 0, 0);
        if (target >= 0) {
            animateSeatPreview(seatCards[target],
                    bounds[source].left - bounds[target].left,
                    bounds[source].top - bounds[target].top);
        }
    }

    private void animateSeatPreview(View card, float x, float y) {
        card.animate().cancel();
        card.animate().translationX(x).translationY(y).setDuration(160).start();
    }

    private void highlightDragTarget(int target) {
        if (dragTarget == target) return;
        if (dragTarget >= 0) seatCards[dragTarget].setForeground(null);
        dragTarget = target;
        if (target >= 0) seatCards[target].setForeground(dragOutline(2));
    }

    private GradientDrawable dragOutline(int width) {
        GradientDrawable outline = background(Color.TRANSPARENT, TEAL, 12);
        outline.setStroke(dp(width), TEAL);
        return outline;
    }

    private LinearLayout card(int position) {
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        seatCards[position] = card;
        card.setTag(SeatEditorWindow.cardTag(position));
        card.addOnAttachStateChangeListener(new View.OnAttachStateChangeListener() {
            @Override public void onViewAttachedToWindow(View view) {
                for (View current = view; current != board && current.getParent() instanceof ViewGroup;
                     current = (View) current.getParent()) {
                    ViewGroup parent = (ViewGroup) current.getParent();
                    parent.setClipChildren(false);
                    parent.setClipToPadding(false);
                }
            }

            @Override public void onViewDetachedFromWindow(View view) {}
        });
        card.setPadding(dp(8), dp(CARD_VERTICAL_PADDING), dp(8), dp(CARD_VERTICAL_PADDING));
        boolean duplicateName = hasDuplicateName(position);
        GradientDrawable cardBackground = background(duplicateName ? 0xBFFFD6D6 : 0xBFFFFFFF,
                duplicateName ? 0xFFCF3333 : 0xFFB8B8B8, 12);
        if (duplicateName) cardBackground.setStroke(dp(3), 0xFFCF3333);
        card.setBackground(cardBackground);

        LinearLayout top = new LinearLayout(this);
        top.setGravity(Gravity.CENTER_VERTICAL);
        int windIndex = (position - east + WINDS.length) % WINDS.length;
        String wind = WINDS[windIndex];
        TextView direction = label(wind, 18, true);
        direction.setGravity(Gravity.CENTER);
        direction.setTextColor(position == east ? Color.WHITE : TEAL);
        direction.setBackground(background(position == east ? TEAL : Color.WHITE, TEAL, 6));
        direction.setContentDescription(wind + " 자리, 동가로 지정");
        direction.setOnClickListener(view -> { east = position; render(); });
        top.addView(direction, dp(36), dp(CARD_CONTROL_HEIGHT));

        TextView score = label(scores[position] == null ? "—" : numberFormat.format(scores[position]), 17, true);
        score.setGravity(Gravity.CENTER);
        score.setContentDescription(wind + " 점수 " + score.getText());

        score.setBackground(background(0x24146653, Color.TRANSPARENT, 8));
        scoreLabels[position] = score;
        LinearLayout.LayoutParams scoreParams = new LinearLayout.LayoutParams(0, dp(CARD_CONTROL_HEIGHT), 1);
        scoreParams.leftMargin = dp(8);
        top.addView(score, scoreParams);
        card.addView(top);

        LinearLayout nameRow = new LinearLayout(this);
        nameRow.setGravity(Gravity.CENTER_VERTICAL);
        ImageButton microphone = pickerIcon(android.R.drawable.ic_btn_speak_now, "음성으로 작사 찾기");
        microphone.setOnClickListener(view -> showPicker(position, PlayerPickerPopup.Mode.VOICE));
        nameRow.addView(microphone, dp(44), dp(CARD_CONTROL_HEIGHT));

        TextView name = label(names[position].isEmpty() ? SEAT_NAMES[windIndex] : names[position], 18, true);
        name.setTextColor(TEAL);
        name.setGravity(Gravity.CENTER);
        name.setSingleLine();
        if (duplicateName) name.setContentDescription(names[position] + ", 중복 작사");
        name.setOnClickListener(view -> showPicker(position, PlayerPickerPopup.Mode.RECENT));
        nameRow.addView(name, new LinearLayout.LayoutParams(0, -1, 1));

        card.addView(nameRow, new LinearLayout.LayoutParams(-1, 0, 1));
        int gifts = giftsBySeat.get(position).size();
        int yakumans = yakumansBySeat.get(position).size();
        String extrasLabel = gifts == 0 && yakumans == 0 ? "역만 / 후원" : "역만 " + yakumans + " / 후원 " + gifts;
        LinearLayout extras = new LinearLayout(this);
        extras.setGravity(Gravity.CENTER_VERTICAL);
        extras.setPadding(dp(5), 0, dp(5), 0);
        String starLabel = "별 " + stars[position];
        TextView starCount = label(starLabel, 14, true);
        starCount.setTextColor(TEAL);
        starCount.setSingleLine();
        extras.addView(starCount, -2, -1);
        TextView extrasCount = label(extrasLabel, 14, true);
        extrasCount.setTextColor(TEAL);
        extrasCount.setSingleLine();
        extrasCount.setEllipsize(android.text.TextUtils.TruncateAt.END);
        extrasCount.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        extras.addView(extrasCount, new LinearLayout.LayoutParams(0, -1, 1));
        extras.setContentDescription(starLabel + ", " + extrasLabel);
        extras.setBackground(background(0x24146653, Color.TRANSPARENT, 6));
        extras.setOnClickListener(view -> {
            if (picker != null) picker.dismiss();
            extrasDialog = new PlayerExtrasDialog(this, board, position, directory, directoryWorker, popupPlayerName(position), popupWind(position),
                    giftsBySeat.get(position), yakumansBySeat.get(position), stars[position], (updatedGifts, updatedYakumans, updatedStars) -> {
                giftsBySeat.set(position, updatedGifts);
                yakumansBySeat.set(position, updatedYakumans);
                stars[position] = updatedStars;
                render();
            });
            extrasDialog.setOnDismissListener(dialog -> extrasDialog = null);
            extrasDialog.show();
        });
        card.addView(extras, -1, dp(CARD_CONTROL_HEIGHT));
        card.setOnClickListener(view -> showPicker(position, PlayerPickerPopup.Mode.RECENT));
        enableSeatDrag(card, card, position);
        enableSeatDrag(name, card, position);
        score.setOnClickListener(view -> openScoreEditor(position));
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

    private void showPicker(int position, PlayerPickerPopup.Mode mode) {
        if (picker != null) picker.dismiss();
        picker = new PlayerPickerPopup(this, directory, directoryWorker, board, position, popupWind(position), mode, name -> {
            if (!names[position].isEmpty() && !names[position].equals(name)
                    && (!giftsBySeat.get(position).isEmpty() || !yakumansBySeat.get(position).isEmpty() || stars[position] != 0)) {
                new AlertDialog.Builder(this).setTitle("작사를 바꿀까요?")
                        .setMessage("이 작사에게 추가한 별·후원·역만을 현재 초안에서 지웁니다.")
                        .setNegativeButton("취소", null)
                        .setPositiveButton("변경", (dialog, which) -> {
                            giftsBySeat.get(position).clear();
                            yakumansBySeat.get(position).clear();
                            stars[position] = 0;
                            names[position] = name;
                            render();
                            advancePicker(position, mode);
                        }).show();
                return;
            }
            names[position] = name;
            render();
            advancePicker(position, mode);
        });
        picker.show();
    }

    private void advancePicker(int seat, PlayerPickerPopup.Mode mode) {
        if (editingGameID != 0) return;
        enteredNames |= 1 << seat;
        int next = nextUnenteredSeat(seat, enteredNames);
        if (next >= 0 && !isFinishing() && !isDestroyed()) showPicker(next, mode);
    }

    private int nextUnenteredSeat(int seat, int enteredSeats) {
        for (int offset = 1; offset < WINDS.length; offset++) {
            int candidate = (seat + offset) % WINDS.length;
            if ((enteredSeats & (1 << candidate)) == 0) return candidate;
        }
        return -1;
    }

    private String popupPlayerName(int seat) {
        return names[seat].isEmpty() ? "작사 미선택" : names[seat];
    }

    private String popupWind(int seat) {
        return WINDS[(seat - east + WINDS.length) % WINDS.length];
    }

    private void openScoreEditor(int seat) {
        if (picker != null) picker.dismiss();
        if (scoreEditor != null) return;
        int score = scores[seat] == null ? STARTING_SCORE : scores[seat];
        scoreEditor = new ScoreEntryDialog(this, board, seat, popupPlayerName(seat), popupWind(seat), score, remainingScore(seat), (value, usedRemainder) -> {
            scores[seat] = value;
            if (usedRemainder) remainderSeat = seat;
            updateScores();
            if (editingGameID != 0) return;
            enteredScores |= 1 << seat;
            int next = nextUnenteredSeat(seat, enteredScores);
            if (next >= 0 && !isFinishing() && !isDestroyed()) openScoreEditor(next);
        });
        scoreEditor.setOnDismissListener(dialog -> {
            scoreEditor = null;
            updateScores();
        });
        scoreEditor.show();
        updateScores();
    }

    private Integer remainingScore(int seat) {
        int remaining = REQUIRED_TOTAL - deposit;
        for (int position = 0; position < scores.length; position++) {
            if (position == seat) continue;
            if (scores[position] == null) return null;
            remaining -= scores[position];
        }
        return Math.abs(remaining) <= ScoreEntry.MAX_SCORE ? remaining : null;
    }

    private void adjustDeposit(int delta) {
        deposit += delta;
        int seat = remainderSeat;
        boolean adjusted = seat >= 0 && scores[seat] != null;
        if (adjusted) scores[seat] -= delta;
        render();
        if (adjusted) flashAdjustedCard(seatCards[seat]);
    }

    private void flashAdjustedCard(View card) {
        card.addOnLayoutChangeListener(new View.OnLayoutChangeListener() {
            @Override public void onLayoutChange(View view, int left, int top, int right, int bottom,
                                                 int oldLeft, int oldTop, int oldRight, int oldBottom) {
                if (right <= left || bottom <= top) return;
                view.removeOnLayoutChangeListener(this);
                showAdjustedCardFlash(view);
            }
        });
    }

    private void showAdjustedCardFlash(View card) {
        GradientDrawable flash = background(0x38FFDB40, 0xFFE67C00, 12);
        flash.setStroke(dp(4), 0xFFE67C00);
        flash.setBounds(0, 0, card.getWidth(), card.getHeight());
        card.getOverlay().add(flash);
        if (android.animation.ValueAnimator.areAnimatorsEnabled()) {
            android.animation.ObjectAnimator shake =
                    android.animation.ObjectAnimator.ofFloat(card, View.ROTATION, 0f, 5f, -5f, 0f);
            shake.setDuration(250);
            shake.start();
        }
        card.postDelayed(() -> card.getOverlay().remove(flash), 450);
    }

    private void updateScores() {
        if (reloadLineups != null && !draftFingerprint().equals(draftBaseline)) reloadLineups = null;
        for (int position = 0; position < scores.length; position++) {
            Integer value = scores[position];
            scoreLabels[position].setText(value == null ? "—" : numberFormat.format(value));
            int wind = (position - east + WINDS.length) % WINDS.length;
            scoreLabels[position].setContentDescription(WINDS[wind] + " 점수 " + scoreLabels[position].getText());
        }
        Integer total = total();
        String totalText = total == null ? "—" : numberFormat.format(total);
        totalLabel.setText(totalText);
        totalLabel.setContentDescription("점수 합계 " + totalText);
        registerButton.setEnabled(canRegister());
        registerButton.setAlpha(registerButton.isEnabled() ? 1f : 0.45f);
    }

    private Integer total() {
        int sum = deposit;
        for (int position = 0; position < scores.length; position++) {
            Integer score = scores[position];
            if (score == null) return null;
            sum += score;
        }
        return sum;
    }

    private boolean hasDuplicateName(int seat) {
        String name = names[seat].trim();
        if (name.isEmpty()) return false;
        for (int other = 0; other < names.length; other++) {
            if (other != seat && name.equals(names[other].trim())) return true;
        }
        return false;
    }

    private boolean canRegister() {
        for (int seat = 0; seat < names.length; seat++) {
            if (hasDuplicateName(seat)) return false;
        }
        return pendingRegistration == null && scoreEditor == null && reloadRequest == null
                && (editingGameID != 0
                    ? (!liveRegistration || (editingCanWrite && PlayerDirectory.NETWORK_ENABLED))
                        && !draftFingerprint().equals(draftBaseline)
                    : (!liveRegistration || PlayerDirectory.NETWORK_ENABLED)
                        && !Arrays.stream(scores).allMatch(Integer.valueOf(STARTING_SCORE)::equals))
                && Integer.valueOf(REQUIRED_TOTAL).equals(total())
                && !draftFingerprint().equals(lastRegisteredDraft);
    }

    private void reloadRecentPlayers() {
        if (reloadRequest != null || pendingRegistration != null) return;
        Object request = new Object();
        String originalDraft = draftFingerprint();
        reloadRequest = request;
        if (reloadLineups != null && originalDraft.equals(draftBaseline)) {
            finishReload(request, originalDraft, reloadLineups, (reloadIndex + 1) % reloadLineups.size());
            return;
        }
        render();
        directoryWorker.submit(() -> {
            try {
                List<PlayerDirectory.RecentLineup> lineups = directory.fetchRecentSeats();
                runOnUiThread(() -> finishReload(request, originalDraft, lineups, 0));
            } catch (IOException | JSONException error) {
                Log.w("Mavely", "최근 대국 작사 불러오기 실패: " + error.getClass().getSimpleName());
                runOnUiThread(() -> finishReload(request, originalDraft, null, 0));
            }
        });
    }

    private void finishReload(Object request, String originalDraft, List<PlayerDirectory.RecentLineup> lineups, int index) {
        if (reloadRequest != request || isFinishing() || isDestroyed()) return;
        reloadRequest = null;
        boolean available = scoreEditor == null && scoreScanDialog == null
                && extrasDialog == null && draftFingerprint().equals(originalDraft);
        PlayerDirectory.RecentLineup lineup = lineups != null && index < lineups.size() ? lineups.get(index) : null;
        boolean loaded = available && lineup != null && loadNames(lineup.names);
        if (loaded) {
            reloadLineups = lineups;
            reloadIndex = index;
            draftBaseline = draftFingerprint();
        } else if (available) {
            new AlertDialog.Builder(this).setTitle("최근 대국 불러오기")
                    .setMessage(lineups == null ? "최근 대국을 불러오지 못했어요. 작성 중인 기록은 유지했어요."
                            : "최근 대국의 네 작사를 확인할 수 없어요.")
                    .setPositiveButton("확인", null).show();
        }
        render();
        if (loaded && lineup.time != null && reloadButton != null) {
            Button anchor = reloadButton;
            anchor.addOnLayoutChangeListener(new View.OnLayoutChangeListener() {
                @Override public void onLayoutChange(View view, int left, int top, int right, int bottom,
                        int oldLeft, int oldTop, int oldRight, int oldBottom) {
                    view.removeOnLayoutChangeListener(this);
                    if (reloadButton == anchor && anchor.isAttachedToWindow() && hasWindowFocus()) {
                        showReloadTimestamp(anchor, lineup.time);
                    }
                }
            });
        }
    }

    private void showReloadTimestamp(Button anchor, String time) {
        dismissReloadTimestamp();
        TextView message = label(time, 14, true);
        message.setTextColor(Color.WHITE);
        message.setPadding(dp(10), dp(6), dp(10), dp(6));
        message.setBackground(background(0xD9000000, Color.TRANSPARENT, 8));
        int unspecified = View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED);
        message.measure(unspecified, unspecified);
        PopupWindow popup = new PopupWindow(message, message.getMeasuredWidth(), message.getMeasuredHeight(), false);
        popup.setTouchable(false);
        popup.setAnimationStyle(0);
        reloadTimestampPopup = popup;
        popup.showAsDropDown(anchor, (anchor.getWidth() - message.getMeasuredWidth()) / 2,
                -anchor.getHeight() - message.getMeasuredHeight() - dp(6));
        message.postDelayed(() -> {
            if (reloadTimestampPopup != popup) return;
            message.animate().alpha(0f).setDuration(1000)
                    .setInterpolator(new android.view.animation.LinearInterpolator())
                    .withEndAction(() -> {
                        if (reloadTimestampPopup == popup) dismissReloadTimestamp();
                    }).start();
        }, 2000);
    }

    private void dismissReloadTimestamp() {
        if (reloadTimestampPopup == null) return;
        PopupWindow popup = reloadTimestampPopup;
        reloadTimestampPopup = null;
        popup.dismiss();
    }

    private boolean loadNames(JSONObject latest) {
        if (latest.length() != WINDS.length) return false;
        String[] ordered = new String[names.length];
        Set<String> seen = new HashSet<>();
        for (int position = 0; position < ordered.length; position++) {
            String name = latest.optString(popupWind(position), "");
            if (name.isEmpty() || !seen.add(name)) return false;
            ordered[position] = name;
        }
        resetDraft();
        System.arraycopy(ordered, 0, names, 0, names.length);
        return true;
    }

    private String draftFingerprint() {
        JSONArray draft = new JSONArray();
        draft.put(east).put(deposit);
        for (int seat = 0; seat < names.length; seat++) {
            JSONArray player = new JSONArray();
            player.put(names[seat]).put(scores[seat]).put(stars[seat]);
            JSONArray gifts = new JSONArray();
            for (PlayerExtrasDialog.Item item : giftsBySeat.get(seat)) gifts.put(item.id);
            JSONArray yakumans = new JSONArray();
            for (PlayerExtrasDialog.Item item : yakumansBySeat.get(seat)) yakumans.put(item.id);
            draft.put(player.put(gifts).put(yakumans));
        }
        return draft.toString();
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
        final long gameID = editingGameID;
        JSONObject body = new JSONObject();
        try {
            if (gameID == 0) {
                body.put("game_id", JSONObject.NULL);
                body.put("date", ZonedDateTime.now(ZoneId.of("Asia/Seoul"))
                        .format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss", java.util.Locale.ROOT)));
            } else {
                body.put("game_id", gameID);
            }
            body.put("deposit", deposit);
            body.put("winds", new JSONArray(Arrays.asList(WINDS)));
            body.put("names", orderedNames);
            body.put("rates", rates);
            JSONArray orderedStars = new JSONArray();
            for (int wind = 0; wind < WINDS.length; wind++) orderedStars.put(stars[(east + wind) % WINDS.length]);
            body.put("stars", orderedStars);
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
            if (!liveRegistration) {
                String logTitle = gameID == 0 ? "모의 등록 JSON" : "가상 수정 PUT /api/history/new/ · ID " + gameID;
                Log.i("Mavely", logTitle + "\n" + body.toString(2));
            }
        } catch (JSONException error) {
            Log.e("Mavely", "등록 데이터 생성 실패", error);
            return;
        }

        if (!liveRegistration) {
            if (gameID == 0) {
                finishRegistration("가상등록 성공", "등록 JSON은 Logcat에서 확인할 수 있어요.");
            } else {
                editingGameID = 0;
                editingCanWrite = false;
                finishRegistration("가상 수정 성공", "수정 JSON은 Logcat에서 확인할 수 있어요.");
            }
            return;
        }

        PlayerDirectory registrationClient = directory;
        pendingRegistration = CompletableFuture.supplyAsync(() -> {
            try {
                if (gameID != 0) {
                    registrationClient.updateGame(gameID, body);
                    return true;
                }
                return registrationClient.register(body, STARTING_SCORE);
            } catch (IOException | JSONException error) {
                throw new java.util.concurrent.CompletionException(error);
            }
        });
        render();
        observeRegistration(pendingRegistration);
    }

    private void observeRegistration(CompletableFuture<Boolean> registration) {
        boolean updating = editingGameID != 0;
        registrationProgress = new AlertDialog.Builder(this)
                .setTitle(updating ? "수정 중…" : "등록 중…")
                .setMessage(updating ? "Mavely 기록을 수정하고 있어요." : "Mavely에 대국을 등록하고 있어요.")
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
                new AlertDialog.Builder(this).setTitle(updating ? "수정 실패" : "등록 실패")
                        .setMessage("등록 결과를 확인할 수 없어요. 입력한 내용은 유지했어요.")
                        .setPositiveButton("확인", null).show();
                return;
            }
            if (updating) {
                editingGameID = 0;
                editingCanWrite = false;
                finishRegistration("수정 성공", "Mavely 기록을 수정했어요.");
                return;
            }
            finishRegistration("등록 성공", receiptSaved ? "Mavely에 대국을 등록했어요."
                    : "대국은 등록됐지만 수정에 필요한 정보는 저장하지 못했어요.");
        }));
    }

    private void finishRegistration(String title, String message) {
        lastRegisteredDraft = draftFingerprint();
        enteredNames = 0;
        enteredScores = 0;
        draftBaseline = lastRegisteredDraft;
        reloadLineups = null;
        render();
        showEditingRecords(title + "\n" + message, true);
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
