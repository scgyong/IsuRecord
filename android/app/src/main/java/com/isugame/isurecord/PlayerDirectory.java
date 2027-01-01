package com.isugame.isurecord;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;
import android.util.Log;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.text.Collator;
import java.text.Normalizer;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

final class PlayerDirectory {
    static final boolean NETWORK_ENABLED = true;
    private static final String API = "https://mavely-da8c3a6d88f9.herokuapp.com";
    private static final String TAG = "Mavely";
    private static final String INITIALS = "ㄱㄲㄴㄷㄸㄹㅁㅂㅃㅅㅆㅇㅈㅉㅊㅋㅌㅍㅎ";
    private static final long MINUTE = 60_000;
    private static final String RECENT_PAGE_KEY = "recent_first_page";
    private static final int RECENT_PAGE_SIZE = 5;
    private final SharedPreferences cache;
    private final RecentRegistrations registrations;

    PlayerDirectory(Context context) {
        cache = context.getSharedPreferences("mavely_directory", Context.MODE_PRIVATE);
        registrations = new RecentRegistrations(context);
    }

    List<String> members() { return cached("members"); }
    List<String> recent() { return cached("recent"); }

    void pruneRecentRegistrations() {
        registrations.reconcile(new JSONArray());
    }

    void refresh() {
        refreshRecent();
        if (!NETWORK_ENABLED) return;

        if (expired("members", 30)) {
            try {
                JSONArray rows = new JSONArray(get("/api/members/"));
                Set<String> names = new LinkedHashSet<>();
                for (int i = 0; i < rows.length(); i++) {
                    String name = rows.getJSONObject(i).getString("name");
                    if (!name.isEmpty()) names.add(name);
                }
                List<String> sorted = new ArrayList<>(names);
                sorted.sort(Collator.getInstance(Locale.KOREAN));
                save("members", sorted);
                Log.d(TAG, "작사 목록 조회 완료 " + sorted.size() + "건");
            } catch (IOException | JSONException error) {
                Log.w(TAG, "작사 목록 갱신 실패: " + error.getClass().getSimpleName());
            }
        } else {
            Log.d(TAG, "작사 목록 캐시");
        }

    }

    private void refreshRecent() {
        pruneRecentRegistrations();
        if (!NETWORK_ENABLED) return;
        try {
            fetchFirstRecentPage(false);
        } catch (IOException | JSONException error) {
            Log.w(TAG, "최근 대국 갱신 실패: " + error.getClass().getSimpleName());
        }
    }

    private synchronized JSONObject fetchFirstRecentPage(boolean force) throws IOException, JSONException {
        if (!force && !expired(RECENT_PAGE_KEY, 10)) {
            String cached = cache.getString(RECENT_PAGE_KEY, null);
            if (cached != null) {
                try {
                    JSONObject page = new JSONObject(cached);
                    page.getJSONArray("results");
                    Log.d(TAG, "최근 대국 캐시");
                    return page;
                } catch (JSONException ignored) {
                    // Fetch a fresh page if the saved response cannot be read.
                }
            }
        }

        JSONObject page = fetchRecentPage(1, RECENT_PAGE_SIZE);
        storeFirstRecentPage(page);
        return page;
    }

    private synchronized void storeFirstRecentPage(JSONObject page) throws JSONException {
        JSONArray rows = page.getJSONArray("results");
        registrations.reconcile(rows);
        Set<String> names = new LinkedHashSet<>();
        for (int i = 0; i < rows.length(); i++) {
            JSONObject game = rows.getJSONObject(i);
            for (int seat = 1; seat <= 4; seat++) {
                String name = game.optString("name_" + seat, "");
                if (!name.isEmpty()) names.add(name);
            }
        }
        long now = System.currentTimeMillis();
        cache.edit().putString(RECENT_PAGE_KEY, page.toString())
                .putLong(RECENT_PAGE_KEY + ":time", now)
                .putString("recent", new JSONArray(new ArrayList<>(names)).toString())
                .putLong("recent:time", now)
                .apply();
        Log.d(TAG, "공용 최근 대국 캐시 갱신 " + rows.length() + "건");
    }

