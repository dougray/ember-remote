package org.embertv.relay;

import com.google.gson.Gson;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.logging.Logger;

/**
 * The relay's JSON API. Watches use /pair, /pair/confirm, /tvs and
 * /tvs/{id}/command with their own token; the Mac uses /admin/* with the
 * admin token. Logs method, path and status only: never bodies or headers,
 * which carry tokens, codes and proofs.
 */
public final class Api {
    static final String BAD_CODE = "That code didn't work. Check it and try again.";
    static final String UNAUTHORIZED = "This watch isn't paired with Ember Relay. Pair it again.";
    static final String FORBIDDEN = "This watch can't do that.";
    private static final int MAX_BODY = 64 * 1024;
    private static final Gson GSON = new com.google.gson.GsonBuilder().disableHtmlEscaping().create();
    private static final Logger LOG = Logger.getLogger(Api.class.getName());

    private final Store store;
    private final TvControls tvs;
    private final Pairing pairing;

    private Api(Store store, TvControls tvs, Pairing pairing) {
        this.store = store;
        this.tvs = tvs;
        this.pairing = pairing;
    }

    public static void attach(HttpServer server, Store store, TvControls tvs, Pairing pairing) {
        Api api = new Api(store, tvs, pairing);
        server.createContext("/", api::handle);
    }

    /** A finished answer: status and optional JSON body. */
    private record Reply(int status, Object body) {
        static Reply json(Object body) { return new Reply(200, body); }
        static Reply empty() { return new Reply(204, null); }
        static Reply error(int status, String message) { return new Reply(status, Map.of("message", message)); }
    }

    private void handle(HttpExchange ex) throws IOException {
        Reply reply;
        try {
            reply = route(ex.getRequestMethod(), ex.getRequestURI().getPath(), ex);
        } catch (BadRequest e) {
            reply = Reply.error(400, e.getMessage());
        } catch (RuntimeException e) {
            LOG.warning("internal error on " + ex.getRequestURI().getPath() + ": " + e.getClass().getSimpleName());
            reply = Reply.error(500, "Ember Relay hit a problem.");
        }
        LOG.info(ex.getRequestMethod() + " " + ex.getRequestURI().getPath() + " -> " + reply.status());
        send(ex, reply);
    }

    private Reply route(String method, String path, HttpExchange ex) throws IOException {
        String[] p = path.replaceAll("/+$", "").split("/");   // "", "tvs", "{id}", "command"
        if (path.equals("/pair/hello") && method.equals("GET")) return Reply.empty();
        if (path.equals("/pair") && method.equals("POST")) return pair(body(ex));
        if (path.equals("/pair/confirm") && method.equals("POST")) return confirm(body(ex));
        if (path.equals("/tvs") && method.equals("GET")) return withWatch(ex, w -> Reply.json(tvList(w.tvIds())));
        if (p.length == 4 && p[1].equals("tvs") && p[3].equals("command") && method.equals("POST")) {
            JsonObject body = body(ex);
            return withWatch(ex, w -> command(w, p[2], body));
        }
        if (p.length >= 3 && p[1].equals("admin")) {
            if (!isAdmin(ex)) return Reply.error(401, UNAUTHORIZED);
            return admin(method, p, ex);
        }
        return Reply.error(404, "Not found.");
    }

    // ---- watch routes

    private Reply pair(JsonObject body) {
        Optional<Pairing.Offer> offer = pairing.offer(string(body, "nonce"), string(body, "request"));
        if (offer.isEmpty()) return Reply.error(403, BAD_CODE);
        Pairing.Offer o = offer.get();
        Map<String, Object> out = new LinkedHashMap<>();
        out.put("pairingId", o.pairingId());
        out.put("token", o.token());
        out.put("fingerprint", o.fingerprint());
        out.put("mac", o.mac());
        return Reply.json(out);
    }

    private Reply confirm(JsonObject body) {
        String pairingId = string(body, "pairingId");
        List<String> ids = pairing.pendingTvIds(pairingId);
        return switch (pairing.confirm(pairingId, string(body, "proof"))) {
            case OK -> Reply.json(Map.of("tvs", tvList(ids)));
            case WRONG -> Reply.error(403, BAD_CODE);
            case DEAD -> Reply.error(410, BAD_CODE);
        };
    }

    private Reply command(Watch w, String tvId, JsonObject body) {
        if (!w.tvIds().contains(tvId)) return Reply.error(403, FORBIDDEN);
        Optional<Tv> tv = store.tv(tvId);
        Optional<TvControl> control = tvs.get(tvId);
        if (tv.isEmpty() || control.isEmpty()) return Reply.error(403, FORBIDDEN);
        Command c = Command.parse(string(body, "command")).orElseThrow(() -> new BadRequest("Unknown command."));
        String pkg = null;
        if (c == Command.OPEN_APP) {
            pkg = string(body, "package");
            String wanted = pkg;
            if (wanted == null || control.get().apps().stream().noneMatch(a -> a.pkg().equals(wanted))) {
                return Reply.error(403, FORBIDDEN);
            }
        }
        try {
            control.get().send(c, pkg);
            return Reply.empty();
        } catch (UnreachableException e) {
            return Reply.error(503, "Can't reach " + tv.get().name() + ". Is it on?");
        } catch (IllegalArgumentException e) {
            return Reply.error(400, "Unknown app.");
        }
    }

