package org.embertv.relay;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import com.google.gson.Gson;
import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.sun.net.httpserver.HttpServer;
import java.net.InetSocketAddress;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Files;
import java.time.Clock;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.logging.Handler;
import java.util.logging.Level;
import java.util.logging.LogRecord;
import java.util.logging.Logger;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;

public class ApiTest {
    static final String NONCE = "00112233445566778899aabbccddeeff";
    static final String FP = "ab".repeat(32);
    static final String ADMIN = "admin-token-for-tests";
    static final Gson GSON = new Gson();

    /** A TV that records what it was asked to do. */
    static final class FakeTv implements TvControl {
        final List<String> sent = new ArrayList<>();
        boolean down;
        List<App> apps = List.of(new App("Plex", "com.plexapp.android"));

        @Override public void send(Command c, String pkg) throws UnreachableException {
            if (down) throw new UnreachableException("off", null);
            sent.add(c + (pkg == null ? "" : ":" + pkg));
        }
        @Override public boolean reachable() { return !down; }
        @Override public List<App> apps() { return apps; }
    }

    static final class FakeTvs implements TvControls {
        final Map<String, FakeTv> tvs = new HashMap<>();
        final List<String> prepared = new ArrayList<>();
        @Override public Optional<TvControl> get(String id) { return Optional.ofNullable(tvs.get(id)); }
        @Override public void prepare(String id) { prepared.add(id); }
    }

    Store store;
    FakeTvs tvs;
    Pairing pairing;
    HttpServer server;
    HttpClient http = HttpClient.newHttpClient();
    Tv living, bedroom;

    @Before public void setUp() throws Exception {
        store = Store.open(Files.createTempDirectory("api").resolve("relay.json"));
        store.setAdminTokenHash(Tokens.hash(ADMIN));
        living = store.addTv("Living room", "192.0.2.10", "red");
        bedroom = store.addTv("Bedroom", "192.0.2.11", "red");
        tvs = new FakeTvs();
        tvs.tvs.put(living.id(), new FakeTv());
        tvs.tvs.put(bedroom.id(), new FakeTv());
        pairing = new Pairing(store, Clock.systemUTC(), FP);
        server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        Api.attach(server, store, tvs, pairing);
        server.start();
    }

    @After public void tearDown() { server.stop(0); }

