package basalt.weather;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.icu.util.LocaleData;
import android.icu.util.ULocale;
import android.util.SizeF;
import android.util.TypedValue;
import android.view.View;
import android.widget.RemoteViews;

import java.util.Map;

/** Temperature and sky at the chosen place, or a request to choose one. */
public final class WeatherWidget extends AppWidgetProvider {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (Intent.ACTION_LOCALE_CHANGED.equals(intent.getAction())) {
            update(context);
        } else {
            super.onReceive(context, intent);
        }
    }

    /** Also called after the start of the system, which doesn't keep the job. */
    @Override
    public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        update(context);
        UpdateJob.schedule(context, Store.weather(context) == null);
    }

    @Override
    public void onDisabled(Context context) {
        UpdateJob.schedule(context, false);
    }

    static int[] ids(Context context) {
        return AppWidgetManager.getInstance(context)
                .getAppWidgetIds(new ComponentName(context, WeatherWidget.class));
    }

    static void update(Context context) {
        int[] ids = ids(context);
        if (ids.length > 0) {
            AppWidgetManager.getInstance(context).updateAppWidget(ids, build(context,
                    Store.place(context), Store.weather(context), Store.hadWeather(context)));
        }
    }

    static RemoteViews build(Context context, OpenMeteo.Place place, OpenMeteo.Weather weather,
            boolean hadWeather) {
        // Two columns of the home screen are narrow in portrait
        RemoteViews narrow = build(context, place, weather, hadWeather, 48, 10, 14);
        RemoteViews wide = build(context, place, weather, hadWeather, 76, 18, 16);
        return new RemoteViews(Map.of(new SizeF(100, 80), narrow, new SizeF(230, 100), wide));
    }

    /** All sizes in dp. */
    private static RemoteViews build(Context context, OpenMeteo.Place place,
            OpenMeteo.Weather weather, boolean hadWeather, float icon, float gap, float text) {
        RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.weather_widget);
        views.setViewLayoutWidth(R.id.icon, icon, TypedValue.COMPLEX_UNIT_DIP);
        views.setViewLayoutHeight(R.id.icon, icon, TypedValue.COMPLEX_UNIT_DIP);
        views.setViewLayoutMargin(R.id.texts, RemoteViews.MARGIN_START, gap,
                TypedValue.COMPLEX_UNIT_DIP);
        views.setTextViewTextSize(R.id.line, TypedValue.COMPLEX_UNIT_DIP, text);
        views.setTextViewTextSize(R.id.place, TypedValue.COMPLEX_UNIT_DIP, text);
        views.setViewVisibility(R.id.temperature, weather == null ? View.GONE : View.VISIBLE);
        if (place == null) {
            views.setImageViewResource(R.id.icon, R.drawable.place);
            views.setTextViewText(R.id.line, context.getString(R.string.app_name));
            views.setTextViewText(R.id.place, context.getString(R.string.enter_place));
        } else {
            views.setTextViewText(R.id.place, place.name());
            if (weather == null) {
                views.setImageViewResource(R.id.icon, R.drawable.cloud);
                views.setTextViewText(R.id.line,
                        context.getString(hadWeather ? R.string.old : R.string.waiting));
            } else {
                views.setImageViewResource(R.id.icon, icon(weather.code(), weather.day()));
                views.setTextViewText(R.id.temperature, temperature(context, weather.celsius()));
                views.setTextViewText(R.id.line,
                        context.getString(text(weather.code(), weather.day())));
            }
        }
        views.setOnClickPendingIntent(android.R.id.background, PendingIntent.getActivity(context,
                0, new Intent(context, PlaceActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
        return views;
    }

    static String temperature(Context context, double celsius) {
        ULocale locale =
                ULocale.forLocale(context.getResources().getConfiguration().getLocales().get(0));
        boolean us = LocaleData.getMeasurementSystem(locale) == LocaleData.MeasurementSystem.US;
        return Math.round(us ? celsius * 9 / 5 + 32 : celsius) + "\u00a0" + (us ? "°F" : "°C");
    }

    static int icon(int code, boolean day) {
        return switch (code) {
            case 0, 1 -> day ? R.drawable.sun : R.drawable.moon;
            case 2 -> day ? R.drawable.part_sun : R.drawable.part_moon;
            case 45, 48 -> R.drawable.fog;
            case 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82 -> R.drawable.rain;
            case 71, 73, 75, 77, 85, 86 -> R.drawable.snow;
            case 95, 96, 97, 99 -> R.drawable.storm;
            default -> R.drawable.cloud;
        };
    }

    static int text(int code, boolean day) {
        return switch (code) {
            case 0, 1 -> day ? R.string.clear_day : R.string.clear_night;
            case 2 -> R.string.part;
            case 45, 48 -> R.string.fog;
            case 51, 53, 55 -> R.string.drizzle;
            case 61, 63, 65 -> R.string.rain;
            case 56, 57, 66, 67 -> R.string.freezing;
            case 71, 73, 75, 77, 85, 86 -> R.string.snow;
            case 80, 81, 82 -> R.string.showers;
            case 95, 96, 97, 99 -> R.string.storm;
            default -> R.string.cloudy;
        };
    }
}