    private JSONObject fetchRecentPage(int page, int pageSize) throws IOException, JSONException {
        JSONObject response = new JSONObject(get("/api/new_games/?page=" + page + "&page_size="
                + pageSize + "&ordering=-date"));
        Log.d(TAG, "최근 대국 서버 응답 page=" + page + " page_size=" + pageSize
                + " · " + response.getJSONArray("results").length() + "건");
        return response;
    }

    private synchronized void invalidateRecentPage() {
        cache.edit().remove(RECENT_PAGE_KEY).remove(RECENT_PAGE_KEY + ":time").apply();
    }

    static final class RecentLineup {
        final JSONObject names;
        final String time;

        RecentLineup(JSONObject names, String time) {
            this.names = names;
            this.time = time;
        }
    }

    private static final java.util.regex.Pattern RECORD_TIME =
            java.util.regex.Pattern.compile("[ T]([0-2][0-9]:[0-5][0-9])");

    List<RecentLineup> fetchRecentSeats() throws IOException, JSONException {
        JSONArray rows = fetchFirstRecentPage(true).getJSONArray("results");
        List<RecentLineup> lineups = new ArrayList<>();
        for (int i = 0; i < Math.min(rows.length(), RECENT_PAGE_SIZE); i++) {
            JSONObject game = rows.getJSONObject(i);
            JSONObject lineup = new JSONObject();
            for (int seat = 1; seat <= 4; seat++) {
                String wind = game.optString("wind_" + seat, "");
                String name = game.optString("name_" + seat, "").trim();
                if (!wind.isEmpty() && !name.isEmpty() && !lineup.has(wind)) lineup.put(wind, name);
            }
            String timestamp = game.optString("date") + " " + game.optString("created_at");
            java.util.regex.Matcher time = RECORD_TIME.matcher(timestamp);
            lineups.add(new RecentLineup(lineup, time.find() ? time.group(1) : null));
        }
        return lineups;
    }

    private static final java.util.regex.Pattern RECORD_DATE_TIME =
            java.util.regex.Pattern.compile("[0-9]{4}-[0-9]{2}-[0-9]{2}[ T][0-2][0-9]:[0-5][0-9]");

    private static String recordDateTime(JSONObject game) {
        String timestamps = game.optString("date") + " " + game.optString("created_at");
        java.util.regex.Matcher match = RECORD_DATE_TIME.matcher(timestamps);
        return match.find() ? match.group().replace('T', ' ') : "";
    }

    java.util.Map<String, String> knownDates(List<String> candidates) {
        java.util.Map<String, String> dates = new java.util.HashMap<>();
        try {
            JSONArray rows = new JSONObject(cache.getString(RECENT_PAGE_KEY, "{}")).optJSONArray("results");
            for (int i = 0; rows != null && i < rows.length(); i++) {
                JSONObject game = rows.getJSONObject(i);
                String date = recordDateTime(game);
                if (date.isEmpty()) continue;
                for (int seat = 1; seat <= 4; seat++) {
                    dates.putIfAbsent(game.optString("name_" + seat), date);
                }
            }
        } catch (JSONException ignored) {
            // Individual date cache can still supply known dates.
        }
        for (String name : candidates) {
            String key = "latest:" + name;
            if (!dates.containsKey(name) && !expired(key, 10)) {
                String date = cache.getString(key, "");
                java.util.regex.Matcher match = RECORD_DATE_TIME.matcher(date);
                if (match.find()) dates.put(name, match.group().replace('T', ' '));
            }
        }
        return dates;
    }

