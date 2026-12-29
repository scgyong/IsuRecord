package com.isugame.isurecord;

import android.app.Dialog;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.view.Gravity;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.TextView;

final class SeatEditorWindow {
    private static Rect visibleFrame(View board) {
        Rect visible = new Rect();
        board.getWindowVisibleDisplayFrame(visible);
        WindowInsets insets = board.getRootWindowInsets();
        if (Build.VERSION.SDK_INT >= 30 && insets != null) {
            View root = board.getRootView();
            int[] origin = new int[2];
            root.getLocationOnScreen(origin);
            android.graphics.Insets safe = insets.getInsets(WindowInsets.Type.systemBars()
                    | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
            visible.intersect(origin[0] + safe.left, origin[1] + safe.top,
                    origin[0] + root.getWidth() - safe.right, origin[1] + root.getHeight() - safe.bottom);
        }
        return visible;
    }

    private static Rect bounds(View board, Rect visible) {
        Context context = board.getContext();
        int marginX = dp(context, 8);
        int marginY = dp(context, 4);
        int width = Math.max(1, Math.min(dp(context, 388), visible.width() - 2 * marginX));
        int height = Math.max(1, Math.min(dp(context, 478), visible.height() - 2 * marginY));
        int[] origin = new int[2];
        board.getLocationOnScreen(origin);
        int left = origin[0] + (board.getWidth() - width) / 2;
        int top = origin[1] + (board.getHeight() - height) / 2;
        left = Math.max(visible.left + marginX, Math.min(left, visible.right - marginX - width));
        top = Math.max(visible.top + marginY, Math.min(top, visible.bottom - marginY - height));
        return new Rect(left, top, left + width, top + height);
    }

    static Rect popupBounds(View board) {
        Rect bounds = bounds(board, visibleFrame(board));
        int[] origin = new int[2];
        board.getRootView().getLocationOnScreen(origin);
        bounds.offset(-origin[0], -origin[1]);
        return bounds;
    }

    private static void position(Window window, View board) {
        if (!board.isAttachedToWindow()) return;
        Rect visible = visibleFrame(board);
        Rect bounds = bounds(board, visible);
        // Dialog offsets are relative to the center of the available window.
        int x = bounds.centerX() - visible.centerX();
        int y = bounds.centerY() - visible.centerY();
        WindowManager.LayoutParams params = window.getAttributes();
        if (params.x == x && params.y == y && params.width == bounds.width()
                && params.height == bounds.height()) return;
        params.x = x;
        params.y = y;
        params.width = bounds.width();
        params.height = bounds.height();
        window.setAttributes(params);
    }

    static void configure(Dialog dialog, View anchor, View content, int seat) {
        dialog.setContentView(wrap(content, seat));
        Window window = dialog.getWindow();
        window.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        window.setGravity(Gravity.CENTER);
        position(window, anchor);
        content.getViewTreeObserver().addOnGlobalLayoutListener(() -> position(window, anchor));
        window.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        window.setDimAmount(0.22f);
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE
                | WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN);
        dialog.setCanceledOnTouchOutside(true);
    }

    static View wrap(View content, int seat) {
        FrameLayout bubble = new FrameLayout(content.getContext()) {
            private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
            private final Path path = new Path();
            private final Path tail = new Path();

            @Override protected void onDraw(Canvas canvas) {
                super.onDraw(canvas);
                int inset = getPaddingLeft();
                RectF body = new RectF(inset, inset, getWidth() - inset, getHeight() - inset);
                float tip = dp(getContext(), 12);
                path.reset();
                tail.reset();
                path.addRoundRect(body, tip, tip, Path.Direction.CW);
                switch (seat) {
                    case 0:
                        triangle(body.centerX() - tip, body.bottom, body.centerX() + tip,
                                body.bottom, body.centerX(), getHeight());
                        break;
                    case 1:
                        triangle(body.right, body.centerY() - tip, getWidth(), body.centerY(),
                                body.right, body.centerY() + tip);
                        break;
                    case 2:
                        triangle(body.centerX() - tip, body.top, body.centerX(), 0,
                                body.centerX() + tip, body.top);
                        break;
                    case 3:
                        triangle(body.left, body.centerY() - tip, body.left, body.centerY() + tip,
                                0, body.centerY());
                        break;
                    default:
                        break;
                }
                path.op(tail, Path.Op.UNION);
                paint.setStyle(Paint.Style.FILL);
                paint.setColor(0xE6FFFFFF);
                canvas.drawPath(path, paint);
                paint.setStyle(Paint.Style.STROKE);
                paint.setStrokeWidth(dp(getContext(), 1));
                paint.setColor(Color.BLACK);
                canvas.drawPath(path, paint);
            }

            private void triangle(float x1, float y1, float x2, float y2, float x3, float y3) {
                tail.moveTo(x1, y1);
                tail.lineTo(x2, y2);
                tail.lineTo(x3, y3);
                tail.close();
            }
        };
        bubble.setWillNotDraw(false);
        int inset = dp(content.getContext(), 14);
        bubble.setPadding(inset, inset, inset, inset);
        bubble.addView(content, new FrameLayout.LayoutParams(-1, -1));
        return bubble;
    }

    static TextView windBadge(Context context, String wind) {
        int ink = 0xFF0A5245;
        TextView badge = new TextView(context);
        badge.setText(wind);
        badge.setTextColor(ink);
        badge.setTextSize(14);
        badge.setTypeface(null, Typeface.BOLD);
        badge.setGravity(Gravity.CENTER);
        badge.setWidth(dp(context, 25));
        badge.setHeight(dp(context, 25));
        GradientDrawable stroke = new GradientDrawable();
        stroke.setColor(Color.TRANSPARENT);
        stroke.setCornerRadius(dp(context, 5));
        stroke.setStroke(dp(context, 1), ink);
        badge.setBackground(stroke);
        return badge;
    }

    private static int dp(Context context, int value) {
        return Math.round(value * context.getResources().getDisplayMetrics().density);
    }
}
