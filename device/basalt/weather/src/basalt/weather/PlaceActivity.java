package basalt.weather;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Bundle;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowInsets;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;

import org.json.JSONException;

import java.io.IOException;
import java.util.List;

/** Window over the home screen: turns the weather on with a place, or off. */
public final class PlaceActivity extends Activity {
    private static final int WIDEST_DP = 640;

    private EditText mText;
    private TextView mStatus;
    private LinearLayout mPlaces;
    private int mSearch;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(null);
        setContentView(R.layout.place);
        mText = findViewById(R.id.text);
        mStatus = findViewById(R.id.status);
        mPlaces = findViewById(R.id.places);

        View outside = findViewById(R.id.outside);
        int padding = outside.getPaddingTop();
        int widest = Math.round(WIDEST_DP * getResources().getDisplayMetrics().density);
        outside.setOnApplyWindowInsetsListener((view, insets) -> {
            Insets bars = insets.getInsets(WindowInsets.Type.systemBars()
                    | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
            int width = getWindowManager().getCurrentWindowMetrics().getBounds().width();
            int side = Math.max(padding, (width - bars.left - bars.right - widest) / 2);
            view.setPadding(side + bars.left, padding + bars.top,
                    side + bars.right, padding + bars.bottom);
            return WindowInsets.CONSUMED;
        });
        outside.setOnClickListener(view -> finish());

        OpenMeteo.Place place = Store.place(this);
        if (place != null) {
            mText.setHint(place.name());
            findViewById(R.id.off).setVisibility(View.VISIBLE);
        }
        findViewById(R.id.off).setOnClickListener(view -> choose(null));
        findViewById(R.id.search).setOnClickListener(view -> search());
        findViewById(R.id.source).setOnClickListener(view -> {
            try {
                startActivity(new Intent(Intent.ACTION_VIEW,
                        Uri.parse(getString(R.string.source_url))));
            } catch (ActivityNotFoundException e) {
                // No browser is installed or enabled.
            }
        });
        mText.setOnEditorActionListener((view, action, event) -> {
            // The Enter key of a keyboard arrives twice, when pressed and when released.
            if (action == EditorInfo.IME_ACTION_SEARCH
                    || event != null && event.getAction() == KeyEvent.ACTION_DOWN) {
                search();
            }
            return true;
        });
    }

    private void search() {
        String text = mText.getText().toString().strip();
        if (text.isEmpty()) {
            return;
        }
        int search = ++mSearch;
        mPlaces.removeAllViews();
        mStatus.setText(R.string.waiting);
        String url = getString(R.string.search_url);
        String language = getResources().getConfiguration().getLocales().get(0).getLanguage();
        new Thread(() -> {
            List<OpenMeteo.Place> places;
            try {
                places = OpenMeteo.search(url, text, language);
            } catch (IOException | JSONException | RuntimeException e) {
                places = null;
            }
            List<OpenMeteo.Place> result = places;
            runOnUiThread(() -> {
                if (search == mSearch) {
                    show(result);
                }
            });
        }, "search").start();
    }

    void show(List<OpenMeteo.Place> places) {
        if (places == null || places.isEmpty()) {
            mStatus.setText(places == null ? R.string.failed : R.string.nothing);
            return;
        }
        mStatus.setText(R.string.explanation);
        for (OpenMeteo.Place place : places) {
            TextView row = (TextView) getLayoutInflater().inflate(R.layout.place_row, mPlaces, false);
            row.setText(place.region().isEmpty() ? place.name()
                    : place.name() + ", " + place.region());
            row.setOnClickListener(view -> choose(place));
            mPlaces.addView(row);
        }
        getSystemService(InputMethodManager.class)
                .hideSoftInputFromWindow(mText.getWindowToken(), 0);
    }

    private void choose(OpenMeteo.Place place) {
        Store.setPlace(this, place);
        WeatherWidget.update(this);
        UpdateJob.schedule(this, place != null);
        finish();
    }
}
