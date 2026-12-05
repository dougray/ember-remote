package org.embertv.adb;

import java.io.InputStream;
import java.io.OutputStream;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.interfaces.RSAPublicKey;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicInteger;
import javax.crypto.Cipher;

/**
 * A tiny adbd for tests: real framing, real signature checks, scripted shell
 * output, exec: streams the client writes into, and several connections in
 * a row (so tests can drop one and watch the client reconnect).
 */
public final class FakeAdbd implements AutoCloseable {
    final ServerSocket server;
    public volatile RSAPublicKey trusted;      // a key adbd already knows
    public volatile boolean userAllows;        // tap "Allow" when a new key is offered
    public volatile long allowDelayMs = 200;
    public final Map<String, String> shell = new ConcurrentHashMap<>();
    public volatile String publicKeyOffered;
    public volatile String lastShell;
    /** Every service opened, in order ("shell:...", "exec:..."). */
    public final List<String> opened = new CopyOnWriteArrayList<>();
    /** Payloads written into exec: streams, in order. */
    public final List<byte[]> streamWrites = new CopyOnWriteArrayList<>();
    public volatile boolean streamClosed;
    /** Accept and immediately close this many connections (a TV that's off). */
    public final AtomicInteger refuseNext = new AtomicInteger();
    /** Close the connection after this many stream writes in total (-1: never). */
    public volatile int dropAfterWrites = -1;
    public final AtomicInteger sessions = new AtomicInteger();
    private final List<Socket> live = new CopyOnWriteArrayList<>();

    /** Closes every open connection, as a TV going to sleep would. */
    public void dropAll() {
        for (Socket s : live) {
            try { s.close(); } catch (Exception ignored) { }
        }
        live.clear();
    }
    /** Hold the next stream write's OKAY this long (a TV that's slow to answer). */
    public volatile long slowNextOkayMs;

    public FakeAdbd() throws Exception { this(0); }

    /** On a fixed port, for a hand-run fake TV (see DevFakeTv). */
    public FakeAdbd(int port) throws Exception {
        server = new ServerSocket(port);
        Thread t = new Thread(this::acceptLoop, "FakeAdbd");
        t.setDaemon(true);
        t.start();
    }

    public int port() { return server.getLocalPort(); }

    public void trust(AdbKey key) { trusted = key.publicKey(); }

    private void acceptLoop() {
        while (!server.isClosed()) {
            try {
                Socket s = server.accept();
                if (refuseNext.getAndUpdate(n -> Math.max(0, n - 1)) > 0) {
                    s.close();
                    continue;
                }
                sessions.incrementAndGet();
                live.add(s);
                Thread t = new Thread(() -> serve(s), "FakeAdbd-session");
                t.setDaemon(true);
                t.start();
            } catch (Exception e) {
                return;
            }
        }
    }