    java.util.Map<String, String> latestDates(List<String> candidates) {
        java.util.Map<String, String> dates = new java.util.HashMap<>();
        List<String> missing = new ArrayList<>();
        for (String name : candidates) {
            String key = "latest:" + name;
            if (expired(key, 10)) missing.add(name);
            else dates.put(name, cache.getString(key, ""));
        }
        if (missing.size() < 2) return dates;

        for (String name : missing) {
            if (Thread.currentThread().isInterrupted()) break;
            try {
                JSONArray rows = new JSONObject(get(gamePath(1, name))).getJSONArray("results");
                String date = "";
                if (rows.length() > 0) {
                    JSONObject game = rows.getJSONObject(0);
                    boolean contains = false;
                    for (int seat = 1; seat <= 4; seat++) {
                        contains |= name.equals(game.optString("name_" + seat));
                    }
                    if (!contains) continue;
                    date = recordDateTime(game);
                }
                String key = "latest:" + name;
                cache.edit().putString(key, date).putLong(key + ":time", System.currentTimeMillis()).apply();
                dates.put(name, date);
                Log.d(TAG, "작사별 마지막 대국 조회 완료 " + rows.length() + "건");
            } catch (IOException | JSONException error) {
                Log.w(TAG, "작사별 대국 조회 실패: " + error.getClass().getSimpleName());
            }
        }
        return dates;
    }

    private String gamePath(int size, String member) {
        Uri.Builder query = Uri.parse("/api/new_games/").buildUpon()
                .appendQueryParameter("page", "1")
                .appendQueryParameter("page_size", Integer.toString(size))
                .appendQueryParameter("ordering", "-date");
        if (member != null) query.appendQueryParameter("names__contains", member);
        return query.build().toString();
    }

    List<PlayerExtrasDialog.Item> fetchExtras(boolean gifts, boolean reload) throws IOException, JSONException {
        String key = gifts ? "giftCatalog" : "yakumanCatalog";
        String cached = cache.getString(key, null);
        if (!reload && cached != null) {
            Log.d(TAG, key + " 목록 캐시");
            return PlayerExtrasDialog.readItems(new JSONArray(cached));
        }
        String path = gifts ? "/api/gifts/?is_from_comment=true&is_public=true"
                : "/api/awards/?is_from_comment=true";
        try {
            JSONArray raw = new JSONArray(get(path));
            JSONArray valid = new JSONArray();
            for (int i = 0; i < raw.length(); i++) {
                JSONObject item = raw.getJSONObject(i);
                if (!gifts || item.optBoolean("is_valid")) valid.put(item);
            }
            List<PlayerExtrasDialog.Item> items = PlayerExtrasDialog.readItems(valid);
            Collator order = Collator.getInstance(Locale.KOREAN);
            items.sort((a, b) -> order.compare(a.name, b.name));
            cache.edit().putString(key, PlayerExtrasDialog.encodeItems(items).toString()).apply();
            return items;
        } catch (IOException | JSONException error) {
            Log.w(TAG, "목록 조회 실패 " + key + " " + error.getClass().getSimpleName());
            throw error;
        }
    }

    static final class EditingRecord {
        final JSONObject game;
        final long id;
        final boolean canWrite;

        EditingRecord(JSONObject game, boolean canWrite) throws JSONException {
            this.game = game;
            id = game.getLong("id");
            this.canWrite = canWrite;
        }
    }

