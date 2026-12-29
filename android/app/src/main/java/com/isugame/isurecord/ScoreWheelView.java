package com.isugame.isurecord;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Typeface;
import android.util.Log;
import android.view.MotionEvent;
import android.view.View;
import android.view.VelocityTracker;
import java.text.NumberFormat;
import java.util.function.IntConsumer;

final class ScoreWheelView extends View {
    static final int MAX_SCORE = 999_900;
    private static final double DECAY = 5.2;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path path = new Path();
    private final NumberFormat format = NumberFormat.getIntegerInstance();
    private final IntConsumer onScore;
    private double position;
    private double startPosition;
    private float startY;
    private int multiplier = 1;
    private int pointer = -1;
    private int rightInset;
    private double velocity;
    private long lastFrame;
    private VelocityTracker tracker;
    private final Runnable animation = this::animateWheel;

    ScoreWheelView(Context context, int score, IntConsumer onScore) {
        super(context);
        this.onScore = onScore;
        position = score / 100.0;
        setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_YES);
        updateDescription();
    }

    void setRightInset(int inset) {
        rightInset = inset;
        invalidate();
    }

    void setScore(int score) {
        stopMotion();
        update(score / 100.0);
    }

    private float centerX() { return getWidth() - rightInset; }
    private float radius() { return Math.max(1, centerX() - dp(16)); }
    private float spacing() { return dp(20); }

    @Override
    protected void onDraw(Canvas canvas) {
        float centerX = centerX();
        float centerY = getHeight() / 2f;
        float radius = radius();
        float labelRadius = Math.max(1, radius - dp(44));
        double angleStep = spacing() / radius;

        path.reset();
        path.moveTo(getWidth(), centerY + radius);
        path.arcTo(centerX - radius, centerY - radius, centerX + radius, centerY + radius, 90, 180, false);
        path.lineTo(getWidth(), centerY - radius);
        path.close();
        paint.setColor(0xCC172C29);
        canvas.drawPath(path, paint);

        int selected = (int) Math.round(position);
        int span = (int) Math.ceil(Math.asin(Math.min(1, (centerY + dp(48)) / radius)) / angleStep);
        for (int units = Math.max(-9999, selected - span); units <= Math.min(9999, selected + span); units++) {
            double angle = (units - position) * angleStep;
            if (Math.abs(angle) > Math.PI / 2) continue;
            float cosine = (float) Math.cos(angle);
            float sine = (float) Math.sin(angle);
            boolean current = units == selected;
            float inner = radius - dp(current || units % 5 == 0 ? 12 : 7);
            paint.setColor(current ? 0xFF49DFD3 : 0xFF96AAA6);
            paint.setStrokeWidth(dp(current ? 2 : 1));
            canvas.drawLine(centerX - cosine * inner, centerY + sine * inner,
                    centerX - cosine * radius, centerY + sine * radius, paint);

            canvas.save();
            canvas.translate(centerX - cosine * labelRadius, centerY + sine * labelRadius);
            canvas.rotate((float) -Math.toDegrees(angle));
            paint.setColor(current ? Color.WHITE : 0xFFD1DBD9);
            paint.setTypeface(Typeface.create("sans-serif", current ? Typeface.BOLD : Typeface.NORMAL));
            paint.setTextSize(dp(current ? 16 : 12));
            paint.setTextAlign(Paint.Align.CENTER);
            canvas.drawText(current ? format.format(units * 100) : Integer.toString(units),
                    0, -(paint.ascent() + paint.descent()) / 2, paint);
            canvas.restore();
        }

        paint.setColor(0xFF49DFD3);
        path.reset();
        path.moveTo(centerX - radius - dp(2), centerY);
        path.lineTo(0, centerY - dp(8));
        path.lineTo(0, centerY + dp(8));
        path.close();
        canvas.drawPath(path, paint);

        if (pointer != -1 || velocity != 0) {
            paint.setTextAlign(Paint.Align.RIGHT);
            paint.setTextSize(dp(12));
            canvas.drawText(multiplier + "x", centerX - dp(115), centerY, paint);
        }
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                float horizontal = centerX() - event.getX();
                if (horizontal < 0 || Math.hypot(horizontal, event.getY() - getHeight() / 2f) > radius() + dp(16)) {
                    return false;
                }
                stopMotion();
                pointer = event.getPointerId(0);
                tracker = VelocityTracker.obtain();
                tracker.addMovement(event);
                startY = event.getY();
                startPosition = position;
                multiplier = 1 + Math.round(19 * Math.max(0, 1 - horizontal / Math.max(1, radius() - dp(44))));
                invalidate();
                return true;
            case MotionEvent.ACTION_MOVE:
                int index = event.findPointerIndex(pointer);
                if (index < 0 || tracker == null) return false;
                tracker.addMovement(event);
                float distance = startY - event.getY(index);
                double previous = position;
                update(startPosition + distance * multiplier / spacing());
                if ((getContext().getApplicationInfo().flags & android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
                    Log.d("ScoreWheel", "드래그 " + multiplier + "x · " + distance + " px · "
                            + Math.round(previous) * 100 + " → " + Math.round(position) * 100 + "점");
                }
                return true;
            case MotionEvent.ACTION_POINTER_UP:
                if (event.getPointerId(event.getActionIndex()) == pointer) finishTouch(event);
                return true;
            case MotionEvent.ACTION_UP:
                finishTouch(event);
                return true;
            case MotionEvent.ACTION_CANCEL:
                stopMotion();
                update(Math.round(position));
                return true;
            default:
                return pointer != -1;
        }
    }

    private void finishTouch(MotionEvent event) {
        if (tracker == null) return;
        tracker.addMovement(event);
        tracker.computeCurrentVelocity(1000);
        velocity = Math.max(-350, Math.min(350, -tracker.getYVelocity(pointer) * multiplier / spacing()));
        tracker.recycle();
        tracker = null;
        pointer = -1;
        if (Math.abs(velocity) < 0.55 || !android.animation.ValueAnimator.areAnimatorsEnabled()) {
            stopMotion();
            update(Math.round(position));
        } else {
            lastFrame = System.nanoTime();
            postOnAnimation(animation);
        }
    }

    private void animateWheel() {
        long now = System.nanoTime();
        double seconds = (now - lastFrame) / 1e9;
        lastFrame = now;
        double decay = Math.exp(-DECAY * seconds);
        update(position + velocity * (1 - decay) / DECAY);
        velocity *= decay;
        if (Math.abs(velocity) < 0.55 || Math.abs(position) == 9999) {
            stopMotion();
            update(Math.round(position));
        } else {
            postOnAnimation(animation);
        }
    }

    private void stopMotion() {
        removeCallbacks(animation);
        velocity = 0;
        pointer = -1;
        if (tracker != null) tracker.recycle();
        tracker = null;
    }

    @Override
    protected void onDetachedFromWindow() {
        stopMotion();
        super.onDetachedFromWindow();
    }

    private void update(double proposed) {
        long previous = Math.round(position);
        position = Math.max(-9999, Math.min(9999, proposed));
        if (previous != Math.round(position)) {
            onScore.accept((int) Math.round(position) * 100);
            updateDescription();
        }
        invalidate();
    }

    private void updateDescription() {
        setContentDescription("점수 휠 " + format.format(Math.round(position) * 100) + "점");
    }

    private float dp(float value) { return value * getResources().getDisplayMetrics().density; }
}
