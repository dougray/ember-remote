package org.embertv.relay;

import com.sun.net.httpserver.HttpsConfigurator;
import com.sun.net.httpserver.HttpsServer;
import java.io.Closeable;
import java.io.IOException;
import java.io.InputStream;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.PosixFilePermissions;
import java.security.KeyStore;
import java.security.SecureRandom;
import java.time.Clock;
import java.util.HexFormat;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.logging.Logger;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import org.embertv.adb.AdbKey;

/**
 * Starts Ember Relay. Everything it keeps lives in the data directory
 * (/data in the container): the TLS keystore and its password, the ADB key,
 * relay.json, and setup.txt (the admin token and certificate fingerprint,
 * shown once for the Mac's Relay screen).
 */
public final class Main {
    static final int DEFAULT_PORT = 47810;
    private static final Logger LOG = Logger.getLogger(Main.class.getName());

    /** A running relay. */
    public static final class Relay implements Closeable {
        private final HttpsServer server;
        private final Links links;
        private final ExecutorService pool;
        private final String fingerprint;

        Relay(HttpsServer server, Links links, ExecutorService pool, String fingerprint) {
            this.server = server;
            this.links = links;
            this.pool = pool;
            this.fingerprint = fingerprint;
        }

        public String fingerprint() { return fingerprint; }

        public int port() { return server.getAddress().getPort(); }

        @Override public void close() {
            server.stop(0);
            pool.shutdownNow();
            links.close();
        }
    }

    public static void main(String[] args) throws Exception {
        Path data = Path.of(System.getenv().getOrDefault("EMBER_RELAY_DATA", "/data"));
        int port = Integer.parseInt(System.getenv().getOrDefault("EMBER_RELAY_PORT", String.valueOf(DEFAULT_PORT)));
        Relay r = start(data, port);
        LOG.info("Ember Relay listening on port " + r.port());
    }

    public static Relay start(Path data, int port) throws Exception {
        Files.createDirectories(data);
        char[] password = keystorePassword(data);
        Path p12 = data.resolve("relay.p12");
        if (!Files.exists(p12)) makeKeystore(p12, password);
        KeyStore ks = KeyStore.getInstance("PKCS12");
        try (InputStream in = Files.newInputStream(p12)) {
            ks.load(in, password);
        }
        String fingerprint = HexFormat.of().formatHex(
                Tokens.sha256Bytes(ks.getCertificate("relay").getEncoded()));

        Store store = Store.open(data.resolve("relay.json"));
        if (store.adminTokenHash() == null) {
            String admin = Tokens.newToken();
            store.setAdminTokenHash(Tokens.hash(admin));
            writePrivate(data.resolve("setup.txt"),
                    "admin-token=" + admin + "\nfingerprint=" + fingerprint + "\n");
        }

        AdbKey key = AdbKey.loadOrCreate(data.toFile());
        Links links = new Links(store, key);
        links.startRefreshing();
        Pairing pairing = new Pairing(store, Clock.systemUTC(), fingerprint);

        KeyManagerFactory kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        kmf.init(ks, password);
        SSLContext tls = SSLContext.getInstance("TLSv1.3");
        tls.init(kmf.getKeyManagers(), null, new SecureRandom());
        HttpsServer server = HttpsServer.create(new InetSocketAddress(port), 0);
        server.setHttpsConfigurator(new HttpsConfigurator(tls));
        ExecutorService pool = Executors.newFixedThreadPool(8);
        server.setExecutor(pool);
        Api.attach(server, store, links, pairing);
        server.start();
        return new Relay(server, links, pool, fingerprint);
    }

    /** A random keystore password, made once and kept beside the keystore (mode 600). */
    private static char[] keystorePassword(Path data) throws IOException {
        Path f = data.resolve(".kspass");
        if (!Files.exists(f)) writePrivate(f, Tokens.newToken());
        return Files.readString(f, StandardCharsets.UTF_8).trim().toCharArray();
    }

    /** A self-signed EC certificate, ten years. Watches pin its fingerprint at pairing. */
    private static void makeKeystore(Path p12, char[] password) throws IOException, InterruptedException {
        Path keytool = Path.of(System.getProperty("java.home"), "bin", "keytool");
        ProcessBuilder p = new ProcessBuilder(List.of(keytool.toString(),
                "-genkeypair", "-alias", "relay", "-keyalg", "EC", "-groupname", "secp256r1",
                "-validity", "3650", "-dname", "CN=ember-relay",
                "-ext", "san=dns:ember-relay.home.arpa",
                "-keystore", p12.toString(), "-storetype", "PKCS12",
                "-storepass:env", "EMBER_KS_PASS"))
                .redirectErrorStream(true);
        p.environment().put("EMBER_KS_PASS", new String(password));
        Process run = p.start();
        String out = new String(run.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
        if (run.waitFor() != 0) throw new IOException("keytool failed: " + out.strip());
        Files.setPosixFilePermissions(p12, PosixFilePermissions.fromString("rw-------"));
    }

    private static void writePrivate(Path f, String text) throws IOException {
        Files.deleteIfExists(f);
        Files.createFile(f, PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rw-------")));
        Files.writeString(f, text, StandardCharsets.UTF_8, StandardOpenOption.TRUNCATE_EXISTING);
    }
}
