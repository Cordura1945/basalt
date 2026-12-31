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

import java.util.Locale;
import java.util.Map;

/** Date, time and the next alarm. The time itself is kept by the TextClock in the launcher. */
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
        if (ids.length > 0) {
            AlarmManager.AlarmClockInfo alarm =
                    context.getSystemService(AlarmManager.class).getNextAlarmClock();
            manager.updateAppWidget(ids,
                    build(context, alarm == null ? -1 : alarm.getTriggerTime()));
        }
    }

    /** Sizes of the digits in dp, each with the smallest widget that has room for it. */
    static RemoteViews build(Context context, long alarm) {
        return new RemoteViews(Map.of(
                new SizeF(150, 100), build(context, alarm, 48),
                new SizeF(180, 230), build(context, alarm, 96),
                new SizeF(240, 300), build(context, alarm, 130),
                new SizeF(300, 384), build(context, alarm, 184)));
    }

    private static RemoteViews build(Context context, long alarm, float digits) {
        Locale locale = context.getResources().getConfiguration().getLocales().get(0);
        RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.clock_widget);

        // The minutes overlap the hours a little and are further to the right.
        for (int id : new int[] {R.id.hours, R.id.minutes}) {
            views.setTextViewTextSize(id, TypedValue.COMPLEX_UNIT_DIP, digits);
            // Room for the slant, the view would cut it off.
            views.setViewPadding(id, 0, 0, Math.round(TypedValue.applyDimension(
                    TypedValue.COMPLEX_UNIT_DIP, digits * 0.2f,
                    context.getResources().getDisplayMetrics())), 0);
        }
        margin(views, R.id.hours, RemoteViews.MARGIN_START, digits * 0.17f);
        margin(views, R.id.minutes, RemoteViews.MARGIN_START, digits * 0.37f);
        margin(views, R.id.minutes, RemoteViews.MARGIN_TOP, digits * 0.66f);
        margin(views, R.id.below, RemoteViews.MARGIN_START, digits * 0.43f);
        margin(views, R.id.below, RemoteViews.MARGIN_TOP, digits * 1.68f + 14);

        String date = DateFormat.getBestDateTimePattern(locale, "EEEdMMMM");
        views.setCharSequence(R.id.date, "setFormat12Hour", date);
        views.setCharSequence(R.id.date, "setFormat24Hour", date);

        if (alarm < 0) {
            views.setViewVisibility(R.id.alarm, View.INVISIBLE);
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

    private static void margin(RemoteViews views, int id, int side, float dp) {
        views.setViewLayoutMargin(id, side, dp, TypedValue.COMPLEX_UNIT_DIP);
    }
}
