package basalt.home;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Bundle;
import android.view.KeyEvent;
import android.view.View;
import android.view.WindowInsets;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;

/** Takes a question and hands it to the browser. This app has no access to the network. */
public final class SearchActivity extends Activity {
    static final String EXTRA_AI = "ai";
    private static final int WIDEST_DP = 640;

    private EditText mText;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(null);
        setContentView(R.layout.search);
        mText = findViewById(R.id.text);
        boolean ai = getIntent().getBooleanExtra(EXTRA_AI, false);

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

        if (ai) {
            mText.setHint(R.string.ask_ai);
        }
        findViewById(R.id.ask).setOnClickListener(view -> open(true));
        findViewById(R.id.search).setOnClickListener(view -> open(false));
        mText.setOnEditorActionListener((view, action, event) -> {
            // The Enter key of a keyboard arrives twice, when pressed and when released.
            if (action == EditorInfo.IME_ACTION_SEARCH || event != null
                    && event.getAction() == KeyEvent.ACTION_DOWN) {
                open(ai);
            }
            return true;
        });
        mText.requestFocus();
    }

    private void open(boolean ai) {
        String text = mText.getText().toString().strip();
        if (text.isEmpty() && !ai) {
            return;
        }
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, address(this, text, ai))
                    .addCategory(Intent.CATEGORY_BROWSABLE)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        } catch (ActivityNotFoundException e) {
            // No browser is installed or enabled.
        }
        finish();
    }

    static Uri address(Context context, String text, boolean ai) {
        if (text.isEmpty()) {
            return Uri.parse(context.getString(R.string.ai_start_url));
        }
        return Uri.parse(context.getString(ai ? R.string.ai_url : R.string.search_url)
                + Uri.encode(text));
    }
}
