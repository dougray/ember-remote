package org.embertv.relay;

import com.google.gson.Gson;
import com.google.gson.GsonBuilder;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.Optional;

/**
 * The relay's saved data: TVs, paired watches and the admin token's hash, in
 * one JSON file. Every change is written to a temporary file and moved into
 * place, so a crash never leaves half a file.
 */
public final class Store {
    private static final Gson GSON = new GsonBuilder().setPrettyPrinting().create();
    private static final SecureRandom RANDOM = new SecureRandom();

    private static final class Data {
        String adminTokenHash;
        List<Tv> tvs = new ArrayList<>();
        List<Watch> watches = new ArrayList<>();
    }

    private final Path file;
    private Data data;

    private Store(Path file, Data data) {
        this.file = file;
        this.data = data;
    }

    public static Store open(Path file) throws IOException {
        Data d = Files.exists(file)
                ? GSON.fromJson(Files.readString(file, StandardCharsets.UTF_8), Data.class)
                : new Data();
        if (d == null) d = new Data();
        if (d.tvs == null) d.tvs = new ArrayList<>();
        if (d.watches == null) d.watches = new ArrayList<>();
        return new Store(file, d);
    }

    public Path file() { return file; }

    public synchronized List<Tv> tvs() { return List.copyOf(data.tvs); }

    public synchronized Optional<Tv> tv(String id) {
        return data.tvs.stream().filter(t -> t.id().equals(id)).findFirst();
    }

    public synchronized Tv addTv(String name, String address, String accent) {
        Tv tv = new Tv(newId(), name, address, accent);
        data.tvs.add(tv);
        save();
        return tv;
    }

    public synchronized void removeTv(String id) {
        data.tvs.removeIf(t -> t.id().equals(id));
        List<Watch> kept = new ArrayList<>();
        for (Watch w : data.watches) {
            List<String> ids = new ArrayList<>(w.tvIds());
            ids.remove(id);
            kept.add(new Watch(w.id(), w.name(), w.tokenHash(), List.copyOf(ids), w.pairedAt()));
        }
        data.watches = kept;
        save();
    }

    public synchronized List<Watch> watches() { return List.copyOf(data.watches); }

    public synchronized Watch addWatch(String name, String tokenHash, List<String> tvIds) {
        Watch w = new Watch(newId(), name, tokenHash, List.copyOf(tvIds), System.currentTimeMillis());
        data.watches.add(w);
        save();
        return w;
    }

    public synchronized Optional<Watch> watchForToken(String token) {
        if (token == null || token.isEmpty()) return Optional.empty();
        return data.watches.stream().filter(w -> Tokens.matches(token, w.tokenHash())).findFirst();
    }

    public synchronized void removeWatch(String id) {
        data.watches.removeIf(w -> w.id().equals(id));
        save();
    }

    public synchronized String adminTokenHash() { return data.adminTokenHash; }

    public synchronized void setAdminTokenHash(String hash) {
        data.adminTokenHash = hash;
        save();
    }

    private String newId() {
        byte[] b = new byte[4];
        String id;
        do {
            RANDOM.nextBytes(b);
            id = HexFormat.of().formatHex(b);
        } while (taken(id));
        return id;
    }

    private boolean taken(String id) {
        return data.tvs.stream().anyMatch(t -> t.id().equals(id))
                || data.watches.stream().anyMatch(w -> w.id().equals(id));
    }

    private void save() {
        try {
            Path tmp = file.resolveSibling(file.getFileName() + ".tmp");
            Files.deleteIfExists(tmp);
            Files.createFile(tmp, java.nio.file.attribute.PosixFilePermissions.asFileAttribute(
                    java.nio.file.attribute.PosixFilePermissions.fromString("rw-------")));
            Files.writeString(tmp, GSON.toJson(data), StandardCharsets.UTF_8);
            Files.move(tmp, file, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
        } catch (IOException e) {
            throw new UncheckedIOException(e);
        }
    }
}
