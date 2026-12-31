package basalt.home;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.widget.RemoteViews;

import java.time.DayOfWeek;
import java.time.LocalDate;
import java.time.ZoneId;
import java.time.format.DateTimeFormatter;
import java.time.format.TextStyle;
import java.time.temporal.TemporalAdjusters;
import java.time.temporal.WeekFields;
import java.util.Locale;

/** The current month. Shows no appointments and reads no calendar. */
public final class CalendarWidget extends AppWidgetProvider {
    private static final String ACTION_NEW_DAY = "basalt.home.NEW_DAY";

    @Override
    public void onReceive(Context context, Intent intent) {
        if (AppWidgetManager.ACTION_APPWIDGET_UPDATE.equals(intent.getAction())
                || AppWidgetManager.ACTION_APPWIDGET_DISABLED.equals(intent.getAction())) {
            super.onReceive(context, intent);
            return;
        }
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        onUpdate(context, manager,
                manager.getAppWidgetIds(new ComponentName(context, CalendarWidget.class)));
    }

    @Override
    public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        if (ids.length == 0) {
            return;
        }
        LocalDate today = LocalDate.now();
        manager.updateAppWidget(ids, build(context, today));

        // Doesn't wake the tablet, a missed change of the day arrives when the display goes on.
        long midnight = today.plusDays(1).atStartOfDay(ZoneId.systemDefault())
                .toInstant().toEpochMilli();
        context.getSystemService(AlarmManager.class).setWindow(
                AlarmManager.RTC, midnight, 10 * 60 * 1000, newDay(context));
    }

    @Override
    public void onDisabled(Context context) {
        context.getSystemService(AlarmManager.class).cancel(newDay(context));
    }

    private static PendingIntent newDay(Context context) {
        return PendingIntent.getBroadcast(context, 0,
                new Intent(context, CalendarWidget.class).setAction(ACTION_NEW_DAY),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }

    static RemoteViews build(Context context, LocalDate today) {
        Locale locale = context.getResources().getConfiguration().getLocales().get(0);
        String name = context.getPackageName();
        RemoteViews views = new RemoteViews(name, R.layout.calendar_widget);
        views.setTextViewText(R.id.month,
                today.getMonth().getDisplayName(TextStyle.FULL_STANDALONE, locale));
        views.setTextViewText(R.id.year, DateTimeFormatter.ofPattern("uuuu", locale).format(today));

        views.removeAllViews(R.id.weeks);
        DayOfWeek first = WeekFields.of(locale).getFirstDayOfWeek();
        RemoteViews header = new RemoteViews(name, R.layout.calendar_week);
        for (int i = 0; i < 7; i++) {
            header.addView(R.id.week, day(name, R.layout.calendar_weekday,
                    first.plus(i).getDisplayName(TextStyle.SHORT_STANDALONE, locale)));
        }
        views.addView(R.id.weeks, header);

        LocalDate day = today.withDayOfMonth(1).with(TemporalAdjusters.previousOrSame(first));
        LocalDate end = today.with(TemporalAdjusters.lastDayOfMonth());
        while (!day.isAfter(end)) {
            RemoteViews week = new RemoteViews(name, R.layout.calendar_week);
            for (int i = 0; i < 7; i++, day = day.plusDays(1)) {
                int layout = day.equals(today) ? R.layout.calendar_today
                        : day.getMonth() == today.getMonth() ? R.layout.calendar_day
                        : R.layout.calendar_other_day;
                week.addView(R.id.week, day(name, layout,
                        String.format(locale, "%d", day.getDayOfMonth())));
            }
            views.addView(R.id.weeks, week);
        }

        views.setOnClickPendingIntent(android.R.id.background, PendingIntent.getActivity(context,
                0, new Intent(Intent.ACTION_MAIN)
                        .addCategory(Intent.CATEGORY_APP_CALENDAR)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
        return views;
    }

    private static RemoteViews day(String packageName, int layout, String text) {
        RemoteViews views = new RemoteViews(packageName, layout);
        views.setTextViewText(R.id.day, text);
        return views;
    }
}
