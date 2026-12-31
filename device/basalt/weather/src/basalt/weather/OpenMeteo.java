package basalt.weather;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URI;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/** Asks Open-Meteo for places and for the weather. Needs no key and no account. */
final class OpenMeteo {
    private static final int TIMEOUT = 15_000;
    private static final int LARGEST_ANSWER = 100_000;

    record Place(String name, String region, double latitude, double longitude) {
    }

    /** Degrees Celsius and the code of the World Meteorological Organization. */
    record Weather(double celsius, int code, boolean day) {
    }

    private OpenMeteo() {
    }

    static List<Place> search(String url, String text, String language)
            throws IOException, JSONException {
        return parsePlaces(request(url + "?count=6&format=json&language="
                + URLEncoder.encode(language, StandardCharsets.UTF_8)
                + "&name=" + URLEncoder.encode(text, StandardCharsets.UTF_8)));
    }

    static Weather weather(String url, Place place) throws IOException, JSONException {
        return parseWeather(request(url + "?current=temperature_2m,weather_code,is_day"
                + "&latitude=" + rounded(place.latitude())
                + "&longitude=" + rounded(place.longitude())));
    }

    /** About 10 km, enough for the weather. */
    static String rounded(double degrees) {
        return String.format(Locale.ROOT, "%.1f", degrees);
    }

    static List<Place> parsePlaces(String answer) throws JSONException {
        List<Place> places = new ArrayList<>();
        JSONArray results = new JSONObject(answer).optJSONArray("results");
        for (int i = 0; results != null && i < results.length(); i++) {
            JSONObject result = results.getJSONObject(i);
            String region = result.optString("admin1");
            String country = result.optString("country");
            places.add(new Place(result.getString("name"),
                    region.isEmpty() || country.isEmpty() ? region + country
                            : region + ", " + country,
                    result.getDouble("latitude"), result.getDouble("longitude")));
        }
        return places;
    }

    static Weather parseWeather(String answer) throws JSONException {
        JSONObject current = new JSONObject(answer).getJSONObject("current");
        return new Weather(current.getDouble("temperature_2m"), current.getInt("weather_code"),
                current.optInt("is_day", 1) == 1);
    }

    private static String request(String address) throws IOException {
        HttpURLConnection connection =
                (HttpURLConnection) URI.create(address).toURL().openConnection();
        try {
            connection.setConnectTimeout(TIMEOUT);
            connection.setReadTimeout(TIMEOUT);
            connection.setInstanceFollowRedirects(false);
            connection.setUseCaches(false);
            // Android would send the model and the version of the system otherwise.
            connection.setRequestProperty("User-Agent", "Mozilla/5.0");
            int status = connection.getResponseCode();
            if (status != HttpURLConnection.HTTP_OK) {
                throw new IOException("status " + status);
            }
            try (InputStream in = connection.getInputStream()) {
                byte[] answer = in.readNBytes(LARGEST_ANSWER + 1);
                if (answer.length > LARGEST_ANSWER) {
                    throw new IOException("answer too long");
                }
                return new String(answer, StandardCharsets.UTF_8);
            }
        } finally {
            connection.disconnect();
        }
    }
}
