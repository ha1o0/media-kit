package com.alexmercerind.media_kit_video;

import android.content.Context;
import android.view.SurfaceHolder;
import android.hardware.display.DisplayManager;
import android.os.Handler;
import android.os.Looper;
import android.view.SurfaceView;
import android.view.View;
import android.graphics.Color;
import android.graphics.PixelFormat;
import android.widget.FrameLayout;
import java.util.Map;
import androidx.annotation.NonNull;
import io.flutter.plugin.platform.PlatformView;

/** Direct compositor surface. mpv still renders video, ASS and bitmap subtitles. */
final class HdrVideoPlatformView implements PlatformView, SurfaceHolder.Callback, DisplayManager.DisplayListener {
    final SurfaceView view;
    private final SurfaceView subtitles;
    private final View cover;
    private final FrameLayout container;
    private double x, y, width = 1, height = 1;
    private int rotation;
    private boolean mirror;
    private final Runnable onDispose;
    final boolean fullscreen;
    final boolean pictureInPicture;
    private final VideoOutput output;
    private final DisplayManager displays;
    private boolean available;
    private int bufferFormat, bufferWidth, bufferHeight;
    private boolean subtitleAvailable;
    private int subtitleBufferFormat, subtitleBufferWidth, subtitleBufferHeight;
    private boolean disposed;
    private boolean frameReady;
    private int coverRevealGeneration;
    // SurfaceView retains a Java Surface wrapper while its native buffers can
    // be replaced by visibility/size changes during PiP transitions.
    long surfaceGeneration;
    long subtitleGeneration;

    HdrVideoPlatformView(Context context, VideoOutput output, boolean fullscreen, Map<?, ?> layout, Runnable onDispose) {
        this(context, output, fullscreen, false, layout, onDispose);
    }

