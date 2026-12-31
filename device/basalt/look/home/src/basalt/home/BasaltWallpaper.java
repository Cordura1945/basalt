package basalt.home;

import android.app.WallpaperColors;
import android.content.Context;
import android.content.res.Configuration;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.RectF;
import android.service.wallpaper.WallpaperService;
import android.view.SurfaceHolder;

import java.util.ArrayList;
import java.util.List;

/** Still picture of the logo that follows the light and the dark theme. */
public final class BasaltWallpaper extends WallpaperService {
    /** Centre of the logo in the picture. Stays visible when the sides are cut off. */
    static final float FOCUS_X = 0.74f;

    private final List<StillEngine> mEngines = new ArrayList<>();
    private boolean mNight;

    @Override
    public void onCreate() {
        super.onCreate();
        mNight = isNight(getResources().getConfiguration());
    }

    @Override
    public void onConfigurationChanged(Configuration config) {
        super.onConfigurationChanged(config);
        if (mNight == isNight(config)) {
            return;
        }
        mNight = isNight(config);
        for (StillEngine engine : mEngines) {
            engine.draw();
            engine.notifyColorsChanged();
        }
    }

    @Override
    public Engine onCreateEngine() {
        return new StillEngine();
    }

    static boolean isNight(Configuration config) {
        return (config.uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES;
    }

    /** Dark text on the light picture, light text on the dark one. */
    static WallpaperColors colors(boolean night) {
        return new WallpaperColors(Color.valueOf(0xff16d3e6),
                Color.valueOf(night ? 0xff0a5c6d : 0xff35697a),
                Color.valueOf(night ? 0xff0b151b : 0xffe6ebee),
                night ? WallpaperColors.HINT_SUPPORTS_DARK_THEME
                        : WallpaperColors.HINT_SUPPORTS_DARK_TEXT);
    }

    /** Fills the canvas with the picture and keeps its proportions. */
    static void draw(Context context, Canvas canvas, int width, int height) {
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inScaled = false;
        Bitmap picture = BitmapFactory.decodeResource(
                context.getResources(), R.drawable.wallpaper, options);
        canvas.drawBitmap(picture, null,
                target(picture.getWidth(), picture.getHeight(), width, height),
                new Paint(Paint.FILTER_BITMAP_FLAG | Paint.DITHER_FLAG));
    }

    static RectF target(int pictureWidth, int pictureHeight, int width, int height) {
        float scale = Math.max((float) width / pictureWidth, (float) height / pictureHeight);
        float w = pictureWidth * scale;
        float h = pictureHeight * scale;
        float left = Math.clamp(width / 2f - w * FOCUS_X, width - w, 0f);
        float top = (height - h) / 2f;
        return new RectF(left, top, left + w, top + h);
    }

    private final class StillEngine extends Engine {
        @Override
        public void onCreate(SurfaceHolder holder) {
            super.onCreate(holder);
            setOffsetNotificationsEnabled(false);
            mEngines.add(this);
        }

        @Override
        public void onDestroy() {
            mEngines.remove(this);
            super.onDestroy();
        }

        @Override
        public void onSurfaceRedrawNeeded(SurfaceHolder holder) {
            super.onSurfaceRedrawNeeded(holder);
            draw();
        }

        @Override
        public WallpaperColors onComputeColors() {
            return colors(mNight);
        }

        void draw() {
            SurfaceHolder holder = getSurfaceHolder();
            if (!holder.getSurface().isValid()) {
                return;
            }
            Canvas canvas = holder.lockHardwareCanvas();
            if (canvas == null) {
                return;
            }
            try {
                // The configuration of the service, not of the display: it has the theme.
                BasaltWallpaper.draw(BasaltWallpaper.this, canvas,
                        canvas.getWidth(), canvas.getHeight());
            } finally {
                holder.unlockCanvasAndPost(canvas);
            }
        }
    }
}
