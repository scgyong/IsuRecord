package com.isugame.isurecord;

import android.app.Dialog;
import android.content.Context;
import android.content.res.Configuration;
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

    private static Rect bounds(View board, Rect visible, boolean wideScore) {
        Context context = board.getContext();
        int marginX = dp(context, 8);
        int marginY = dp(context, 4);
        boolean portrait = context.getResources().getConfiguration().orientation != Configuration.ORIENTATION_LANDSCAPE;
        boolean wide = wideScore && !portrait;
        int width = Math.max(1, Math.min(dp(context, wide ? 660 : 388), visible.width() - 2 * marginX));
        int height = Math.max(1, Math.min(dp(context, portrait ? 536 : wide ? 310 : 500), visible.height() - 2 * marginY));
        int[] origin = new int[2];
        board.getLocationOnScreen(origin);
        int left = origin[0] + (board.getWidth() - width) / 2;
        int top = origin[1] + (board.getHeight() - height) / 2;
        left = Math.max(visible.left + marginX, Math.min(left, visible.right - marginX - width));
        top = Math.max(visible.top + marginY, Math.min(top, visible.bottom - marginY - height));
        return new Rect(left, top, left + width, top + height);
    }

    static Rect popupBounds(View board) {
        Rect bounds = bounds(board, visibleFrame(board), false);
        int[] origin = new int[2];
        board.getRootView().getLocationOnScreen(origin);
        bounds.offset(-origin[0], -origin[1]);
        return bounds;
    }

    private static void position(Window window, View board, boolean wideScore) {
        if (!board.isAttachedToWindow()) return;
        Rect visible = visibleFrame(board);
        Rect bounds = bounds(board, visible, wideScore);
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

    static void configure(EditorDialog dialog, View anchor, View content, int seat) {
        configure(dialog, anchor, content, seat, false);
    }

    static void configure(EditorDialog dialog, View anchor, View content, int seat, boolean wideScore) {
        View bubble = wrap(content, seat);
        dialog.setContentView(bubble);
        dialog.setAnimationViews(anchor, bubble, seat);
        Window window = dialog.getWindow();
        window.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        window.setGravity(Gravity.CENTER);
        window.setWindowAnimations(0);
        position(window, anchor, wideScore);
        content.getViewTreeObserver().addOnGlobalLayoutListener(() -> position(window, anchor, wideScore));
        window.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);
        window.setDimAmount(0.22f);
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE
                | WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN);
        dialog.setCanceledOnTouchOutside(true);
    }

    static String cardTag(int seat) { return "seat-editor-origin-" + seat; }

    static void animateFromCard(View board, View bubble, int seat) {
        if (!android.animation.ValueAnimator.areAnimatorsEnabled()) return;
        bubble.setAlpha(0f);
        bubble.getViewTreeObserver().addOnPreDrawListener(new android.view.ViewTreeObserver.OnPreDrawListener() {
            @Override public boolean onPreDraw() {
                bubble.getViewTreeObserver().removeOnPreDrawListener(this);
                if (!animateBubble(board, bubble, seat, true, () -> bubble.setAlpha(1f))) {
                    bubble.setAlpha(1f);
                }
                return true;
            }
        });
    }

    static boolean animateBubble(View board, View bubble, int seat, boolean opening, Runnable completion) {
        if (!android.animation.ValueAnimator.areAnimatorsEnabled() || !bubble.isAttachedToWindow()
                || bubble.getWidth() <= 0 || bubble.getHeight() <= 0) return false;
        View root = board.getRootView();
        Rect cardBounds;
        if (!opening && bubble.getTag() instanceof Rect) {
            cardBounds = (Rect) bubble.getTag();
        } else {
            View card = board.findViewWithTag(cardTag(seat));
            if (card == null || !card.isAttachedToWindow()
                    || card.getWidth() <= 0 || card.getHeight() <= 0) return false;
            cardBounds = animationBounds(card, root);
            if (opening) bubble.setTag(cardBounds);
        }
        Rect bubbleBounds = animationBounds(bubble, root);
        android.graphics.Bitmap bitmap = android.graphics.Bitmap.createBitmap(
                bubble.getWidth(), bubble.getHeight(), android.graphics.Bitmap.Config.ARGB_8888);
        bubble.draw(new Canvas(bitmap));
        android.graphics.drawable.BitmapDrawable image =
                new android.graphics.drawable.BitmapDrawable(root.getResources(), bitmap);
        image.setFilterBitmap(true);
        Rect from = opening ? cardBounds : bubbleBounds;
        Rect to = opening ? bubbleBounds : cardBounds;
        image.setBounds(from);
        image.setAlpha(255);
        root.getOverlay().add(image);
        android.animation.ValueAnimator animation = android.animation.ValueAnimator.ofFloat(0f, 1f);
        animation.setDuration(opening ? 240 : 220);
        animation.setInterpolator(new android.view.animation.AccelerateDecelerateInterpolator());
        animation.addUpdateListener(value -> {
            float fraction = (float) value.getAnimatedValue();
            image.setBounds(interpolate(from.left, to.left, fraction), interpolate(from.top, to.top, fraction),
                    interpolate(from.right, to.right, fraction), interpolate(from.bottom, to.bottom, fraction));
        });
        animation.addListener(new android.animation.AnimatorListenerAdapter() {
            @Override public void onAnimationEnd(android.animation.Animator animator) {
                root.getOverlay().remove(image);
                completion.run();
            }
        });
        animation.start();
        return true;
    }

    private static Rect animationBounds(View view, View root) {
        int[] location = new int[2];
        int[] origin = new int[2];
        view.getLocationOnScreen(location);
        root.getLocationOnScreen(origin);
        int left = location[0] - origin[0];
        int top = location[1] - origin[1];
        return new Rect(left, top, left + view.getWidth(), top + view.getHeight());
    }

    private static int interpolate(int from, int to, float fraction) {
        return Math.round(from + (to - from) * fraction);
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

    static final class CancelButton extends android.widget.ImageButton {
        private final GradientDrawable outline = new GradientDrawable();
        private android.animation.ValueAnimator flash;

        CancelButton(Context context, Runnable cancel) {
            super(context);
            setImageResource(android.R.drawable.ic_menu_close_clear_cancel);
            setColorFilter(Color.BLACK);
            GradientDrawable border = new GradientDrawable();
            border.setColor(Color.TRANSPARENT);
            border.setCornerRadius(dp(context, 8));
            border.setStroke(Math.round(1.5f * context.getResources().getDisplayMetrics().density), 0xA6000000);
            setBackground(border);
            setContentDescription("취소");
            setOnClickListener(view -> cancel.run());
            outline.setColor(Color.TRANSPARENT);
            outline.setCornerRadius(dp(context, 8));
            outline.setStroke(dp(context, 3), 0xFFE22D2D);
            outline.setAlpha(0);
            setForeground(outline);
        }

        void flashOutline() {
            if (flash != null) flash.cancel();
            flash = android.animation.ValueAnimator.ofInt(255, 255, 0);
            flash.setDuration(500);
            flash.addUpdateListener(animation -> outline.setAlpha((int) animation.getAnimatedValue()));
            flash.start();
        }
    }

    static class EditorDialog extends Dialog {
        private boolean edited;
        private CancelButton cancelButton;
        private View board;
        private View bubble;
        private int seat;

        void setAnimationViews(View board, View bubble, int seat) {
            this.board = board;
            this.bubble = bubble;
            this.seat = seat;
            animateFromCard(board, bubble, seat);
        }

        @Override public void dismiss() {
            dismissAfterAnimation(null);
        }

        void dismissAfterAnimation(Runnable completion) {
            Runnable finished = completion == null ? () -> {} : completion;
            boolean animated = isShowing() && bubble != null
                    && animateBubble(board, bubble, seat, false, finished);
            super.dismiss();
            if (!animated && completion != null && board != null) board.post(completion);
        }

        EditorDialog(Context context) { super(context); }

        CancelButton createCancelButton() {
            cancelButton = new CancelButton(getContext(), this::dismiss);
            return cancelButton;
        }

        void setEdited(boolean edited) {
            this.edited = edited;
            setCanceledOnTouchOutside(!edited);
            Window window = getWindow();
            if (window != null) window.setDimAmount(edited ? 0.60f : 0.22f);
        }

        @Override public boolean dispatchTouchEvent(android.view.MotionEvent event) {
            if (edited && getWindow() != null && cancelButton != null) {
                View decor = getWindow().getDecorView();
                int action = event.getActionMasked();
                if (action == android.view.MotionEvent.ACTION_OUTSIDE
                        || (action == android.view.MotionEvent.ACTION_DOWN
                        && (event.getX() < 0 || event.getY() < 0
                        || event.getX() >= decor.getWidth() || event.getY() >= decor.getHeight()))) {
                    cancelButton.flashOutline();
                    return true;
                }
            }
            return super.dispatchTouchEvent(event);
        }
    }

    static android.widget.ImageButton microphoneButton(Context context) {
        android.widget.ImageButton button = new android.widget.ImageButton(context);
        button.setColorFilter(Color.WHITE);
        GradientDrawable background = new GradientDrawable();
        background.setColor(0xFF0A6E3B);
        background.setCornerRadius(dp(context, 8));
        button.setBackground(new android.graphics.drawable.RippleDrawable(
                android.content.res.ColorStateList.valueOf(0x33FFFFFF), background, null));
        return button;
    }

    static TextView windBadge(Context context, String wind) {
        int ink = 0xFF0A5245;
        TextView badge = new TextView(context);
        badge.setText(wind);
        badge.setTextColor(ink);
        badge.setTextSize(16);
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
