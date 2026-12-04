package org.embertv.receiver;

import java.io.BufferedInputStream;
import java.io.DataInputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.SocketTimeoutException;

/**
 * Accepts one Mac at a time. Sends hello first, answers pings, and drops
 * the link when nothing arrives for timeoutMillis, so a Mac that vanished
 * (Wi-Fi off, app quit) puts the TV back on its waiting screen. A client
 * that hasn't said anything since hello (a Mac only resolving the address)
 * gives way to a new one; an active one keeps the slot.
 */
final class Server {
    interface Listener {
        void onConnected(String peer);
        void onMessage(Wire.Message m);
        void onDisconnected(String why);
    }

    private final int requestedPort, timeoutMillis;
    private final byte[] hello;
    private final Listener listener;
    private volatile ServerSocket socket;
    private volatile Socket client;
    private volatile OutputStream out;
    private volatile boolean running;
    /** Whether the current client has sent anything since hello. */
    private volatile boolean clientActive;

    Server(int port, int timeoutMillis, byte[] helloJson, Listener listener) {
        this.requestedPort = port;
        this.timeoutMillis = timeoutMillis;
        this.hello = helloJson;
        this.listener = listener;
    }

    int port() { return socket == null ? -1 : socket.getLocalPort(); }

    void start() {
        try {
            socket = new ServerSocket();
            socket.setReuseAddress(true);
            socket.setReceiveBufferSize(1 << 20);  // before bind, so window scaling applies
            socket.bind(new InetSocketAddress(requestedPort));
        } catch (IOException e) {
            throw new IllegalStateException("can't listen on " + requestedPort, e);
        }
        running = true;
        Thread t = new Thread(this::acceptLoop, "ember-accept");
        t.setDaemon(true);
        t.start();
    }

    void stop() {
        running = false;
        closeQuietly(client);
        try { if (socket != null) socket.close(); } catch (IOException ignored) {}
    }

    /** Sends a message to the connected Mac, if any. */
    void send(int type, long pts, byte[] payload) {
        OutputStream o = out;
        if (o == null) return;
        byte[] bytes = Wire.encode(type, pts, payload);
        synchronized (this) {
            try { o.write(bytes); o.flush(); } catch (IOException ignored) {}
        }
    }

    private void acceptLoop() {
        while (running) {
            Socket s;
            try { s = socket.accept(); } catch (IOException e) { return; }
            synchronized (this) {
                if (client != null && clientActive) {
                    try { s.getOutputStream().write(Wire.encode(Wire.BYE, 0, new byte[0])); } catch (IOException ignored) {}
                    closeQuietly(s);
                    continue;
                }
                if (client != null) closeQuietly(client);  // idle: give way
                client = s;
                clientActive = false;
            }
            Thread t = new Thread(() -> serve(s), "ember-client");
            t.setDaemon(true);
            t.start();
        }
    }

    private void serve(Socket s) {
        String why = "closed";
        try {
            s.setTcpNoDelay(true);
            s.setSoTimeout(timeoutMillis);
            OutputStream o = s.getOutputStream();
            synchronized (this) { if (client == s) out = o; }
            synchronized (this) { o.write(Wire.encode(Wire.HELLO, 0, hello)); o.flush(); }
            listener.onConnected(String.valueOf(s.getRemoteSocketAddress()));
            DataInputStream in = new DataInputStream(new BufferedInputStream(s.getInputStream(), 1 << 16));
            while (running) {
                Wire.Message m = Wire.read(in);
                if (client == s) clientActive = true;
                if (m.type == Wire.PING) {
                    send(Wire.PONG, m.ptsMicros, new byte[0]);
                } else if (m.type == Wire.BYE) {
                    why = "bye";
                    break;
                } else {
                    listener.onMessage(m);
                    // Lets the Mac bound how much video is in flight, kernel
                    // buffers included, so delay can't build up.
                    if (m.type == Wire.VIDEO_FRAME) send(Wire.FRAME_ACK, m.ptsMicros, new byte[0]);
                }
            }
        } catch (SocketTimeoutException e) {
            why = "timeout";
        } catch (IOException e) {
            why = "closed";
        } finally {
            boolean wasCurrent;
            synchronized (this) {
                wasCurrent = client == s;
                if (wasCurrent) { out = null; client = null; clientActive = false; }
            }
            closeQuietly(s);
            if (wasCurrent) listener.onDisconnected(why);
        }
    }

    private static void closeQuietly(Socket s) {
        if (s == null) return;
        try { s.close(); } catch (IOException ignored) {}
    }
}
