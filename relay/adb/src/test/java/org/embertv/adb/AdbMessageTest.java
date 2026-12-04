package org.embertv.adb;

import static org.junit.Assert.assertArrayEquals;
import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;
import org.junit.Test;

public class AdbMessageTest {
    @Test public void headerIsLittleEndianWithMagicAndChecksum() {
        byte[] payload = "host::\0".getBytes(StandardCharsets.US_ASCII);
        byte[] wire = new AdbMessage(AdbMessage.CNXN, 0x01000001, 256 * 1024, payload).encode();
        ByteBuffer b = ByteBuffer.wrap(wire).order(ByteOrder.LITTLE_ENDIAN);
        assertEquals(0x4e584e43, b.getInt(0));        // "CNXN"
        assertEquals(0x01000001, b.getInt(4));
        assertEquals(256 * 1024, b.getInt(8));
        assertEquals(payload.length, b.getInt(12));
        int sum = 0;
        for (byte x : payload) sum += x & 0xff;
        assertEquals(sum, b.getInt(16));
        assertEquals(0x4e584e43 ^ 0xffffffff, b.getInt(20));
        assertEquals(24 + payload.length, wire.length);
    }

    @Test public void roundTrips() throws IOException {
        byte[] payload = {1, 2, 3};
        AdbMessage m = new AdbMessage(AdbMessage.WRTE, 7, 9, payload);
        AdbMessage back = AdbMessage.read(new ByteArrayInputStream(m.encode()));
        assertEquals(AdbMessage.WRTE, back.command);
        assertEquals(7, back.arg0);
        assertEquals(9, back.arg1);
        assertArrayEquals(payload, back.payload);
    }

    @Test(expected = IOException.class) public void badMagicIsRefused() throws IOException {
        byte[] wire = new AdbMessage(AdbMessage.OKAY, 1, 2, new byte[0]).encode();
        wire[20] ^= 1;
        AdbMessage.read(new ByteArrayInputStream(wire));
    }

    /** A closed stream mid-header is the end, not garbage. */
    @Test public void endOfStreamIsNull() throws IOException {
        assertNull(AdbMessage.read(new ByteArrayInputStream(new byte[0])));
    }

    @Test(expected = IOException.class) public void oversizePayloadIsRefused() throws IOException {
        ByteBuffer b = ByteBuffer.allocate(24).order(ByteOrder.LITTLE_ENDIAN);
        b.putInt(AdbMessage.WRTE).putInt(1).putInt(1).putInt(64 * 1024 * 1024).putInt(0).putInt(AdbMessage.WRTE ^ 0xffffffff);
        AdbMessage.read(new ByteArrayInputStream(b.array()));
    }
}
