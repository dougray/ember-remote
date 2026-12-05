package org.embertv.relay;

import java.io.Closeable;
import java.io.IOException;
import java.io.OutputStream;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.logging.Level;
import java.util.logging.Logger;
import org.embertv.adb.AdbClient;
import org.embertv.adb.AdbKey;

/**
 * One TV's ADB connection. Everything for this TV runs on one thread, so
 * presses go out in order and ADB frames never interleave. Keys use the
 * fastest path Ember's Mac app uses: a stream open on the TV's virtual
 * keyboard, falling back to `input keyevent`.
 */
public final class TvLink implements TvControl, Closeable {
    static final String KEY_NAME = "ember-relay";
    static final String INPUT_DEVICES = "getevent -pl 2>/dev/null | grep -E '^add device|name:'; true";
    static final String HOME_JSON = "/storage/emulated/0/Android/data/org.embertv.home/files/home.json";
    static final String KEYBOARD = "amzkeyboard";
    private static final int READ_TIMEOUT_MS = 1_500, SEND_WAIT_MS = 4_000, QUICK_ALLOW_MS = 500;
    private static final Logger LOG = Logger.getLogger(TvLink.class.getName());

    private final Tv tv;
    private final AdbKey key;
    private final int port;
    private final ExecutorService thread;
    private final int sendWaitMs;

    // Touched only on `thread`.
    private AdbClient adb;
    private OutputStream keys;
    private int eventSize;

    private volatile boolean reachable;
    private volatile List<App> apps = List.of();

    public TvLink(Tv tv, AdbKey key, int port) { this(tv, key, port, SEND_WAIT_MS); }

    /** sendWaitMs: how long a caller waits for its command before giving up. */
    TvLink(Tv tv, AdbKey key, int port, int sendWaitMs) {
        this.sendWaitMs = sendWaitMs;
        this.tv = tv;
        this.key = key;
        this.port = port;
        this.thread = Executors.newSingleThreadExecutor(r -> {
            Thread t = new Thread(r, "tv-" + tv.id());
            t.setDaemon(true);
            return t;
        });
    }

    @Override public void send(Command c, String pkg) throws UnreachableException {
        if (c == Command.OPEN_APP && (pkg == null || !pkg.matches("[A-Za-z0-9_.]+"))) {
            throw new IllegalArgumentException("not a package name");
        }
        // A press still queued when its caller gives up is dropped, never sent late:
        // the watch already said "Can't reach", so a late volume step or power toggle would surprise.
        long deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(sendWaitMs);
        await(thread.submit(() -> {
            if (System.nanoTime() < deadline) execute(c, pkg);
            return null;
        }));
    }

    @Override public boolean reachable() { return reachable; }

    @Override public List<App> apps() { return apps; }

    /** Re-reads the TV's tiles from Ember Home. Keeps the old list if the file is missing or broken. */
    public void refreshApps() {
        try {
            await(thread.submit(() -> {
                ensureConnected();
                HomeApps.parse(adb.shell("cat " + HOME_JSON)).ifPresent(a -> apps = a);
                return null;
            }));
        } catch (UnreachableException e) {
            LOG.fine(() -> tv.id() + ": apps not refreshed, TV unreachable");
        }
    }

    /**
     * Checks the connection and replaces it if it went stale (the TV slept
     * or rebooted), so the next press doesn't pay for reconnecting. Run
     * every 20 seconds by Links. Never throws; updates reachable().
     */
    public void keepAlive() {
        try {
            await(thread.submit(() -> {
                boolean fresh = ensureConnected();
                try {
                    adb.shell("echo");
                } catch (IOException e) {
                    drop();
                    if (fresh) throw e;
                    ensureConnected();
                    adb.shell("echo");
                }
                reachable = true;
                return null;
            }));
        } catch (UnreachableException e) {
            LOG.fine(() -> tv.id() + ": keep-alive found the TV unreachable");
        }
    }

    /** Connects, waiting up to a minute for someone to tap Allow on the TV. Runs in the background. */
    public void connectAllowingPrompt() {
        thread.submit(() -> {
            drop();
            try {
                AdbClient c = new AdbClient(tv.address(), port, key, READ_TIMEOUT_MS, KEY_NAME);
                if (c.connect(60_000) != AdbClient.State.CONNECTED) {
                    c.close();
                    reachable = false;
                    return;
                }
                adb = c;
                setUpKeys();
                reachable = true;
                HomeApps.parse(adb.shell("cat " + HOME_JSON)).ifPresent(a -> apps = a);
            } catch (IOException e) {
                drop();
                reachable = false;
            }
        });
    }