    HttpResponse<String> call(String method, String path, String bearer, Object body) throws Exception {
        HttpRequest.Builder b = HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + server.getAddress().getPort() + path))
                .method(method, body == null ? HttpRequest.BodyPublishers.noBody()
                        : HttpRequest.BodyPublishers.ofString(GSON.toJson(body)));
        if (bearer != null) b.header("Authorization", "Bearer " + bearer);
        if (body != null) b.header("Content-Type", "application/json");
        return http.send(b.build(), HttpResponse.BodyHandlers.ofString());
    }

    static JsonObject json(HttpResponse<String> r) { return JsonParser.parseString(r.body()).getAsJsonObject(); }

    /** Pairs a watch for the given TVs through the real routes; returns its token. */
    String pairWatch(List<String> tvIds) throws Exception {
        HttpResponse<String> opened = call("POST", "/admin/pairings", ADMIN, Map.of("watchName", "Owner watch", "tvIds", tvIds));
        assertEquals(200, opened.statusCode());
        String code = json(opened).get("code").getAsString();
        HttpResponse<String> offered = call("POST", "/pair", null, Map.of("nonce", NONCE, "request", Pairing.request(code, NONCE, FP)));
        assertEquals(200, offered.statusCode());
        JsonObject o = json(offered);
        String token = o.get("token").getAsString();
        assertEquals(Pairing.mac(code, NONCE, FP, token), o.get("mac").getAsString());
        assertEquals(FP, o.get("fingerprint").getAsString());
        HttpResponse<String> confirmed = call("POST", "/pair/confirm", null,
                Map.of("pairingId", o.get("pairingId").getAsString(), "proof", Pairing.proof(code, token)));
        assertEquals(200, confirmed.statusCode());
        return token;
    }

    @Test public void pairFlowEndToEnd() throws Exception {
        String token = pairWatch(List.of(living.id()));
        HttpResponse<String> r = call("GET", "/tvs", token, null);
        assertEquals(200, r.statusCode());
        JsonArray list = JsonParser.parseString(r.body()).getAsJsonArray();
        assertEquals(1, list.size());
        assertEquals("Living room", list.get(0).getAsJsonObject().get("name").getAsString());
    }

    /** The offer reveals nothing about the house; the TV list comes only after the proof. */
    @Test public void confirmListsTheWatchsTvs() throws Exception {
        String code = json(call("POST", "/admin/pairings", ADMIN, Map.of("watchName", "W", "tvIds", List.of(living.id())))).get("code").getAsString();
        JsonObject o = json(call("POST", "/pair", null, Map.of("nonce", NONCE, "request", Pairing.request(code, NONCE, FP))));
        assertFalse(o.has("tvs"));
        JsonObject c = json(call("POST", "/pair/confirm", null,
                Map.of("pairingId", o.get("pairingId").getAsString(), "proof", Pairing.proof(code, o.get("token").getAsString()))));
        JsonObject tv = c.getAsJsonArray("tvs").get(0).getAsJsonObject();
        assertEquals(living.id(), tv.get("id").getAsString());
        assertEquals("Living room", tv.get("name").getAsString());
        assertFalse(tv.has("address"));
    }

    @Test public void pairWithoutOpenCodeIsBadCode() throws Exception {
        HttpResponse<String> r = call("POST", "/pair", null, Map.of("nonce", NONCE, "request", "00".repeat(32)));
        assertEquals(403, r.statusCode());
        assertEquals("That code didn't work. Check it and try again.", json(r).get("message").getAsString());
    }

    @Test public void helloAnswersSoTheWatchCanSeeTheCertificate() throws Exception {
        assertEquals(204, call("GET", "/pair/hello", null, null).statusCode());
    }

    @Test public void wrongProofIs403ThenDead() throws Exception {
        String code = json(call("POST", "/admin/pairings", ADMIN, Map.of("watchName", "W", "tvIds", List.of(living.id())))).get("code").getAsString();
        JsonObject o = json(call("POST", "/pair", null, Map.of("nonce", NONCE, "request", Pairing.request(code, NONCE, FP))));
        Map<String, String> bad = Map.of("pairingId", o.get("pairingId").getAsString(), "proof", "00".repeat(32));
        for (int i = 0; i < 4; i++) assertEquals(403, call("POST", "/pair/confirm", null, bad).statusCode());   // 4 + 1 = MAX_WRONG
        assertEquals(410, call("POST", "/pair/confirm", null, bad).statusCode());
    }

    @Test public void removedWatchIs401() throws Exception {
        String token = pairWatch(List.of(living.id()));
        String id = store.watchForToken(token).orElseThrow().id();
        assertEquals(204, call("DELETE", "/admin/watches/" + id, ADMIN, null).statusCode());
        assertEquals(401, call("GET", "/tvs", token, null).statusCode());
        assertEquals(401, call("POST", "/tvs/" + living.id() + "/command", token, Map.of("command", "up")).statusCode());
        assertEquals(List.of(), tvs.tvs.get(living.id()).sent);
    }

    @Test public void otherTvIs403() throws Exception {
        String token = pairWatch(List.of(living.id()));
        HttpResponse<String> r = call("POST", "/tvs/" + bedroom.id() + "/command", token, Map.of("command", "up"));
        assertEquals(403, r.statusCode());
        assertEquals(List.of(), tvs.tvs.get(bedroom.id()).sent);
        assertEquals(403, call("POST", "/tvs/nope/command", token, Map.of("command", "up")).statusCode());
    }

    @Test public void commandReachesTv() throws Exception {
        String token = pairWatch(List.of(living.id()));
        assertEquals(204, call("POST", "/tvs/" + living.id() + "/command", token, Map.of("command", "volume_up")).statusCode());
        assertEquals(204, call("POST", "/tvs/" + living.id() + "/command", token,
                Map.of("command", "open_app", "package", "com.plexapp.android")).statusCode());
        assertEquals(List.of("VOLUME_UP", "OPEN_APP:com.plexapp.android"), tvs.tvs.get(living.id()).sent);
    }

    @Test public void unlistedPackageIs403() throws Exception {
        String token = pairWatch(List.of(living.id()));
        HttpResponse<String> r = call("POST", "/tvs/" + living.id() + "/command", token,
                Map.of("command", "open_app", "package", "com.example.other"));
        assertEquals(403, r.statusCode());
        assertEquals(List.of(), tvs.tvs.get(living.id()).sent);
    }

    @Test public void unknownCommandIs400() throws Exception {
        String token = pairWatch(List.of(living.id()));
        assertEquals(400, call("POST", "/tvs/" + living.id() + "/command", token, Map.of("command", "reboot")).statusCode());
        assertEquals(400, call("POST", "/tvs/" + living.id() + "/command", token, null).statusCode());
    }

    @Test public void unreachableIs503WithPlainCopy() throws Exception {
        String token = pairWatch(List.of(living.id()));
        tvs.tvs.get(living.id()).down = true;
        HttpResponse<String> r = call("POST", "/tvs/" + living.id() + "/command", token, Map.of("command", "up"));
        assertEquals(503, r.statusCode());
        assertEquals("{\"message\":\"Can't reach Living room. Is it on?\"}", r.body());
    }

    @Test public void adminRoutesNeedAdminToken() throws Exception {
        String token = pairWatch(List.of(living.id()));
        assertEquals(401, call("GET", "/admin/tvs", token, null).statusCode());
        assertEquals(401, call("GET", "/admin/tvs", null, null).statusCode());
        assertEquals(401, call("POST", "/admin/pairings", "wrong", Map.of("watchName", "W", "tvIds", List.of())).statusCode());
        assertEquals(200, call("GET", "/admin/tvs", ADMIN, null).statusCode());
    }

    @Test public void tvsListsOnlyAllowedTvsWithReachable() throws Exception {
        String token = pairWatch(List.of(bedroom.id()));
        tvs.tvs.get(bedroom.id()).down = true;
        JsonArray list = JsonParser.parseString(call("GET", "/tvs", token, null).body()).getAsJsonArray();
        assertEquals(1, list.size());
        JsonObject tv = list.get(0).getAsJsonObject();
        assertEquals(bedroom.id(), tv.get("id").getAsString());
        assertEquals("red", tv.get("accent").getAsString());
        assertFalse(tv.get("reachable").getAsBoolean());
        assertEquals("com.plexapp.android", tv.getAsJsonArray("apps").get(0).getAsJsonObject().get("package").getAsString());
        assertFalse(tv.has("address"));
    }

    @Test public void addTvStoresAndPrepares() throws Exception {
        HttpResponse<String> r = call("POST", "/admin/tvs", ADMIN, Map.of("name", "Den", "address", "192.0.2.12", "accent", "blue"));
        assertEquals(200, r.statusCode());
        String id = json(r).get("id").getAsString();
        assertEquals("Den", store.tv(id).orElseThrow().name());
        assertEquals(List.of(id), tvs.prepared);
        assertEquals(400, call("POST", "/admin/tvs", ADMIN, Map.of("name", "X", "address", "a b;c", "accent", "red")).statusCode());
        assertEquals(400, call("POST", "/admin/tvs", ADMIN, Map.of("name", "X", "address", "192.0.2.13", "accent", "green")).statusCode());
    }

    @Test public void pairingNeedsKnownTvs() throws Exception {
        assertEquals(400, call("POST", "/admin/pairings", ADMIN, Map.of("watchName", "W", "tvIds", List.of("nope"))).statusCode());
        assertEquals(400, call("POST", "/admin/pairings", ADMIN, Map.of("watchName", "W", "tvIds", List.of())).statusCode());
    }

    @Test public void logsNeverContainSecrets() throws Exception {
        List<String> lines = new java.util.concurrent.CopyOnWriteArrayList<>();
        Handler h = new Handler() {
            @Override public void publish(LogRecord r) {
                lines.add(String.valueOf(r.getMessage()) + " " + java.util.Arrays.toString(r.getParameters()));
            }
            @Override public void flush() {}
            @Override public void close() {}
        };
        Logger root = Logger.getLogger("");
        Level before = root.getLevel();
        root.setLevel(Level.ALL);
        root.addHandler(h);
        Logger.getLogger("org.embertv").setLevel(Level.ALL);
        try {
            HttpResponse<String> opened = call("POST", "/admin/pairings", ADMIN, Map.of("watchName", "W", "tvIds", List.of(living.id())));
            String code = json(opened).get("code").getAsString();
            String request = Pairing.request(code, NONCE, FP);
            JsonObject o = json(call("POST", "/pair", null, Map.of("nonce", NONCE, "request", request)));
            String token = o.get("token").getAsString();
            String proof = Pairing.proof(code, token);
            call("POST", "/pair/confirm", null, Map.of("pairingId", o.get("pairingId").getAsString(), "proof", proof));
            call("GET", "/tvs", token, null);
            String all = String.join("\n", lines);
            assertTrue("expected request logging", all.contains("/pair"));
            for (String secret : List.of(code, token, proof, request, ADMIN)) assertFalse(secret, all.contains(secret));
        } finally {
            root.removeHandler(h);
            root.setLevel(before);
        }
    }
}