    List<EditingRecord> fetchEditingRecords(boolean debug) throws IOException, JSONException {
        long cutoff = System.currentTimeMillis() - RecentRegistrations.RETENTION_MS;
        JSONArray rows = new JSONArray();
        Set<Long> seen = new java.util.HashSet<>();
        int pageSize = 100;
        for (int page = 1; ; page++) {
            JSONObject response = fetchRecentPage(page, pageSize);
            JSONArray results = response.getJSONArray("results");
            List<Long> serverIDs = new ArrayList<>();
            for (int i = 0; i < results.length(); i++) {
                serverIDs.add(results.getJSONObject(i).getLong("id"));
            }
            Log.d(TAG, "수정 조회 서버 ID page=" + page + " " + serverIDs);
            if (page == 1) {
                Log.d(TAG, "수정 조회 첫 페이지 · 40295 포함=" + serverIDs.contains(40295L));
                JSONArray latest = new JSONArray();
                for (int i = 0; i < Math.min(results.length(), RECENT_PAGE_SIZE); i++) {
                    latest.put(results.getJSONObject(i));
                }
                storeFirstRecentPage(new JSONObject().put("results", latest));
            }
            int previousCount = rows.length();
            for (int i = 0; i < results.length(); i++) {
                JSONObject game = results.getJSONObject(i);
                if (seen.add(serverIDs.get(i))) rows.put(game);
            }
            if (rows.length() == previousCount || response.isNull("next")) break;
            JSONObject last = results.getJSONObject(results.length() - 1);
            long createdAt = RecentRegistrations.serverTime(last.optString("created_at"));
            if (createdAt > 0 && createdAt <= cutoff) break;
        }
        registrations.reconcile(rows);
        Set<Long> ids = new java.util.HashSet<>();
        for (JSONObject item : registrations.editableEntries()) ids.add(item.getLong("game_id"));
        List<EditingRecord> records = new ArrayList<>();
        Set<Long> previewIDs = new java.util.HashSet<>();
        if (debug) {
            long[] preferredIDs = {40295, 40360, 40341};
            for (long preferredID : preferredIDs) {
                if (seen.contains(preferredID)) previewIDs.add(preferredID);
            }
            for (int i = 0; i < rows.length() && previewIDs.size() < preferredIDs.length; i++) {
                previewIDs.add(rows.getJSONObject(i).getLong("id"));
            }
        }
        for (int i = 0; i < rows.length(); i++) {
            JSONObject game = rows.getJSONObject(i);
            long id = game.getLong("id");
            if (ids.contains(id) || previewIDs.contains(id)) {
                records.add(new EditingRecord(game, ids.contains(id)));
            }
        }
        List<Long> listedIDs = new ArrayList<>();
        for (EditingRecord record : records) listedIDs.add(record.id);
        Log.d(TAG, "수정 목록 ID " + listedIDs);
        return records;
    }

    EditingRecord fetchEditingDetail(EditingRecord record) throws IOException, JSONException {
        JSONObject game = new JSONObject(get("/api/new_games/" + record.id + "/"));
        if (game.getLong("id") != record.id) throw new JSONException("Unexpected game ID");
        return new EditingRecord(game, record.canWrite);
    }

    void updateGame(long id, JSONObject body) throws IOException, JSONException {
        String token = writeToken(id);
        request("/api/history/new/", "PUT", body, token);
        invalidateRecentPage();
    }

    void deleteGame(long id) throws IOException, JSONException {
        request("/api/new_games/" + id + "/", "DELETE", null, writeToken(id));
        invalidateRecentPage();
    }

    private String writeToken(long id) throws IOException, JSONException {
        for (JSONObject item : registrations.editableEntries()) {
            if (item.getLong("game_id") == id) {
                String token = item.getString("write_token");
                if (!token.isEmpty()) return token;
            }
        }
        throw new IOException("Missing or expired write token");
    }

    boolean register(JSONObject body, int startingScore) throws IOException, JSONException {
        JSONObject receipt = new JSONObject(request("/api/history/new/", body));
        if (!"OK".equals(receipt.optString("message"))) throw new IOException("Registration rejected");
        boolean stored = registrations.save(receipt, body, startingScore);
        invalidateRecentPage();
        return stored;
    }

    private static String get(String path) throws IOException {
        return request(path, null);
    }

    private static String request(String path, JSONObject body) throws IOException {
        return request(path, body == null ? "GET" : "POST", body, null);
    }

