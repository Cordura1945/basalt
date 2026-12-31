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
import android.view.View;
import android.widget.RemoteViews;

import java.util.Locale;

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

    static RemoteViews build(Context context, long alarm) {
        Locale locale = context.getResources().getConfiguration().getLocales().get(0);
        RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.clock_widget);

        String date = DateFormat.getBestDateTimePattern(locale, "EEEEdMMMM");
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
}