    private List<Map<String, Object>> tvList(List<String> ids) {
        List<Map<String, Object>> out = new ArrayList<>();
        for (String id : ids) {
            store.tv(id).ifPresent(tv -> {
                Optional<TvControl> c = tvs.get(id);
                Map<String, Object> m = new LinkedHashMap<>();
                m.put("id", tv.id());
                m.put("name", tv.name());
                m.put("accent", tv.accent());
                m.put("reachable", c.map(TvControl::reachable).orElse(false));
                m.put("apps", c.map(TvControl::apps).orElse(List.of()));
                out.add(m);
            });
        }
        return out;
    }

    // ---- admin routes

    private Reply admin(String method, String[] p, HttpExchange ex) throws IOException {
        String what = p[2];
        String id = p.length > 3 ? p[3] : null;
        if (what.equals("tvs")) {
            if (method.equals("GET") && id == null) {
                List<Map<String, Object>> out = new ArrayList<>();
                for (Tv tv : store.tvs()) {
                    Map<String, Object> m = new LinkedHashMap<>();
                    m.put("id", tv.id());
                    m.put("name", tv.name());
                    m.put("address", tv.address());
                    m.put("accent", tv.accent());
                    m.put("reachable", tvs.get(tv.id()).map(TvControl::reachable).orElse(false));
                    out.add(m);
                }
                return Reply.json(out);
            }
            if (method.equals("POST") && id == null) {
                JsonObject body = body(ex);
                String name = required(body, "name"), address = required(body, "address"), accent = required(body, "accent");
                if (!address.matches("[A-Za-z0-9.:\\-\\[\\]]{1,253}")) throw new BadRequest("That address doesn't look right.");
                if (!accent.equals("red") && !accent.equals("blue")) throw new BadRequest("Accent is red or blue.");
                Tv tv = store.addTv(name.strip(), address, accent);
                tvs.prepare(tv.id());
                return Reply.json(Map.of("id", tv.id()));
            }
            if (method.equals("DELETE") && id != null) {
                store.removeTv(id);
                return Reply.empty();
            }
        }
        if (what.equals("pairings") && method.equals("POST") && id == null) {
            JsonObject body = body(ex);
            String name = required(body, "watchName");
            List<String> ids = new ArrayList<>();
            if (body.has("tvIds") && body.get("tvIds").isJsonArray()) {
                for (JsonElement e : body.getAsJsonArray("tvIds")) ids.add(e.getAsString());
            }
            if (ids.isEmpty() || ids.stream().anyMatch(t -> store.tv(t).isEmpty())) {
                throw new BadRequest("Pick at least one TV.");
            }
            String code = pairing.open(name.strip(), ids);
            return Reply.json(Map.of("code", code, "expiresAt", pairing.expiresAt().toString()));
        }
        if (what.equals("watches")) {
            if (method.equals("GET") && id == null) {
                List<Map<String, Object>> out = new ArrayList<>();
                for (Watch w : store.watches()) {
                    out.add(Map.of("id", w.id(), "name", w.name(), "tvIds", w.tvIds(), "pairedAt", w.pairedAt()));
                }
                return Reply.json(out);
            }
            if (method.equals("DELETE") && id != null) {
                store.removeWatch(id);
                return Reply.empty();
            }
        }
        return Reply.error(404, "Not found.");
    }

    // ---- plumbing

    private interface WatchRoute { Reply run(Watch w); }

    private Reply withWatch(HttpExchange ex, WatchRoute r) {
        Optional<Watch> w = store.watchForToken(bearer(ex));
        return w.isPresent() ? r.run(w.get()) : Reply.error(401, UNAUTHORIZED);
    }

    private boolean isAdmin(HttpExchange ex) {
        String hash = store.adminTokenHash();
        return hash != null && Tokens.matches(bearer(ex), hash);
    }

    private static String bearer(HttpExchange ex) {
        String h = ex.getRequestHeaders().getFirst("Authorization");
        return h != null && h.startsWith("Bearer ") ? h.substring(7).trim() : null;
    }

    private static final class BadRequest extends RuntimeException {
        BadRequest(String message) { super(message); }
    }

    private static JsonObject body(HttpExchange ex) throws IOException {
        try (InputStream in = ex.getRequestBody()) {
            byte[] b = in.readNBytes(MAX_BODY + 1);
            if (b.length > MAX_BODY) throw new BadRequest("Too much data.");
            if (b.length == 0) return new JsonObject();
            JsonElement e = JsonParser.parseString(new String(b, StandardCharsets.UTF_8));
            if (!e.isJsonObject()) throw new BadRequest("Expected a JSON object.");
            return e.getAsJsonObject();
        } catch (com.google.gson.JsonParseException e) {
            throw new BadRequest("That isn't valid JSON.");
        }
    }

    private static String string(JsonObject o, String key) {
        JsonElement e = o.get(key);
        return e != null && e.isJsonPrimitive() ? e.getAsString() : null;
    }

    private static String required(JsonObject o, String key) {
        String s = string(o, key);
        if (s == null || s.isBlank()) throw new BadRequest("Missing " + key + ".");
        return s;
    }

    private static void send(HttpExchange ex, Reply r) throws IOException {
        if (r.body() == null) {
            ex.sendResponseHeaders(r.status(), -1);
            ex.close();
            return;
        }
        byte[] b = GSON.toJson(r.body()).getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", "application/json");
        ex.sendResponseHeaders(r.status(), b.length);
        try (OutputStream out = ex.getResponseBody()) {
            out.write(b);
        }
    }
}
