package basalt.weather;

import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;

import org.json.JSONException;

import java.io.IOException;

/** Loads the weather about once an hour while a place is chosen and the widget is in use. */
public final class UpdateJob extends JobService {
    private static final int HOURLY = 1;
    private static final int NOW = 2;
    private static final long HOUR = 60 * 60 * 1000L;

    /** Starts or stops the updates, whichever fits the settings. */
    static void schedule(Context context, boolean now) {
        JobScheduler scheduler = context.getSystemService(JobScheduler.class);
        if (Store.place(context) == null || WeatherWidget.ids(context).length == 0) {
            scheduler.cancelAll();
            return;
        }
        ComponentName service = new ComponentName(context, UpdateJob.class);
        if (scheduler.getPendingJob(HOURLY) == null) {
            scheduler.schedule(new JobInfo.Builder(HOURLY, service)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_NOT_ROAMING)
                    .setPeriodic(HOUR)
                    .build());
        }
        if (now) {
            scheduler.schedule(new JobInfo.Builder(NOW, service)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_NOT_ROAMING)
                    .build());
        }
    }

    @Override
    public boolean onStartJob(JobParameters parameters) {
        OpenMeteo.Place place = Store.place(this);
        if (place == null) {
            return false;
        }
        new Thread(() -> {
            OpenMeteo.Weather weather;
            try {
                weather = OpenMeteo.weather(getString(R.string.weather_url), place);
            } catch (IOException | JSONException | RuntimeException e) {
                weather = null; // The next run tries again.
            }
            OpenMeteo.Weather result = weather;
            getMainExecutor().execute(() -> {
                // Another place may have been chosen in the meantime, or none.
                if (result != null && place.equals(Store.place(this))) {
                    Store.setWeather(this, result);
                }
                WeatherWidget.update(this);
                jobFinished(parameters, false);
            });
        }, "weather").start();
        return true;
    }

    @Override
    public boolean onStopJob(JobParameters parameters) {
        return true;
    }
}
