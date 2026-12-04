package org.embertv.home;

import android.app.Activity;
import android.graphics.Color;
import android.os.Bundle;
import android.util.TypedValue;
import android.widget.GridLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

/** Every launchable app, alphabetical, for anything not pinned. Main profile only. */
public class AllAppsActivity extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        ScrollView scroll = new ScrollView(this);
        scroll.setBackgroundColor(Color.BLACK);
        GridLayout grid = new GridLayout(this);
        grid.setColumnCount(5);
        int pad = dp(40);
        grid.setPadding(pad, dp(24), pad, dp(24));

        TextView title = new TextView(this);
        title.setText("All apps");
        title.setTextColor(TileView.palette.text);
        title.setTextSize(26);
        GridLayout.LayoutParams tp = new GridLayout.LayoutParams(GridLayout.spec(0), GridLayout.spec(0, 5));
        tp.bottomMargin = dp(16);
        grid.addView(title, tp);

        List<Map.Entry<String, String>> apps = new ArrayList<>(Installed.apps(this).entrySet());
        apps.sort((a, b) -> a.getValue().compareToIgnoreCase(b.getValue()));
        int h = dp(100), w = h * 16 / 9;
        boolean first = true;
        for (Map.Entry<String, String> e : apps) {
            TileView v = new TileView(this, Tile.app(e.getKey(), e.getValue()), w, h);
            GridLayout.LayoutParams lp = new GridLayout.LayoutParams();
            lp.width = w;
            lp.height = h;
            lp.setMargins(dp(7), dp(7), dp(7), dp(7));
            grid.addView(v, lp);
            v.setOnClickListener(x -> Launch.app(this, e.getKey()));
            if (first) { v.requestFocus(); first = false; }
        }
        scroll.addView(grid);
        setContentView(scroll);
    }

    int dp(int v) {
        return (int) TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics());
    }
}
