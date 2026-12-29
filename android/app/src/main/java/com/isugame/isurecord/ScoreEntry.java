package com.isugame.isurecord;

final class ScoreEntry {
    static final int MAX_SCORE = 209_900;
    static final int[] STEPS = {100, 10, 1};
    int focused;
    boolean negative;
    private int units;

    ScoreEntry(int score) {
        setScore(score);
    }

    void setScore(int score) {
        int bounded = Math.max(-MAX_SCORE, Math.min(MAX_SCORE, score));
        negative = bounded < 0;
        units = Math.abs(bounded) / 100;
    }

    int score() { return units * (negative ? -100 : 100); }

    private int digitAt(int place, int value) {
        int digit = value / STEPS[place];
        return place == 0 ? digit : digit % 10;
    }

    int digit(int place) { return digitAt(place, units); }

    Integer neighbor(int place, int direction) {
        int next = units + direction * STEPS[place];
        return next < 0 || next > MAX_SCORE / 100 ? null : digitAt(place, next);
    }

    int minimumSteps(int place) {
        return -(units / STEPS[place]);
    }

    int maximumSteps(int place) {
        return (MAX_SCORE / 100 - units) / STEPS[place];
    }

    void rotate(int place, int steps) {
        focused = place;
        int bounded = Math.max(minimumSteps(place), Math.min(maximumSteps(place), steps));
        units += bounded * STEPS[place];
    }

    boolean enter(int digit) {
        units += (digit - digit(focused)) * STEPS[focused];
        if (focused == STEPS.length - 1) return true;
        focused++;
        return false;
    }

    static Integer parseSpoken(String transcript) {
        return parseSpoken(transcript, 1);
    }

    static Integer parsePartial(String transcript) {
        return parseSpoken(transcript, 3);
    }

    private static Integer parseSpoken(String transcript, int minimumLength) {
        boolean grouped = transcript.indexOf(',') >= 0;
        String text = transcript.replaceAll("[,\\s]", "");
        boolean points = text.endsWith("점");
        if (points) text = text.substring(0, text.length() - 1);
        boolean negative = text.startsWith("마이너스") || text.startsWith("-") || text.startsWith("−");
        if (text.startsWith("마이너스")) text = text.substring(4);
        else if (negative || text.startsWith("+")) text = text.substring(1);
        if (text.length() < minimumLength || text.length() > 20) return null;

        int score;
        if (hasOnlyDigits(text)) {
            Integer fullValue = decimal(text);
            if (points) {
                if (fullValue == null) return null;
                score = fullValue;
            } else if (grouped && fullValue != null && fullValue >= 1000 && fullValue % 100 == 0) {
                score = fullValue;
            } else {
                score = decimal(text.substring(Math.max(0, text.length() - 3))) * 100;
            }
        } else {
            String[] parts = text.split("만", -1);
            if (parts.length > 2) return null;
            Integer head = smallNumber(parts[0]);
            if (head == null) return null;
            int number = head;
            if (parts.length == 2) {
                Integer tail = smallNumber(parts[1]);
                if (head > 20 || tail == null) return null;
                number = (parts[0].isEmpty() ? 1 : head) * 10_000 + tail;
            }
            score = !points && number < 1000 ? number * 100 : number;
        }
        if (score > MAX_SCORE || score % 100 != 0) return null;
        return negative ? -score : score;
    }

    private static Integer decimal(String text) {
        int total = 0;
        for (int i = 0; i < text.length(); i++) {
            int digit = digitValue(text.charAt(i));
            if (digit < 0 || total > MAX_SCORE) return null;
            total = total * 10 + digit;
        }
        return total;
    }

    private static boolean hasOnlyDigits(String text) {
        for (int i = 0; i < text.length(); i++) {
            if (digitValue(text.charAt(i)) < 0) return false;
        }
        return true;
    }

    private static int digitValue(char letter) {
        if (letter == '공') return 0;
        int digit = "영일이삼사오육칠팔구".indexOf(letter);
        return digit >= 0 ? digit : Character.digit(letter, 10);
    }

    private static Integer smallNumber(String text) {
        Integer whole = decimal(text);
        if (whole != null) return whole < 10_000 ? whole : null;
        int sum = 0;
        int previousUnit = 10_000;
        int start = 0;
        for (int i = 0; i < text.length(); i++) {
            int unit = unitValue(text.charAt(i));
            if (unit == 0) continue;
            Integer digit = start == i ? 1 : decimal(text.substring(start, i));
            if (unit >= previousUnit || digit == null || digit < 1 || digit > 9) return null;
            sum += digit * unit;
            previousUnit = unit;
            start = i + 1;
        }
        Integer remainder = decimal(text.substring(start));
        return remainder != null && remainder < previousUnit ? sum + remainder : null;
    }

    private static int unitValue(char unit) {
        switch (unit) {
            case '십': return 10;
            case '백': return 100;
            case '천': return 1000;
            default: return 0;
        }
    }
}
