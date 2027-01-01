package com.isugame.isurecord;

import android.graphics.Rect;
import android.graphics.RectF;

import com.google.mlkit.vision.text.Text;

import java.util.ArrayDeque;
import java.util.Arrays;

final class ScoreOcr {
    enum Table {
        REX("REX-III"), JP_COLOR("JP-COLOR"), CHINESE("중국탁");

        final String title;
        Table(String title) { this.title = title; }
        @Override public String toString() { return title; }
    }

    static final RectF[] GUIDES = {
            new RectF(.32f, .53f, .68f, .78f),
            new RectF(.69f, .36f, .98f, .64f),
            new RectF(.32f, .20f, .68f, .49f),
            new RectF(.02f, .36f, .31f, .64f)
    };

    private static final RectF[] REX_GUIDES = PanelCorrection.guides(true);
    private static final RectF[] CHINESE_GUIDES = PanelCorrection.guides(false);

    static RectF[] guides(Table table) {
        return table == Table.REX ? REX_GUIDES : table == Table.CHINESE ? CHINESE_GUIDES : GUIDES;
    }

    static final class Reading {
        final int score;
        final RectF rect;

        Reading(int score, RectF rect) {
            this.score = score;
            this.rect = rect;
        }
    }

    private final ArrayDeque<Reading[]> recent = new ArrayDeque<>();
    private final Reading[] confirmed = new Reading[4];

    static Reading[] read(Text text, int width, int height, Table table) {
        Reading[] result = new Reading[GUIDES.length];
        double[] nearest = {Double.MAX_VALUE, Double.MAX_VALUE, Double.MAX_VALUE, Double.MAX_VALUE};
        for (Text.TextBlock block : text.getTextBlocks()) {
            for (Text.Line line : block.getLines()) {
                add(line.getText(), line.getBoundingBox(), width, height, table, result, nearest);
                for (Text.Element element : line.getElements()) {
                    add(element.getText(), element.getBoundingBox(), width, height, table, result, nearest);
                }
            }
        }
        return result;
    }

    private static void add(String text, Rect bounds, int width, int height, Table table,
                            Reading[] readings, double[] nearest) {
        if (bounds == null) return;
        Integer score = parse(text, table);
        if (score == null) return;
        RectF rect = new RectF((float) bounds.left / width, (float) bounds.top / height,
                (float) bounds.right / width, (float) bounds.bottom / height);
        if (rect.height() < .018f) return;
        for (int seat = 0; seat < GUIDES.length; seat++) {
            RectF guide = guides(table)[seat];
            if (!guide.contains(rect.centerX(), rect.centerY())) continue;
            if (table == Table.CHINESE && seat == 0 &&
                    Math.min(rect.right,guide.right)-Math.max(rect.left,guide.left) < rect.width()*.75f) continue;
            double distance = Math.hypot((rect.centerX() - guide.centerX()) / guide.width(),
                    (rect.centerY() - guide.centerY()) / guide.height());
            if (distance >= nearest[seat]) continue;
            nearest[seat] = distance;
            readings[seat] = new Reading(score, rect);
        }
    }

    private static Integer parse(String text, Table table) {
        String normalized = text.replace('−', '-').replaceAll("[,\\s]", "");
        String digits = normalized.startsWith("-") ? normalized.substring(1) : normalized;
        int min = table == Table.REX ? (normalized.startsWith("-") ? 3 : 4) : table == Table.JP_COLOR ? 3 : 1;
        int max = table == Table.JP_COLOR ? 6 : 4;
        if (digits.length() < min || digits.length() > max || !digits.matches("[0-9]+")) return null;
        int value = Integer.parseInt(normalized);
        if (table != Table.JP_COLOR) {
            value *= 100;
            if (Math.abs(value) > ScoreEntry.MAX_SCORE) return null;
        }
        return value % 100 == 0 ? value : null;
    }

    Reading[] stabilize(Reading[] frame, Table table) {
        recent.addLast(frame);
        int window = table == Table.JP_COLOR ? 4 : (table == Table.REX ? 6 : 9);
        if (recent.size() > window) recent.removeFirst();
        if (table != Table.JP_COLOR) {
            int required = table == Table.REX ? 4 : 6;
            Reading[] partial = new Reading[frame.length];
            for (int seat = 0; seat < frame.length; seat++) {
                Reading candidate = null;
                for (Reading[] sample : recent) {
                    if (sample[seat] != null) candidate = sample[seat];
                }
                if (candidate == null) {
                    confirmed[seat] = null;
                    continue;
                }
                if (confirmed[seat] != null && candidate.score != confirmed[seat].score)
                    confirmed[seat] = null;
                int matches = 0;
                for (Reading[] sample : recent) {
                    if (sample[seat] != null && sample[seat].score == candidate.score) matches++;
                }
                if (matches >= required) {
                    confirmed[seat] = candidate;
                    // A partial result can be applied manually without a total check.
                    if (matches == recent.size()) partial[seat] = candidate;
                }
            }
            for (Reading seat : confirmed) if (seat == null) return partial;
            return confirmed.clone();
        }
        Reading[] stable = new Reading[frame.length];
        for (int seat = 0; seat < frame.length; seat++) {
            Reading candidate = null;
            int count = 0;
            for (Reading[] sample : recent) {
                Reading reading = sample[seat];
                if (reading == null) continue;
                if (candidate != null && candidate.score != reading.score) {
                    count = 0;
                    break;
                }
                candidate = reading;
                count++;
            }
            if (count >= 2) stable[seat] = candidate;
        }
        return stable;
    }

    void clear() {
        recent.clear();
        Arrays.fill(confirmed, null);
    }
}