    private void serve(Socket socket) {
        try (Socket s = socket) {
            InputStream in = s.getInputStream();
            OutputStream out = s.getOutputStream();
            AdbMessage m = AdbMessage.read(in);
            if (m == null || m.command != AdbMessage.CNXN) return;
            byte[] token = new byte[20];
            Arrays.fill(token, (byte) 0x5a);
            out.write(new AdbMessage(AdbMessage.AUTH, AdbMessage.AUTH_TOKEN, 0, token).encode());
            while (true) {
                m = AdbMessage.read(in);
                if (m == null) return;
                if (m.command == AdbMessage.AUTH && m.arg0 == AdbMessage.AUTH_SIGNATURE) {
                    if (trusted != null && verifies(trusted, token, m.payload)) { connected(out); break; }
                    out.write(new AdbMessage(AdbMessage.AUTH, AdbMessage.AUTH_TOKEN, 0, token).encode());
                } else if (m.command == AdbMessage.AUTH && m.arg0 == AdbMessage.AUTH_RSAPUBLICKEY) {
                    publicKeyOffered = new String(m.payload, StandardCharsets.US_ASCII);
                    if (!userAllows) { Thread.sleep(60_000); return; }
                    Thread.sleep(allowDelayMs);
                    connected(out);
                    break;
                }
            }
            int remote = 100;
            while ((m = AdbMessage.read(in)) != null) {
                if (m.command != AdbMessage.OPEN) continue;
                String svc = new String(m.payload, StandardCharsets.UTF_8).replace("\0", "");
                lastShell = svc;
                opened.add(svc);
                int local = m.arg0;
                out.write(new AdbMessage(AdbMessage.OKAY, remote, local, new byte[0]).encode());
                if (svc.startsWith("exec:")) {   // a stream the client writes into
                    int streamRemote = remote++;
                    while ((m = AdbMessage.read(in)) != null) {
                        if (m.command == AdbMessage.WRTE && m.arg1 == streamRemote) {
                            streamWrites.add(m.payload);
                            if (dropAfterWrites >= 0 && streamWrites.size() >= dropAfterWrites) {
                                dropAfterWrites = -1;
                                return;   // the TV went away mid-stream
                            }
                            long slow = slowNextOkayMs;
                            if (slow > 0) {
                                slowNextOkayMs = 0;
                                Thread.sleep(slow);
                            }
                            out.write(new AdbMessage(AdbMessage.OKAY, streamRemote, local, new byte[0]).encode());
                        } else if (m.command == AdbMessage.CLSE && m.arg1 == streamRemote) {
                            out.write(new AdbMessage(AdbMessage.CLSE, streamRemote, local, new byte[0]).encode());
                            streamClosed = true;
                            break;
                        } else if (m.command == AdbMessage.OPEN) {
                            // A shell opened while the stream stays open: answer it in line.
                            answerShell(in, out, m, remote++);
                        }
                    }
                    if (m == null) return;
                    continue;
                }
                byte[] body = shell.getOrDefault(svc, "").getBytes(StandardCharsets.UTF_8);
                for (int i = 0; i < body.length; i += 3) {   // tiny chunks: the client must reassemble
                    out.write(new AdbMessage(AdbMessage.WRTE, remote, local, Arrays.copyOfRange(body, i, Math.min(body.length, i + 3))).encode());
                    AdbMessage ack = AdbMessage.read(in);
                    if (ack == null || ack.command != AdbMessage.OKAY) return;
                }
                out.write(new AdbMessage(AdbMessage.CLSE, remote, local, new byte[0]).encode());
                remote++;
            }
        } catch (Exception ignored) {
        }
    }

    /** Answers one shell inside an open stream's loop, skipping the client's acks and closes. */
    private void answerShell(InputStream in, OutputStream out, AdbMessage open, int remote) throws Exception {
        String svc = new String(open.payload, StandardCharsets.UTF_8).replace("\0", "");
        lastShell = svc;
        opened.add(svc);
        int local = open.arg0;
        out.write(new AdbMessage(AdbMessage.OKAY, remote, local, new byte[0]).encode());
        byte[] body = shell.getOrDefault(svc, "").getBytes(StandardCharsets.UTF_8);
        if (body.length > 0) {
            out.write(new AdbMessage(AdbMessage.WRTE, remote, local, body).encode());
            AdbMessage ack = AdbMessage.read(in);
            if (ack == null || ack.command != AdbMessage.OKAY) throw new java.io.IOException("no ack");
        }
        out.write(new AdbMessage(AdbMessage.CLSE, remote, local, new byte[0]).encode());
    }

    private static void connected(OutputStream out) throws Exception {
        out.write(new AdbMessage(AdbMessage.CNXN, 0x01000001, 256 * 1024,
                "device::ro.product.name=fake;\0".getBytes(StandardCharsets.US_ASCII)).encode());
    }

    private static boolean verifies(RSAPublicKey k, byte[] token, byte[] sig) {
        try {
            Cipher c = Cipher.getInstance("RSA/ECB/PKCS1Padding");
            c.init(Cipher.DECRYPT_MODE, k);
            byte[] plain = c.doFinal(sig);
            return Arrays.equals(Arrays.copyOfRange(plain, AdbKey.SHA1_DIGEST_INFO.length, plain.length), token);
        } catch (Exception e) {
            return false;
        }
    }

    @Override public void close() throws Exception { server.close(); }
}
