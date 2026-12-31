package basalt.home;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.os.Bundle;

/** Opens the app list of the launcher and closes itself. */
public final class AllAppsActivity extends Activity {
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        try {
            startActivity(new Intent(Intent.ACTION_ALL_APPS)
                    .setPackage("com.android.launcher3")
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
        } catch (ActivityNotFoundException e) {
            // Another launcher is installed, it has its own app list.
        }
        finish();
    }
}
