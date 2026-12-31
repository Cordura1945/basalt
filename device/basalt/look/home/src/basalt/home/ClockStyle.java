package basalt.home;

import android.content.Context;
import android.content.SharedPreferences;

/** What the user has chosen for one clock widget. */
record ClockStyle(Digits digits, Tint hours, Tint minutes, Size size, boolean slanted,
        boolean oneLine, boolean date, boolean alarm) {
    static final ClockStyle DEFAULT = new ClockStyle(Digits.ROUND, Tint.NEUTRAL, Tint.TURQUOISE,
            Size.LARGE, true, false, true, true);

    /** RemoteViews can't change the font or the slant, so each of them has its own layout. */
    enum Digits {
        // The round digits overlap a little, the others stand apart.
        ROUND(R.layout.digits_round, R.layout.digits_round_slanted, R.string.font_round, 0.66f, 1f),
        BOLD(R.layout.digits_bold, R.layout.digits_bold_slanted, R.string.font_bold, 0.79f, 0.94f),
        THIN(R.layout.digits_thin, R.layout.digits_thin_slanted, R.string.font_thin, 0.82f, 0.92f),
        SERIF(R.layout.digits_serif, R.layout.digits_serif_slanted, R.string.font_serif,
                0.82f, 0.90f);

        final int upright;
        final int slanted;
        final int label;
        /** From the hours down to the minutes, as part of the text size. */
        final float line;
        /** Text size compared to the round digits, so that all of them need the same room. */
        final float scale;

        Digits(int upright, int slanted, int label, float line, float scale) {
            this.upright = upright;
            this.slanted = slanted;
            this.label = label;
            this.line = line;
            this.scale = scale;
        }
    }

    enum Tint {
        NEUTRAL(R.color.clock, R.string.tint_neutral),
        TURQUOISE(R.color.accent, R.string.tint_turquoise),
        BLUE(R.color.blue, R.string.tint_blue),
        VIOLET(R.color.violet, R.string.tint_violet),
        PINK(R.color.pink, R.string.tint_pink),
        ORANGE(R.color.orange, R.string.tint_orange),
        YELLOW(R.color.yellow, R.string.tint_yellow),
        GREEN(R.color.green, R.string.tint_green),
        WHITE(R.color.white, R.string.tint_white),
        BLACK(R.color.black, R.string.tint_black);

        final int color;
        final int label;

        Tint(int color, int label) {
            this.color = color;
            this.label = label;
        }
    }

    enum Size {
        SMALL(0.6f, R.string.size_small),
        MEDIUM(0.8f, R.string.size_medium),
        LARGE(1f, R.string.size_large);

        final float scale;
        final int label;

        Size(float scale, int label) {
            this.scale = scale;
            this.label = label;
        }
    }

    static ClockStyle load(Context context, int widget) {
        SharedPreferences saved = saved(context);
        return new ClockStyle(
                load(saved, widget + ".digits", DEFAULT.digits),
                load(saved, widget + ".hours", DEFAULT.hours),
                load(saved, widget + ".minutes", DEFAULT.minutes),
                load(saved, widget + ".size", DEFAULT.size),
                saved.getBoolean(widget + ".slanted", DEFAULT.slanted),
                saved.getBoolean(widget + ".oneLine", DEFAULT.oneLine),
                saved.getBoolean(widget + ".date", DEFAULT.date),
                saved.getBoolean(widget + ".alarm", DEFAULT.alarm));
    }

    private static <E extends Enum<E>> E load(SharedPreferences saved, String key, E standard) {
        try {
            return Enum.valueOf(standard.getDeclaringClass(),
                    saved.getString(key, standard.name()));
        } catch (IllegalArgumentException e) {
            // A later version has removed the choice.
            return standard;
        }
    }

    void save(Context context, int widget) {
        saved(context).edit()
                .putString(widget + ".digits", digits.name())
                .putString(widget + ".hours", hours.name())
                .putString(widget + ".minutes", minutes.name())
                .putString(widget + ".size", size.name())
                .putBoolean(widget + ".slanted", slanted)
                .putBoolean(widget + ".oneLine", oneLine)
                .putBoolean(widget + ".date", date)
                .putBoolean(widget + ".alarm", alarm)
                .apply();
    }

    static void delete(Context context, int[] widgets) {
        SharedPreferences saved = saved(context);
        SharedPreferences.Editor editor = saved.edit();
        for (int widget : widgets) {
            for (String key : saved.getAll().keySet()) {
                if (key.startsWith(widget + ".")) {
                    editor.remove(key);
                }
            }
        }
        editor.apply();
    }

    private static SharedPreferences saved(Context context) {
        return context.getSharedPreferences("clocks", Context.MODE_PRIVATE);
    }
}
