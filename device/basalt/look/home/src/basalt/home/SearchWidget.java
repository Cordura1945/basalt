package basalt.home;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.widget.RemoteViews;

/** Opens the window for the search. Android doesn't allow typing in a widget itself. */
public final class SearchWidget extends AppWidgetProvider {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (!Intent.ACTION_LOCALE_CHANGED.equals(intent.getAction())) {
            super.onReceive(context, intent);
            return;
        }
        AppWidgetManager manager = AppWidgetManager.getInstance(context);
        onUpdate(context, manager,
                manager.getAppWidgetIds(new ComponentName(context, SearchWidget.class)));
    }

    @Override
    public void onUpdate(Context context, AppWidgetManager manager, int[] ids) {
        if (ids.length > 0) {
            manager.updateAppWidget(ids, build(context));
        }
    }

    static RemoteViews build(Context context) {
        RemoteViews views = new RemoteViews(context.getPackageName(), R.layout.search_widget);
        views.setTextViewText(R.id.label, context.getString(R.string.search_hint));
        views.setTextViewText(R.id.ai_label, context.getString(R.string.ask_ai));
        views.setOnClickPendingIntent(android.R.id.background, open(context, 0, false));
        views.setOnClickPendingIntent(R.id.ai, open(context, 1, true));
        return views;
    }

    private static PendingIntent open(Context context, int code, boolean ai) {
        return PendingIntent.getActivity(context, code,
                new Intent(context, SearchActivity.class)
                        .putExtra(SearchActivity.EXTRA_AI, ai)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
    }
}
