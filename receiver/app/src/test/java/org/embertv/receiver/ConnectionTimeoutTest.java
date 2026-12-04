package org.embertv.receiver;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import java.io.DataInputStream;
import java.io.OutputStream;
import java.net.Socket;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.After;
import org.junit.Test;

public class ConnectionTimeoutTest {
    Server server;
    final CountDownLatch disconnected = new CountDownLatch(1);
    final AtomicReference<String> why = new AtomicReference<>();

    Server start(int timeoutMillis) {
        server = new Server(0, timeoutMillis, Capabilities.helloJson("tv.example", false, false), new Server.Listener() {
            public void onConnected(String peer) {}
            public void onMessage(Wire.Message m) {}
            public void onDisconnected(String reason) { why.set(reason); disconnected.countDown(); }
        });
        server.start();
        return server;
    }

    @After public void stop() { if (server != null) server.stop(); }

    @Test public void sendsHelloThenTimesOutWhenSilent() throws Exception {
        start(300);
        try (Socket s = new Socket("127.0.0.1", server.port())) {
            Wire.Message hello = Wire.read(new DataInputStream(s.getInputStream()));
            assertEquals(Wire.HELLO, hello.type);
            assertTrue(disconnected.await(1, TimeUnit.SECONDS));
            assertEquals("timeout", why.get());
        }
    }

    @Test public void answersPingWithPong() throws Exception {
        start(2000);
        try (Socket s = new Socket("127.0.0.1", server.port())) {
            DataInputStream in = new DataInputStream(s.getInputStream());
            Wire.read(in);  // hello
            OutputStream out = s.getOutputStream();
            out.write(Wire.encode(Wire.PING, 123456L, new byte[0]));
            out.flush();
            Wire.Message pong = Wire.read(in);
            assertEquals(Wire.PONG, pong.type);
            assertEquals(123456L, pong.ptsMicros);
        }
    }

    @Test public void acknowledgesEveryVideoFrame() throws Exception {
        start(2000);
        try (Socket s = new Socket("127.0.0.1", server.port())) {
            DataInputStream in = new DataInputStream(s.getInputStream());
            Wire.read(in);  // hello
            OutputStream out = s.getOutputStream();
            out.write(Wire.encode(Wire.VIDEO_FRAME, 4242L, new byte[] {0, 0, 0, 0, 1, 0x41}));
            out.flush();
            Wire.Message ack = Wire.read(in);
            assertEquals(Wire.FRAME_ACK, ack.type);
            assertEquals(4242L, ack.ptsMicros);
        }
    }

    @Test public void secondClientGetsByeWhileFirstIsActive() throws Exception {
        start(2000);
        try (Socket first = new Socket("127.0.0.1", server.port())) {
            DataInputStream in = new DataInputStream(first.getInputStream());
            Wire.read(in);
            first.getOutputStream().write(Wire.encode(Wire.PING, 1L, new byte[0]));
            Wire.read(in);  // pong: the first client is really using the receiver
            try (Socket second = new Socket("127.0.0.1", server.port())) {
                Wire.Message m = Wire.read(new DataInputStream(second.getInputStream()));
                assertEquals(Wire.BYE, m.type);
            }
        }
    }

    /** A client that only looked (discovery resolving the address) must not block the real one. */
    @Test public void idleClientIsReplacedByANewOne() throws Exception {
        start(2000);
        try (Socket looker = new Socket("127.0.0.1", server.port())) {
            DataInputStream lookIn = new DataInputStream(looker.getInputStream());
            Wire.read(lookIn);  // hello, then says nothing
            try (Socket real = new Socket("127.0.0.1", server.port())) {
                assertEquals(Wire.HELLO, Wire.read(new DataInputStream(real.getInputStream())).type);
                looker.setSoTimeout(1000);
                assertEquals(-1, lookIn.read());  // the idle one was closed
                // and the new one is served
                real.getOutputStream().write(Wire.encode(Wire.PING, 7L, new byte[0]));
                assertEquals(Wire.PONG, Wire.read(new DataInputStream(real.getInputStream())).type);
            }
        }
    }

    @Test public void serverAcceptsAgainAfterDisconnect() throws Exception {
        start(300);
        try (Socket s = new Socket("127.0.0.1", server.port())) { Wire.read(new DataInputStream(s.getInputStream())); }
        assertTrue(disconnected.await(1, TimeUnit.SECONDS));
        try (Socket s = new Socket("127.0.0.1", server.port())) {
            assertEquals(Wire.HELLO, Wire.read(new DataInputStream(s.getInputStream())).type);
        }
    }
}
