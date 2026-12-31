package basalt.home;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.provider.AlarmClock;
import android.text.format.DateFormat;
import android.util.SizeF;
import android.util.TypedValue;
import android.view.View;
import android.widget.RemoteViews;

import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/**
 * Time, date and the next alarm in the style that the user has chosen. The time itself is kept by
 * the TextClock in the launcher.
 */
public final class ClockWidget extends AppWidgetProvider {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (AppWidgetManager.ACTION_APPWIDGET_UPDATE.equals(intent.getAction())) {
            super.onReceive(context, intent);
            return;
        }
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        onUpdate(context, manager,
                manager.getAppWidgetIds(new ComponentName(context, ClockWidget.class)));
    }

    @Override
    public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        long alarm = nextAlarm(context);
        for (int id : ids) {
            manager.updateAppWidget(id, build(context, ClockStyle.load(context, id), alarm));
        }
    }

    @Override
    public void onDeleted(Context context, int[] ids) {
        ClockStyle.delete(context, ids);
    }

    /** -1 without an alarm. */
    static long nextAlarm(Context context) {
        AlarmManager.AlarmClockInfo alarm =
                context.getSystemService(AlarmManager.class).getNextAlarmClock();
        return alarm == null ? -1 : alarm.getTriggerTime();
    }

    /** Text size of the digits in dp, with the smallest widget that has room for it. */
    private record Room(float width, float height, float digits) {}

    private static final List<Room> TWO_LINES = List.of(new Room(150, 100, 48),
            new Room(180, 230, 96), new Room(240, 300, 130), new Room(300, 384, 184));
    private static final List<Room> ONE_LINE = List.of(new Room(150, 100, 48),
            new Room(240, 140, 78), new Room(330, 180, 110), new Room(480, 220, 160));

    static RemoteViews build(Context context, ClockStyle style, long alarm) {
        Map<SizeF, RemoteViews> sizes = new HashMap<>();
        for (Room room : style.oneLine() ? ONE_LINE : TWO_LINES) {
            sizes.put(new SizeF(room.width, room.height),
                    build(context, style, alarm, room.digits));
        }
        return new RemoteViews(sizes);
    }

    /** The one of the sizes above that a widget with this width and height in dp shows. */
    static RemoteViews build(Context context, ClockStyle style, long alarm, float width,
            float height) {
        List<Room> rooms = style.oneLine() ? ONE_LINE : TWO_LINES;
        Room best = rooms.get(0);
        for (Room room : rooms) {
            if (room.width <= width && room.height <= height) {
                best = room;
            }
        }
        return build(context, style, alarm, best.digits);
    }

    private static RemoteViews build(Context context, ClockStyle style, long alarm, float room) {
        Locale locale = context.getResources().getConfiguration().getLocales().get(0);
        RemoteViews views = new RemoteViews(context.getPackageName(),
                style.oneLine() ? R.layout.clock_widget_line : R.layout.clock_widget);

        float size = room * style.digits().scale * style.size().scale;
        float slant = style.slanted() ? size * 0.2f : 0;
        digits(context, views, R.id.hours, style, style.hours(), size, slant, "hh", "HH");
        if (style.oneLine()) {
            digits(context, views, R.id.minutes, style, style.minutes(), size, slant, ":mm", ":mm");
            // The room for the slant of the hours is not a gap.
            margin(views, R.id.minutes, RemoteViews.MARGIN_START, -slant);
            margin(views, R.id.hours, RemoteViews.MARGIN_START, 8);
            margin(views, R.id.below, RemoteViews.MARGIN_START, 12);
            margin(views, R.id.below, RemoteViews.MARGIN_TOP, 14 - size * 0.2f);
        } else {
            digits(context, views, R.id.minutes, style, style.minutes(), size, slant, "mm", "mm");
            margin(views, R.id.hours, RemoteViews.MARGIN_START, size * 0.17f);
            // Slanted minutes are further to the right than the hours.
            margin(views, R.id.minutes, RemoteViews.MARGIN_START, size * 0.17f + slant);
            margin(views, R.id.minutes, RemoteViews.MARGIN_TOP, size * style.digits().line);
            margin(views, R.id.below, RemoteViews.MARGIN_START, size * 0.23f + slant);
            margin(views, R.id.below, RemoteViews.MARGIN_TOP,
                    size * (style.digits().line + 1.02f) + 14);
        }

        views.setViewVisibility(R.id.date, style.date() ? View.VISIBLE : View.GONE);
        String date = DateFormat.getBestDateTimePattern(locale, "EEEdMMMM");
        views.setCharSequence(R.id.date, "setFormat12Hour", date);
        views.setCharSequence(R.id.date, "setFormat24Hour", date);

        if (alarm < 0 || !style.alarm()) {
            views.setViewVisibility(R.id.alarm, View.GONE);
        } else {
            String pattern = DateFormat.getBestDateTimePattern(locale,
                    DateFormat.is24HourFormat(context) ? "EEEHm" : "EEEhm");
            views.setViewVisibility(R.id.alarm, View.VISIBLE);
            views.setTextViewText(R.id.alarm_time, DateFormat.format(pattern, alarm));
        }

        views.setOnClickPendingIntent(android.R.id.background, PendingIntent.getActivity(context,
                0, new Intent(AlarmClock.ACTION_SHOW_ALARMS)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
        return views;
    }

    private static void digits(Context context, RemoteViews views, int place, ClockStyle style,
            ClockStyle.Tint tint, float size, float slant, String format12, String format24) {
        RemoteViews digits = new RemoteViews(context.getPackageName(),
                style.slanted() ? style.digits().slanted : style.digits().upright);
        digits.setCharSequence(R.id.digits, "setFormat12Hour", format12);
        digits.setCharSequence(R.id.digits, "setFormat24Hour", format24);
        digits.setTextViewTextSize(R.id.digits, TypedValue.COMPLEX_UNIT_DIP, size);
        digits.setColor(R.id.digits, "setTextColor", tint.color);
        // Room for the slant, the view would cut it off.
        digits.setViewPadding(R.id.digits, 0, 0, Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, slant,
                context.getResources().getDisplayMetrics())), 0);
        views.removeAllViews(place);
        views.addView(place, digits);
    }

    private static void margin(RemoteViews views, int id, int side, float dp) {
        views.setViewLayoutMargin(id, side, dp, TypedValue.COMPLEX_UNIT_DIP);
    }
}
