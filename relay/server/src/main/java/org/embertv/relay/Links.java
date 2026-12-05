package org.embertv.relay;

import java.io.Closeable;
import java.util.Map;
import java.util.Optional;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.stream.Collectors;
import org.embertv.adb.AdbKey;

/** The relay's TVs: one TvLink each, made on first use, and an app-list refresh every 10 minutes. */
public final class Links implements TvControls, Closeable {
    static final int ADB_PORT = 5555;

    private final Store store;
    private final AdbKey key;
    private final int port;
    private final Map<String, TvLink> links = new ConcurrentHashMap<>();
    private final ScheduledExecutorService refresher = Executors.newSingleThreadScheduledExecutor(r -> {
        Thread t = new Thread(r, "app-refresh");
        t.setDaemon(true);
        return t;
    });

    public Links(Store store, AdbKey key) { this(store, key, ADB_PORT); }

    Links(Store store, AdbKey key, int port) {
        this.store = store;
        this.key = key;
        this.port = port;
    }

    /** Refreshes every TV's apps now and every 10 minutes, and keeps each
     *  TV's connection fresh every 20 seconds. */
    public void startRefreshing() {
        refresher.scheduleWithFixedDelay(this::refreshAll, 0, 10, TimeUnit.MINUTES);
        refresher.scheduleWithFixedDelay(this::keepAliveAll, 20, 20, TimeUnit.SECONDS);
    }

    void keepAliveAll() {
        for (Tv tv : store.tvs()) link(tv.id()).ifPresent(TvLink::keepAlive);
    }

    void refreshAll() {
        Set<String> ids = store.tvs().stream().map(Tv::id).collect(Collectors.toSet());
        links.keySet().removeIf(id -> {
            if (ids.contains(id)) return false;
            links.get(id).close();
            return true;
        });
        for (String id : ids) link(id).ifPresent(TvLink::refreshApps);
    }

    @Override public Optional<TvControl> get(String tvId) { return link(tvId).map(l -> l); }

    @Override public void prepare(String tvId) { link(tvId).ifPresent(TvLink::connectAllowingPrompt); }

    private Optional<TvLink> link(String tvId) {
        if (tvId == null) return Optional.empty();
        return store.tv(tvId).map(tv -> links.computeIfAbsent(tvId, id -> new TvLink(tv, key, port)));
    }

    /** Forgets a TV's connection, e.g. after it was removed. */
    public void forget(String tvId) {
        TvLink l = links.remove(tvId);
        if (l != null) l.close();
    }

    @Override public void close() {
        refresher.shutdownNow();
        links.values().forEach(TvLink::close);
        links.clear();
    }
}
