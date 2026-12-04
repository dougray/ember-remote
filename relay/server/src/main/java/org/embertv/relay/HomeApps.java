package org.embertv.relay;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

/** Reads a TV's tiles from Ember Home's home.json: its apps row, then its games row. */
final class HomeApps {
    private HomeApps() {}

    /** Empty when the text isn't Ember Home's config (missing file, half a file). */
    static Optional<List<App>> parse(String json) {
        try {
            JsonElement root = JsonParser.parseString(json == null ? "" : json);
            if (!root.isJsonObject()) return Optional.empty();
            List<App> out = new ArrayList<>();
            add(out, root.getAsJsonObject(), "apps");
            add(out, root.getAsJsonObject(), "games");
            return Optional.of(List.copyOf(out));
        } catch (RuntimeException e) {
            return Optional.empty();
        }
    }

    private static void add(List<App> out, JsonObject root, String row) {
        if (!root.has(row) || !root.get(row).isJsonArray()) return;
        JsonArray items = root.getAsJsonArray(row);
        for (JsonElement e : items) {
            if (!e.isJsonObject()) continue;
            JsonObject o = e.getAsJsonObject();
            if (!o.has("package") || !o.get("package").isJsonPrimitive()) continue;
            String pkg = o.get("package").getAsString();
            String label = o.has("label") && o.get("label").isJsonPrimitive() ? o.get("label").getAsString() : pkg;
            out.add(new App(label, pkg));
        }
    }
}
