package org.embertv.adb;

import java.io.DataInputStream;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;

/** One ADB protocol message: a 24-byte little-endian header and its payload. */
final class AdbMessage {
    static final int CNXN = 0x4e584e43, AUTH = 0x48545541, OPEN = 0x4e45504f,
            OKAY = 0x59414b4f, WRTE = 0x45545257, CLSE = 0x45534c43;
    static final int AUTH_TOKEN = 1, AUTH_SIGNATURE = 2, AUTH_RSAPUBLICKEY = 3;
    /** Well above adbd's 256 KB maxdata; anything bigger is a broken stream. */
    static final int MAX_PAYLOAD = 1024 * 1024;

    final int command, arg0, arg1;
    final byte[] payload;

    AdbMessage(int command, int arg0, int arg1, byte[] payload) {
        this.command = command;
        this.arg0 = arg0;
        this.arg1 = arg1;
        this.payload = payload;
    }

    byte[] encode() {
        ByteBuffer b = ByteBuffer.allocate(24 + payload.length).order(ByteOrder.LITTLE_ENDIAN);
        b.putInt(command).putInt(arg0).putInt(arg1).putInt(payload.length).putInt(checksum(payload))
                .putInt(command ^ 0xffffffff).put(payload);
        return b.array();
    }

    /** Null at a clean end of stream. */
    static AdbMessage read(InputStream in) throws IOException {
        byte[] h = new byte[24];
        DataInputStream d = new DataInputStream(in);
        int first = in.read();
        if (first < 0) return null;
        h[0] = (byte) first;
        try {
            d.readFully(h, 1, 23);
        } catch (EOFException e) {
            throw new IOException("stream ended inside a header");
        }
        ByteBuffer b = ByteBuffer.wrap(h).order(ByteOrder.LITTLE_ENDIAN);
        int command = b.getInt(), arg0 = b.getInt(), arg1 = b.getInt(), length = b.getInt();
        b.getInt();  // checksum: adbd stopped checking it in protocol version 0x01000001
        if (b.getInt() != (command ^ 0xffffffff)) throw new IOException("bad ADB magic");
        if (length < 0 || length > MAX_PAYLOAD) throw new IOException("ADB payload too large: " + length);
        byte[] payload = new byte[length];
        d.readFully(payload);
        return new AdbMessage(command, arg0, arg1, payload);
    }

    private static int checksum(byte[] p) {
        int sum = 0;
        for (byte x : p) sum += x & 0xff;
        return sum;
    }
}
