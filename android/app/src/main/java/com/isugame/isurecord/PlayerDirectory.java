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
    private final SharedPreferences cache;
    private final RecentRegistrations registrations;

    PlayerDirectory(Context context) {
        cache = context.getSharedPreferences("mavely_directory", Context.MODE_PRIVATE);
        registrations = new RecentRegistrations(context);
    }

    List<String> members() { return cached("members"); }
    List<String> recent() { return cached("recent"); }

    org.json.JSONObject latestSeats() {
        try {
            return new JSONObject(cache.getString("latestSeats", "{}"));
        } catch (JSONException error) {
            return new JSONObject();
        }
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

    void refreshRecent() {
        registrations.reconcile(new JSONArray());
        if (!NETWORK_ENABLED) return;
        if (expired("recent", 10)) {
            try {
                JSONArray rows = new JSONObject(get(gamePath(5, null))).getJSONArray("results");
                registrations.reconcile(rows);
                Set<String> names = new LinkedHashSet<>();
                for (int i = 0; i < rows.length(); i++) {
                    JSONObject game = rows.getJSONObject(i);
                    for (int seat = 1; seat <= 4; seat++) {
                        String name = game.optString("name_" + seat, "");
                        if (!name.isEmpty()) names.add(name);
                    }
                }
                JSONObject latest = new JSONObject();
                if (rows.length() > 0) {
                    JSONObject game = rows.getJSONObject(0);
                    for (int seat = 1; seat <= 4; seat++) {
                        String wind = game.optString("wind_" + seat, "");
                        String name = game.optString("name_" + seat, "").trim();
                        if (!wind.isEmpty() && !name.isEmpty() && !latest.has(wind)) {
                            latest.put(wind, name);
                        }
                    }
                }
                cache.edit().putString("latestSeats", latest.toString()).apply();
                save("recent", new ArrayList<>(names));
                Log.d(TAG, "최근 대국 조회 완료 " + rows.length() + "건");
            } catch (IOException | JSONException error) {
                Log.w(TAG, "최근 대국 갱신 실패: " + error.getClass().getSimpleName());
            }
        } else {
            Log.d(TAG, "최근 대국 캐시");
        }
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
                    date = game.optString("date", "");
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

    boolean register(JSONObject body, int startingScore) throws IOException, JSONException {
        JSONObject receipt = new JSONObject(request("/api/history/new/", body));
        if (!"OK".equals(receipt.optString("message"))) throw new IOException("Registration rejected");
        return registrations.save(receipt, body, startingScore);
    }

    private static String get(String path) throws IOException {
        return request(path, null);
    }

    private static String request(String path, JSONObject body) throws IOException {
        if (!NETWORK_ENABLED) throw new IOException("Mavely disabled during camera testing");
        String route = path.split("\\?", 2)[0];
        String method = body == null ? "GET" : "POST";
        Log.d(TAG, "요청 " + method + " " + route);
        HttpURLConnection connection = (HttpURLConnection) new URL(API + path).openConnection();
        connection.setConnectTimeout(5000);
        connection.setReadTimeout(5000);
        try {
            if (body != null) {
                connection.setInstanceFollowRedirects(false);
                connection.setRequestMethod(method);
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
        String query = Normalizer.normalize(input.trim(), Normalizer.Form.NFC).toLowerCase(Locale.ROOT);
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