    private static String request(String path, String method, JSONObject body, String writeToken) throws IOException {
        if (!NETWORK_ENABLED) throw new IOException("Mavely disabled during camera testing");
        String route = path.split("\\?", 2)[0];
        Log.d(TAG, "요청 " + method + " " + route);
        HttpURLConnection connection = (HttpURLConnection) new URL(API + path).openConnection();
        if (route.startsWith("/api/new_games/")) connection.setUseCaches(false);
        connection.setConnectTimeout(5000);
        connection.setReadTimeout(5000);
        try {
            connection.setRequestMethod(method);
            connection.setRequestProperty("Accept", "application/json");
            if (!"GET".equals(method)) connection.setInstanceFollowRedirects(false);
            if (writeToken != null) connection.setRequestProperty("X-Game-Write-Token", writeToken);
            if (body != null) {
                connection.setDoOutput(true);
                connection.setRequestProperty("Content-Type", "application/json");
                byte[] payload = body.toString().getBytes(StandardCharsets.UTF_8);
                connection.setFixedLengthStreamingMode(payload.length);
                try (OutputStream output = connection.getOutputStream()) {
                    output.write(payload);
                }
            }
            int status = connection.getResponseCode();
            Log.d(TAG, "응답 " + method + " " + route + " HTTP " + status);
            if (status < 200 || status >= 300) throw new IOException("HTTP " + status);
            try (InputStream input = connection.getInputStream();
                 ByteArrayOutputStream output = new ByteArrayOutputStream()) {
                byte[] buffer = new byte[4096];
                for (int count; (count = input.read(buffer)) != -1; ) {
                    output.write(buffer, 0, count);
                }
                Log.d(TAG, "응답 본문 " + output.size() + " bytes");
                return new String(output.toByteArray(), StandardCharsets.UTF_8);
            }
        } catch (IOException error) {
            Log.w(TAG, "요청 실패 " + method + " " + route + " " + error.getClass().getSimpleName());
            throw error;
        } finally {
            connection.disconnect();
        }
    }

    private boolean expired(String key, long minutes) {
        return System.currentTimeMillis() - cache.getLong(key + ":time", 0) >= minutes * MINUTE;
    }

    private List<String> cached(String key) {
        try {
            JSONArray rows = new JSONArray(cache.getString(key, "[]"));
            List<String> values = new ArrayList<>();
            for (int i = 0; i < rows.length(); i++) values.add(rows.getString(i));
            return values;
        } catch (JSONException error) {
            return Collections.emptyList();
        }
    }

    private void save(String key, List<String> values) {
        cache.edit().putString(key, new JSONArray(values).toString())
                .putLong(key + ":time", System.currentTimeMillis()).apply();
    }

    static boolean matches(String name, String input) {
        String letters = Normalizer.normalize(name, Normalizer.Form.NFC).toLowerCase(Locale.ROOT);
        String query = Normalizer.normalize(input.replaceAll("[\\p{javaWhitespace}\\p{Z}]+", ""), Normalizer.Form.NFC).toLowerCase(Locale.ROOT);
        for (int start = 0; start <= letters.length() - query.length(); start++) {
            int offset = 0;
            for (; offset < query.length(); offset++) {
                char term = query.charAt(offset);
                char letter = letters.charAt(start + offset);
                if (letter != term && (term >= 0xAC00 && term <= 0xD7A3
                        || initial(term) < 0 || initial(term) != initial(letter))) break;
            }
            if (offset == query.length()) return true;
        }
        return false;
    }

    private static int initial(char letter) {
        if (letter >= 0xAC00 && letter <= 0xD7A3) return (letter - 0xAC00) / 588;
        if (letter >= 0x1100 && letter <= 0x1112) return letter - 0x1100;
        return INITIALS.indexOf(letter);
    }

    static int speechScore(String name, String transcript) {
        String spoken = transcript.toLowerCase(Locale.ROOT).replaceAll("[^\\p{L}]", "");
        String candidate = name.toLowerCase(Locale.ROOT).replaceAll("[^\\p{L}]", "");
        if (!spoken.matches(".*[a-z].*")) candidate = candidate.replaceFirst("[a-z]+$", "");
        String source = Normalizer.normalize(spoken, Normalizer.Form.NFD);
        String target = Normalizer.normalize(candidate, Normalizer.Form.NFD);
        if (source.isEmpty() || target.isEmpty()) return 0;
        int[] row = new int[target.length() + 1];
        for (int i = 0; i < row.length; i++) row[i] = i;
        for (int i = 0; i < source.length(); i++) {
            int diagonal = row[0];
            row[0] = i + 1;
            for (int j = 0; j < target.length(); j++) {
                int previous = row[j + 1];
                row[j + 1] = Math.min(Math.min(row[j] + 1, previous + 1),
                        diagonal + (source.charAt(i) == target.charAt(j) ? 0 : 1));
                diagonal = previous;
            }
        }
        int length = Math.max(source.length(), target.length());
        return 100 * (length - row[target.length()]) / length;
    }
}
