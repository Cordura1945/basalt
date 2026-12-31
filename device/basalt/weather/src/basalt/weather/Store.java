package basalt.weather;

import android.content.Context;
import android.content.SharedPreferences;

/** The chosen place and the last weather. Without a place nothing is ever sent. */
final class Store {
    private static final long MAX_AGE = 3 * 60 * 60 * 1000L;

    private Store() {
    }

    private static SharedPreferences open(Context context) {
        return context.getSharedPreferences("weather", Context.MODE_PRIVATE);
    }

    static OpenMeteo.Place place(Context context) {
        SharedPreferences store = open(context);
        String name = store.getString("name", null);
        return name == null ? null : new OpenMeteo.Place(name, "",
                Double.parseDouble(store.getString("latitude", "0")),
                Double.parseDouble(store.getString("longitude", "0")));
    }

    /** Null turns the weather off and forgets everything. */
    static void setPlace(Context context, OpenMeteo.Place place) {
        SharedPreferences.Editor editor = open(context).edit().clear();
        if (place != null) {
            editor.putString("name", place.name())
                    .putString("latitude", OpenMeteo.rounded(place.latitude()))
                    .putString("longitude", OpenMeteo.rounded(place.longitude()));
        }
        editor.commit();
    }

    /** The last weather, or null when there is none or it is too old. */
    static OpenMeteo.Weather weather(Context context) {
        SharedPreferences store = open(context);
        long age = System.currentTimeMillis() - store.getLong("time", 0);
        return age < 0 || age > MAX_AGE ? null : new OpenMeteo.Weather(
                store.getFloat("celsius", 0), store.getInt("code", 0), store.getBoolean("day", true));
    }

    static boolean hadWeather(Context context) {
        return open(context).contains("time");
    }

    static void setWeather(Context context, OpenMeteo.Weather weather) {
        open(context).edit()
                .putLong("time", System.currentTimeMillis())
                .putFloat("celsius", (float) weather.celsius())
                .putInt("code", weather.code())
                .putBoolean("day", weather.day())
                .commit();
    }
}