    HdrVideoPlatformView(Context context, VideoOutput output, boolean fullscreen,
                         boolean pictureInPicture, Map<?, ?> layout, Runnable onDispose) {
        this.output = output;
        this.onDispose = onDispose;
        this.fullscreen = fullscreen;
        this.pictureInPicture = pictureInPicture;
        displays = (DisplayManager) context.getSystemService(Context.DISPLAY_SERVICE);
        view = new SurfaceView(context) {
            @Override protected void onWindowVisibilityChanged(int visibility) {
                super.onWindowVisibilityChanged(visibility);
                changed();
            }
        };
        container = new FrameLayout(context);
        container.setBackgroundColor(Color.BLACK);
        container.setClipChildren(true);
        container.setClipToPadding(true);
        container.setFocusable(false);
        container.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        container.addView(view, new FrameLayout.LayoutParams(1, 1));
        subtitles = new SurfaceView(context);
        subtitles.setZOrderMediaOverlay(true);
        subtitles.getHolder().setFormat(PixelFormat.TRANSLUCENT);
        subtitles.setFocusable(false);
        subtitles.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        // Keep the subtitle overlay aligned with the full player viewport so
        // aspect-ratio/fit changes never resize or recreate its SurfaceView,
        // nor crop/stretch rendered subtitles.
        container.addView(subtitles, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT));
        // Cover the SurfaceView punch-hole with opaque black until mpv renders
        // a frame, so a paused FlutterSurfaceView behind the window cannot show
        // through the video rect before playback begins.
        cover = new View(context);
        cover.setBackgroundColor(Color.BLACK);
        cover.setFocusable(false);
        cover.setClickable(false);
        cover.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        frameReady = pictureInPicture;
        cover.setVisibility(frameReady ? View.GONE : View.VISIBLE);
        container.addView(cover, new FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT));
        subtitles.getHolder().addCallback(new SurfaceHolder.Callback() {
            @Override public void surfaceCreated(@NonNull SurfaceHolder holder) {
                // GPU-rendered playback also owns this view. Publish a clear
                // first buffer so an unused subtitle plane cannot cover it.
                // Android always follows creation with surfaceChanged; wait for
                // the sized callback before publishing a subtitle generation.
                android.graphics.Canvas canvas = null;
                try {
                    canvas = holder.lockCanvas();
                    if (canvas != null) canvas.drawColor(Color.TRANSPARENT,
                            android.graphics.PorterDuff.Mode.CLEAR);
                } catch (IllegalArgumentException | IllegalStateException unavailable) {
                    // A view may already be detaching during the callback.
                } finally {
                    if (canvas != null) holder.unlockCanvasAndPost(canvas);
                }
            }
            @Override public void surfaceChanged(@NonNull SurfaceHolder holder, int format, int w, int h) {
                if (!subtitleAvailable || pictureInPicture
                        || subtitleBufferFormat != format
                        || subtitleBufferWidth != w
                        || subtitleBufferHeight != h) {
                    subtitleGeneration++;
                }
                subtitleBufferFormat = format;
                subtitleBufferWidth = w;
                subtitleBufferHeight = h;
                subtitleAvailable = true;
                changed();
            }
            @Override public void surfaceDestroyed(@NonNull SurfaceHolder holder) {
                subtitleAvailable = false;
                changed();
            }
        });
        container.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> layoutVideo());
        updateLayout(layout);
        view.setFocusable(false);
        view.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        view.getHolder().addCallback(this);
        view.addOnAttachStateChangeListener(new View.OnAttachStateChangeListener() {
            @Override public void onViewAttachedToWindow(View v) { changed(); }
            @Override public void onViewDetachedFromWindow(View v) { changed(); }
        });
        view.addOnLayoutChangeListener((v, l, t, r, b, ol, ot, or, ob) -> changed());
        output.attach(this);
        if (displays != null) displays.registerDisplayListener(this, new Handler(Looper.getMainLooper()));
    }

    boolean eligible() {
        // Flutter temporarily hides the mutator parent while synchronizing
        // overlay frames. That is not a decoder/surface handoff: switching VO
        // there would invalidate the very frame Flutter is waiting to display.
        return !disposed && available && view.isAttachedToWindow()
                && view.getWindowVisibility() == View.VISIBLE
                && view.getWidth() > 0 && view.getHeight() > 0
                && view.getHolder().getSurface().isValid();
    }

    android.view.Surface subtitleSurface() {
        final android.view.Surface surface = subtitles.getHolder().getSurface();
        return surface != null && surface.isValid() ? surface : null;
    }

    void setFrameReady(boolean ready) {
        if (disposed || pictureInPicture) return;
        if (frameReady == ready) return;
        frameReady = ready;
        final int generation = ++coverRevealGeneration;
        if (!ready) {
            cover.setVisibility(View.VISIBLE);
            return;
        }
        if (!cover.isAttachedToWindow()) {
            cover.setVisibility(View.GONE);
            return;
        }
        // Wait one vsync so the first video buffer is latched on the Surface
        // before opening the SurfaceView punch-hole.
        cover.postOnAnimation(() -> {
            if (!disposed && frameReady && generation == coverRevealGeneration) {
                cover.setVisibility(View.GONE);
            }
        });
    }

    private void changed() { if (!disposed) output.selectNativeSurface(); }
    @Override public View getView() { return container; }

    void updateLayout(Map<?, ?> layout) {
        x = number(layout, "x", 0);
        y = number(layout, "y", 0);
        width = number(layout, "width", 1);
        height = number(layout, "height", 1);
        rotation = (int) number(layout, "rotation", 0);
        mirror = Boolean.TRUE.equals(layout.get("mirror"));
        layoutVideo();
    }

    private static double number(Map<?, ?> map, String key, double fallback) {
        Object value = map.get(key);
        double number = value instanceof Number ? ((Number) value).doubleValue() : fallback;
        return Double.isFinite(number) ? number : fallback;
    }

    void layoutVideo() {
        int cw = container.getWidth(), ch = container.getHeight();
        if (cw <= 0 || ch <= 0) return;
        if (pictureInPicture) {
            // PiP's permitted aspect ratios are narrower than some videos.
            // Fit the original frame rather than stretching its SurfaceView.
            double aspect = output.aspectRatio();
            width = Math.min(1, ch * aspect / cw);
            height = Math.min(1, cw / aspect / ch);
            x = (1 - width) / 2;
            y = (1 - height) / 2;
        }
        int w = Math.max(1, (int) Math.round(width * cw));
        int h = Math.max(1, (int) Math.round(height * ch));
        boolean quarterTurn = rotation == 90 || rotation == 270;
        int vw = quarterTurn ? h : w, vh = quarterTurn ? w : h;
        int left = (int) Math.round(x * cw + (w - vw) * .5);
        int top = (int) Math.round(y * ch + (h - vh) * .5);
        FrameLayout.LayoutParams params = (FrameLayout.LayoutParams) view.getLayoutParams();
        if (params.width != vw || params.height != vh || params.leftMargin != left || params.topMargin != top) {
            params.width = vw; params.height = vh;
            params.leftMargin = left; params.topMargin = top;
            view.setLayoutParams(params);
        }
        view.setRotation(rotation);
        view.setScaleX(mirror ? -1 : 1);
    }
    @Override public void surfaceCreated(@NonNull SurfaceHolder holder) {
        // Android always follows creation with surfaceChanged. Publish the
        // sized buffer once so the same Surface doesn't restart mpv twice.
    }
    @Override public void surfaceChanged(@NonNull SurfaceHolder holder, int format, int w, int h) {
        // Main-activity PiP changes the layout of a fixed-size video buffer.
        // Rebinding the same live buffer would restart the VO and seek.
        if (!available || pictureInPicture || bufferFormat != format
                || bufferWidth != w || bufferHeight != h) {
            surfaceGeneration++;
        }
        bufferFormat = format;
        bufferWidth = w;
        bufferHeight = h;
        available = true;
        changed();
    }
    @Override public void surfaceDestroyed(@NonNull SurfaceHolder holder) {
        available = false;
        setFrameReady(false);
        changed();
    }
    @Override public void onDisplayAdded(int id) { changed(); }
    @Override public void onDisplayRemoved(int id) { changed(); }
    @Override public void onDisplayChanged(int id) { changed(); }

    @Override public void dispose() {
        if (disposed) return;
        disposed = true;
        if (displays != null) displays.unregisterDisplayListener(this);
        available = false;
        view.getHolder().removeCallback(this);
        output.detach(this);
        onDispose.run();
    }
}
