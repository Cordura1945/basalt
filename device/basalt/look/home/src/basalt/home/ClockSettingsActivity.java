package basalt.home;

import android.app.Activity;
import android.appwidget.AppWidgetManager;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Insets;
import android.graphics.Typeface;
import android.graphics.drawable.LayerDrawable;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.widget.FrameLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.Switch;

/** Changes the look of one clock widget. Every change is saved and shown at once. */
public final class ClockSettingsActivity extends Activity {
    private int mWidget;
    private ClockStyle mStyle;
    private FrameLayout mPreview;

    @Override
    protected void onCreate(Bundle state) {
        // Android would restore the switches after the style is loaded.
        super.onCreate(null);
        mWidget = getIntent().getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID,
                AppWidgetManager.INVALID_APPWIDGET_ID);
        if (mWidget == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish();
            return;
        }
        // The widget is also added if the user leaves without a change.
        setResult(RESULT_OK, new Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, mWidget));

        setContentView(R.layout.clock_settings);
        View outside = findViewById(R.id.outside);
        int padding = outside.getPaddingTop();
        outside.setOnApplyWindowInsetsListener((view, insets) -> {
            Insets bars = insets.getInsets(WindowInsets.Type.systemBars()
                    | WindowInsets.Type.displayCutout());
            view.setPadding(padding + bars.left, padding + bars.top,
                    padding + bars.right, padding + bars.bottom);
            return WindowInsets.CONSUMED;
        });

        mPreview = findViewById(R.id.preview);
        mPreview.addOnLayoutChangeListener((view, left, top, right, bottom,
                oldLeft, oldTop, oldRight, oldBottom) -> {
            if (right - left != oldRight - oldLeft || bottom - top != oldBottom - oldTop) {
                view.post(this::showPreview);
            }
        });
        findViewById(R.id.reset).setOnClickListener(view -> {
            showStyle(ClockStyle.DEFAULT);
            change();
        });
        findViewById(R.id.done).setOnClickListener(view -> finish());
        mStyle = ClockStyle.load(this, mWidget);
        showStyle(mStyle);
    }

    /** Takes the style from the controls. */
    private void change() {
        mStyle = new ClockStyle(chosen(R.id.fonts, ClockStyle.Digits.values()),
                chosen(R.id.hour_tints, ClockStyle.Tint.values()),
                chosen(R.id.minute_tints, ClockStyle.Tint.values()),
                chosen(R.id.sizes, ClockStyle.Size.values()),
                isOn(R.id.slanted), isOn(R.id.one_line), isOn(R.id.show_date),
                isOn(R.id.show_alarm));
        mStyle.save(this, mWidget);
        AppWidgetManager.getInstance(this).updateAppWidget(mWidget,
                ClockWidget.build(this, mStyle, ClockWidget.nextAlarm(this)));
        showPreview();
    }

    private <E> E chosen(int id, E[] values) {
        RadioGroup group = findViewById(id);
        return values[group.indexOfChild(group.findViewById(group.getCheckedRadioButtonId()))];
    }

    private boolean isOn(int id) {
        return ((Switch) findViewById(id)).isChecked();
    }

    private void showPreview() {
        float density = getResources().getDisplayMetrics().density;
        Bundle options = AppWidgetManager.getInstance(this).getAppWidgetOptions(mWidget);
        boolean landscape = getResources().getConfiguration().orientation
                == Configuration.ORIENTATION_LANDSCAPE;
        float width = Math.min(mPreview.getWidth() / density, options.getInt(landscape
                ? AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH
                : AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 340));
        float height = Math.min(mPreview.getHeight() / density, options.getInt(landscape
                ? AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT
                : AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 400));

        mPreview.removeAllViews();
        View clock = ClockWidget.build(this, mStyle, ClockWidget.nextAlarm(this), width, height)
                .apply(this, mPreview);
        // A tap would open the alarms.
        clock.setOnClickListener(null);
        clock.setClickable(false);
        mPreview.addView(clock, new FrameLayout.LayoutParams(Math.round(width * density),
                Math.round(height * density), Gravity.CENTER));
    }

    private void showStyle(ClockStyle style) {
        RadioGroup fonts = clear(R.id.fonts);
        for (ClockStyle.Digits digits : ClockStyle.Digits.values()) {
            RadioButton button = add(fonts, R.layout.choice, digits == style.digits());
            button.setText(digits.label);
            button.setTypeface(typeface(digits));
        }
        showTints(R.id.hour_tints, style.hours());
        showTints(R.id.minute_tints, style.minutes());
        RadioGroup sizes = clear(R.id.sizes);
        for (ClockStyle.Size size : ClockStyle.Size.values()) {
            add(sizes, R.layout.choice, size == style.size()).setText(size.label);
        }
        show(R.id.slanted, style.slanted());
        show(R.id.one_line, style.oneLine());
        show(R.id.show_date, style.date());
        show(R.id.show_alarm, style.alarm());
    }

    private void showTints(int id, ClockStyle.Tint chosen) {
        RadioGroup group = clear(id);
        for (ClockStyle.Tint tint : ClockStyle.Tint.values()) {
            RadioButton button = add(group, R.layout.tint, tint == chosen);
            button.setContentDescription(getText(tint.label));
            button.setTooltipText(getText(tint.label));
            ((LayerDrawable) button.getBackground().mutate())
                    .findDrawableByLayerId(R.id.dot).setTint(getColor(tint.color));
        }
    }

    private RadioGroup clear(int id) {
        RadioGroup group = findViewById(id);
        group.removeAllViews();
        return group;
    }

    private RadioButton add(RadioGroup group, int layout, boolean checked) {
        RadioButton button = (RadioButton) getLayoutInflater().inflate(layout, group, false);
        button.setId(View.generateViewId());
        button.setChecked(checked);
        group.addView(button);
        button.setOnClickListener(view -> change());
        return button;
    }

    private void show(int id, boolean on) {
        Switch view = findViewById(id);
        view.setChecked(on);
        view.setOnClickListener(clicked -> change());
    }

    private static Typeface typeface(ClockStyle.Digits digits) {
        return switch (digits) {
            case ROUND -> Typeface.create(Typeface.create("basalt-clock", 0), 600, false);
            case BOLD -> Typeface.create(Typeface.create("hanken-grotesk", 0), 800, false);
            case THIN -> Typeface.create(Typeface.create("hanken-grotesk", 0), 300, false);
            case SERIF -> Typeface.create("serif", Typeface.NORMAL);
        };
    }
}
