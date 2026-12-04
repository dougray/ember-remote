package org.embertv.adb;

import java.io.ByteArrayOutputStream;
import java.io.Closeable;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.nio.charset.StandardCharsets;

/**
 * A minimal ADB client. It does the RSA handshake (the TV asks once to
 * Allow this key, shown under keyName) and runs shell commands. Used by
 * Ember Relay and Ember Link.
 */
public final class AdbClient implements Closeable {
    public enum State { CONNECTED, NEEDS_ALLOW }

    private final String keyName;
    private static final int VERSION = 0x01000001, MAX_DATA = 256 * 1024;

    private final String host;
    private final int port, timeoutMs;
    private final AdbKey key;
    private Socket socket;
    private InputStream in;
    private OutputStream out;
    private int nextLocalId = 1;

    public AdbClient(String host, int port, AdbKey key, int timeoutMs, String keyName) {
        this.keyName = keyName;
        this.host = host;
        this.port = port;
        this.key = key;
        this.timeoutMs = timeoutMs;
    }

    /** allowWaitMs: how long to wait for someone to tap Allow on a new key. */
    public State connect(int allowWaitMs) throws IOException {
        socket = new Socket();
        socket.connect(new InetSocketAddress(host, port), timeoutMs);
        socket.setSoTimeout(timeoutMs);
        in = socket.getInputStream();
        out = socket.getOutputStream();
        send(AdbMessage.CNXN, VERSION, MAX_DATA, "host::\0".getBytes(StandardCharsets.US_ASCII));
        boolean signed = false;
        while (true) {
            AdbMessage m = expectMessage();
            if (m.command == AdbMessage.CNXN) return State.CONNECTED;
            if (m.command != AdbMessage.AUTH || m.arg0 != AdbMessage.AUTH_TOKEN) continue;
            if (!signed) {
                send(AdbMessage.AUTH, AdbMessage.AUTH_SIGNATURE, 0, key.sign(m.payload));
                signed = true;
                continue;
            }
            // The TV doesn't know this key yet: offer it and wait for Allow.
            send(AdbMessage.AUTH, AdbMessage.AUTH_RSAPUBLICKEY, 0, key.androidPublicKey(keyName));
            socket.setSoTimeout(allowWaitMs);
            try {
                while (true) {
                    AdbMessage r = expectMessage();
                    if (r.command == AdbMessage.CNXN) {
                        socket.setSoTimeout(timeoutMs);
                        return State.CONNECTED;
                    }
                }
            } catch (SocketTimeoutException e) {
                return State.NEEDS_ALLOW;
            }
        }
    }

    /** Runs one command and returns everything it printed. */
    public String shell(String command) throws IOException {
        int local = nextLocalId++;
        send(AdbMessage.OPEN, local, 0, ("shell:" + command + "\0").getBytes(StandardCharsets.UTF_8));
        ByteArrayOutputStream body = new ByteArrayOutputStream();
        int remote = 0;
        while (true) {
            AdbMessage m = expectMessage();
            if (m.arg1 != local) continue;  // another stream's leftovers
            if (m.command == AdbMessage.OKAY) {
                remote = m.arg0;
            } else if (m.command == AdbMessage.WRTE) {
                remote = m.arg0;
                body.write(m.payload);
                send(AdbMessage.OKAY, local, remote, new byte[0]);
            } else if (m.command == AdbMessage.CLSE) {
                if (remote != 0) send(AdbMessage.CLSE, local, remote, new byte[0]);
                return body.toString("UTF-8");
            }
        }
    }

    /**
     * Opens a stream Ember writes into, such as "exec:cat > /dev/input/event4".
     * Each write is one WRTE and waits for the TV's OKAY, so writes never
     * outrun the TV. Not thread-safe: callers keep all use of one client on
     * one thread.
     */
    public OutputStream openWriteStream(String service) throws IOException {
        int local = nextLocalId++;
        send(AdbMessage.OPEN, local, 0, (service + "\0").getBytes(StandardCharsets.UTF_8));
        int remote = awaitOkay(local);
        return new OutputStream() {
            private boolean closed;

            @Override public void write(int b) throws IOException {
                write(new byte[] {(byte) b}, 0, 1);
            }

            @Override public void write(byte[] b, int off, int len) throws IOException {
                if (closed) throw new IOException("stream closed");
                send(AdbMessage.WRTE, local, remote, java.util.Arrays.copyOfRange(b, off, off + len));
                try {
                    awaitOkay(local);
                } catch (IOException e) {
                    closed = true;
                    throw e;
                }
            }

            @Override public void close() throws IOException {
                if (closed) return;
                closed = true;
                send(AdbMessage.CLSE, local, remote, new byte[0]);
            }
        };
    }

    /** Waits for OKAY on this stream and returns the TV's stream id. */
    private int awaitOkay(int local) throws IOException {
        while (true) {
            AdbMessage m = expectMessage();
            if (m.arg1 != local) continue;  // another stream's leftovers
            if (m.command == AdbMessage.OKAY) return m.arg0;
            if (m.command == AdbMessage.CLSE) throw new IOException("the TV closed the stream");
        }
    }

    private AdbMessage expectMessage() throws IOException {
        AdbMessage m = AdbMessage.read(in);
        if (m == null) throw new IOException("the TV's ADB closed the connection");
        return m;
    }

    private void send(int command, int arg0, int arg1, byte[] payload) throws IOException {
        out.write(new AdbMessage(command, arg0, arg1, payload).encode());
        out.flush();
    }

    @Override public void close() throws IOException {
        if (socket != null) socket.close();
    }
}
