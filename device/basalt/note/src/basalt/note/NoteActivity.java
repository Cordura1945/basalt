package basalt.note;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipDescription;
import android.content.ClipboardManager;
import android.content.Intent;
import android.graphics.Insets;
import android.os.Bundle;
import android.os.PersistableBundle;
import android.text.InputType;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.view.inputmethod.InputMethodManager;
import android.widget.Button;
import android.widget.EditText;
import android.widget.TextView;

import java.io.IOException;
import java.security.GeneralSecurityException;

/** Window over the home screen: takes a message and shows the link to it. */
public final class NoteActivity extends Activity {
    private EditText mText;
    private TextView mStatus;
    private Button mCopy;
    private Button mAction;
    private String mLink;
    private boolean mSending;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(null);
        // No screenshots, and nothing of the message in the overview of recent apps
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
        setContentView(R.layout.note);
        mText = findViewById(R.id.text);
        mStatus = findViewById(R.id.status);
        mCopy = findViewById(R.id.copy);
        mAction = findViewById(R.id.action);

        View outside = findViewById(R.id.outside);
        int padding = outside.getPaddingTop();
        outside.setOnApplyWindowInsetsListener((view, insets) -> {
            Insets bars = insets.getInsets(WindowInsets.Type.systemBars()
                    | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
            view.setPadding(padding + bars.left, padding + bars.top,
                    padding + bars.right, padding + bars.bottom);
            return WindowInsets.CONSUMED;
        });
        // A tap next to the window closes it, but doesn't throw away a message.
        outside.setOnClickListener(view -> {
            if (mLink != null || (!mSending && mText.length() == 0)) {
                finish();
            }
        });
        mAction.setOnClickListener(view -> {
            if (mLink == null) {
                send();
            } else {
                share();
            }
        });
        mCopy.setOnClickListener(view -> copy());
        mText.requestFocus();

        // On narrow screens the card takes the whole width.
        View card = findViewById(R.id.card);
        int widest = card.getLayoutParams().width;
        outside.addOnLayoutChangeListener((view, l, t, r, b, ol, ot, or, ob) -> {
            int width = Math.min(widest,
                    view.getWidth() - view.getPaddingLeft() - view.getPaddingRight());
            if (width > 0 && card.getLayoutParams().width != width) {
                card.getLayoutParams().width = width;
                card.post(card::requestLayout);
            }
        });
    }

    private void send() {
        String message = mText.getText().toString();
        if (mSending || message.isBlank()) {
            return;
        }
        mSending = true;
        mAction.setEnabled(false);
        mText.setEnabled(false);
        mStatus.setText(R.string.working);
        String server = getString(R.string.server);
        new Thread(() -> {
            String link;
            try {
                link = Cryptgeon.send(server, message);
            } catch (IOException | GeneralSecurityException | RuntimeException e) {
                // Not logged, the text of an exception could contain the address.
                link = null;
            }
            String result = link;
            runOnUiThread(() -> show(result));
        }, "send").start();
    }

    void show(String link) {
        mSending = false;
        mAction.setEnabled(true);
        mText.setEnabled(true);
        if (link == null) {
            mStatus.setText(R.string.failed);
            return;
        }
        mLink = link;
        mText.setInputType(InputType.TYPE_NULL);
        mText.setSingleLine(false);
        mText.setTextIsSelectable(true);
        mText.setText(link);
        mStatus.setText(R.string.ready);
        mAction.setText(R.string.share);
        mCopy.setVisibility(View.VISIBLE);
        getSystemService(InputMethodManager.class)
                .hideSoftInputFromWindow(mText.getWindowToken(), 0);
    }

    private void copy() {
        ClipData clip = ClipData.newPlainText(getString(R.string.app_name), mLink);
        PersistableBundle extras = new PersistableBundle();
        // The preview of the clipboard hides it.
        extras.putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true);
        clip.getDescription().setExtras(extras);
        getSystemService(ClipboardManager.class).setPrimaryClip(clip);
        mCopy.setText(R.string.copied);
    }

    private void share() {
        startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND)
                .setType("text/plain").putExtra(Intent.EXTRA_TEXT, mLink), null));
    }
}