    private void await(Future<?> f) throws UnreachableException {
        try {
            f.get(sendWaitMs, TimeUnit.MILLISECONDS);
        } catch (TimeoutException e) {
            f.cancel(false);
            reachable = false;
            throw new UnreachableException("timed out", e);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new UnreachableException("interrupted", e);
        } catch (ExecutionException e) {
            if (e.getCause() instanceof IllegalArgumentException iae) throw iae;
            reachable = false;
            throw new UnreachableException("TV didn't answer", e.getCause());
        }
    }

    /** Runs a command; a connection that went stale since last time is replaced once. */
    private void execute(Command c, String pkg) throws IOException {
        boolean fresh = ensureConnected();
        try {
            perform(c, pkg);
        } catch (IOException e) {
            drop();
            if (fresh) throw e;
            ensureConnected();
            perform(c, pkg);
        }
        reachable = true;
    }

    private void perform(Command c, String pkg) throws IOException {
        switch (c) {
            // Sleep when awake, Wake otherwise: the toggle didn't reliably turn the TV back on.
            case POWER -> adb.shell("input keyevent "
                    + (adb.shell("dumpsys power | grep -m1 mWakefulness").contains("=Awake") ? 223 : 224));
            case OPEN_APP -> openApp(pkg);
            default -> {
                if (keys != null) {
                    keys.write(Keys.press(Keys.linux(c), eventSize));
                } else {
                    adb.shell("input keyevent " + Keys.android(c));
                }
            }
        }
    }

    private void openApp(String pkg) throws IOException {
        for (String category : new String[] {"LEANBACK_LAUNCHER", "LAUNCHER"}) {
            String out = adb.shell("cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category."
                    + category + " " + pkg);
            Optional<String> component = out.lines().map(String::trim).reduce((a, b) -> b)
                    .filter(last -> last.startsWith(pkg + "/") && !last.contains(" "));
            if (component.isPresent()) {
                adb.shell("am start -n " + component.get());
                return;
            }
        }
        LOG.info(() -> tv.id() + ": nothing to launch for " + pkg);
    }

    /** True when this call made a new connection. */
    private boolean ensureConnected() throws IOException {
        if (adb != null) return false;
        AdbClient c = new AdbClient(tv.address(), port, key, READ_TIMEOUT_MS, KEY_NAME);
        try {
            if (c.connect(QUICK_ALLOW_MS) != AdbClient.State.CONNECTED) {
                throw new IOException("the TV hasn't allowed Ember Relay yet");
            }
        } catch (IOException e) {
            c.close();
            throw e;
        }
        adb = c;
        setUpKeys();
        return true;
    }

    /** Opens the fast key stream on Amazon's virtual keyboard, if the TV has one. */
    private void setUpKeys() throws IOException {
        keys = null;
        eventSize = Keys.eventSize(adb.shell("getprop ro.product.cpu.abi").trim());
        String dev = inputDevice(adb.shell(INPUT_DEVICES), KEYBOARD);
        if (dev == null) return;
        try {
            keys = adb.openWriteStream("exec:cat > " + dev);
        } catch (IOException e) {
            LOG.log(Level.FINE, tv.id() + ": no fast key stream", e);
            drop();
            throw e;
        }
    }

    /** From `getevent -pl`: the /dev/input path whose name matches. Same parsing as EmberCore's InputDevices. */
    static String inputDevice(String listing, String name) {
        String path = null;
        for (String line : listing.split("\n")) {
            int at = line.indexOf("/dev/input/");
            if (line.startsWith("add device") && at >= 0) {
                path = line.substring(at).trim();
            } else if (path != null) {
                int open = line.indexOf('"'), close = line.lastIndexOf('"');
                if (open >= 0 && close > open && line.substring(open + 1, close).equals(name)) return path;
            }
        }
        return null;
    }

    private void drop() {
        keys = null;
        if (adb != null) {
            try {
                adb.close();
            } catch (IOException ignored) {
            }
            adb = null;
        }
    }

    @Override public void close() {
        thread.submit(this::drop);
        thread.shutdown();
    }
}
