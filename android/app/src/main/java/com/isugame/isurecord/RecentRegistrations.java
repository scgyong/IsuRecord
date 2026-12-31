package com.isugame.isurecord;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.time.Instant;
import java.time.LocalDateTime;
import java.time.OffsetDateTime;
import java.time.ZoneId;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;

final class RecentRegistrations {
    private static final String KEY = "registrations";
    private static final long HOUR_MS = 3_600_000;
    private static final Object LOCK = new Object();
    private final SharedPreferences storage;

    RecentRegistrations(Context context) {
        storage = context.getSharedPreferences("mavely_recent_registrations", Context.MODE_PRIVATE);
    }

    // Called only after a successful server response. The mock path has no receipt.
    boolean save(JSONObject receipt, JSONObject registration, int startingScore) {
        long id = receipt.optLong("game_id", 0);
        Object token = receipt.opt("write_token");
        if (!"OK".equals(receipt.optString("message")) || id <= 0
                || !(token instanceof String) || ((String) token).isEmpty()) return false;

        synchronized (LOCK) {
            try {
                JSONObject entries = read();
                String key = Long.toString(id);
                JSONObject previous = entries.optJSONObject(key);
                long createdAt = previous == null ? 0 : previous.optLong("createdAt");
                if (createdAt == 0) createdAt = serverTime(receipt.optString("created_at"));
                JSONArray rates = registration.getJSONArray("rates");
                JSONArray scores = new JSONArray();
                for (int i = 0; i < rates.length(); i++) scores.put(rates.getInt(i) + startingScore);
                entries.put(key, new JSONObject()
                        .put("game_id", id)
                        .put("write_token", token)
                        .put("createdAt", createdAt)
                        .put("names", registration.getJSONArray("names"))
                        .put("scores", scores)
                        .put("deposit", registration.getInt("deposit")));
                prune(entries, System.currentTimeMillis());
                return write(entries) && entries.has(key);
            } catch (JSONException error) {
                return false;
            }
        }
    }

    void reconcile(JSONArray recentGames) {
        synchronized (LOCK) {
            if (!storage.contains(KEY)) return;
            try {
                JSONObject entries = read();
                for (int i = 0; i < recentGames.length(); i++) {
                    JSONObject game = recentGames.getJSONObject(i);
                    JSONObject entry = entries.optJSONObject(Long.toString(game.optLong("id")));
                    if (entry != null && entry.optLong("createdAt") == 0) {
                        entry.put("createdAt", serverTime(game.optString("created_at")));
                    }
                }
                prune(entries, System.currentTimeMillis());
                write(entries);
            } catch (JSONException error) {
                // Preserve the existing data if it cannot be decoded.
            }
        }
    }

    List<JSONObject> editableEntries() throws JSONException {
        synchronized (LOCK) {
            JSONObject entries = read();
            long now = System.currentTimeMillis();
            if (prune(entries, now)) write(entries);
            List<JSONObject> editable = new ArrayList<>();
            for (java.util.Iterator<String> keys = entries.keys(); keys.hasNext();) {
                JSONObject entry = entries.getJSONObject(keys.next());
                long createdAt = entry.optLong("createdAt");
                if (createdAt > 0 && createdAt <= now) editable.add(entry);
            }
            editable.sort(Comparator.comparingLong((JSONObject entry) -> entry.optLong("createdAt")).reversed());
            return editable;
        }
    }

    JSONObject webWriteTokens() throws JSONException {
        synchronized (LOCK) {
            JSONObject entries = read();
            long now = System.currentTimeMillis();
            if (prune(entries, now)) write(entries);
            JSONObject tokens = new JSONObject();
            for (java.util.Iterator<String> keys = entries.keys(); keys.hasNext();) {
                String id = keys.next();
                JSONObject entry = entries.getJSONObject(id);
                if (entry.optLong("createdAt") <= now) {
                    tokens.put("game_write_token:" + id, entry.getString("write_token"));
                }
            }
            return tokens;
        }
    }

    void remove(long id) throws JSONException {
        synchronized (LOCK) {
            JSONObject entries = read();
            entries.remove(Long.toString(id));
            write(entries);
        }
    }

    private JSONObject read() throws JSONException {
        return new JSONObject(storage.getString(KEY, "{}"));
    }

    private boolean write(JSONObject entries) {
        return storage.edit().putString(KEY, entries.toString()).commit();
    }

    private static boolean prune(JSONObject entries, long now) throws JSONException {
        boolean changed = false;
        for (java.util.Iterator<String> keys = entries.keys(); keys.hasNext();) {
            long createdAt = entries.getJSONObject(keys.next()).optLong("createdAt");
            if (createdAt > 0 && now - createdAt >= HOUR_MS) {
                keys.remove();
                changed = true;
            }
        }
        return changed;
    }

    static long serverTime(String value) {
        String normalized = value.replace(' ', 'T');
        try {
            return OffsetDateTime.parse(normalized).toInstant().toEpochMilli();
        } catch (DateTimeParseException error) {
            try {
                Instant instant = LocalDateTime.parse(normalized).atZone(ZoneId.of("Asia/Seoul")).toInstant();
                return instant.toEpochMilli();
            } catch (DateTimeParseException invalidDate) {
                return 0;
            }
        }
    }
}
