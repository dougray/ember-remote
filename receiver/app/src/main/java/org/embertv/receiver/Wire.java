package org.embertv.receiver;

import java.io.DataInputStream;
import java.io.IOException;
import java.nio.ByteBuffer;

/**
 * Messages between the Mac and this receiver: a 13-byte header (type,
 * presentation time in microseconds, payload length; big-endian), then the
 * payload. Must match EmberCore's Wire.swift; both sides are tested against
 * EmberCore/Tests/EmberCoreTests/Fixtures/wire-vectors.txt.
 */
final class Wire {
    static final int VERSION = 1, HEADER = 13, MAX_PAYLOAD = 8 << 20;
    static final int HELLO = 0x01, VIDEO_CONFIG = 0x10, VIDEO_FRAME = 0x11, AUDIO_CONFIG = 0x20,
            AUDIO_FRAME = 0x21, PING = 0x30, PONG = 0x31, KEYFRAME_REQUEST = 0x32, FRAME_ACK = 0x33, BYE = 0x3F;

    static final class Message {
        final int type;
        final long ptsMicros;
        final byte[] payload;

        Message(int type, long ptsMicros, byte[] payload) {
            this.type = type;
            this.ptsMicros = ptsMicros;
            this.payload = payload;
        }
    }

    private Wire() {}

    static boolean known(int type) {
        switch (type) {
            case HELLO: case VIDEO_CONFIG: case VIDEO_FRAME: case AUDIO_CONFIG: case AUDIO_FRAME:
            case PING: case PONG: case KEYFRAME_REQUEST: case FRAME_ACK: case BYE:
                return true;
            default:
                return false;
        }
    }

    static byte[] encode(int type, long ptsMicros, byte[] payload) {
        ByteBuffer b = ByteBuffer.allocate(HEADER + payload.length);
        b.put((byte) type).putLong(ptsMicros).putInt(payload.length).put(payload);
        return b.array();
    }

    /** Blocks until one whole message has arrived. */
    static Message read(DataInputStream in) throws IOException {
        int type = in.readUnsignedByte();
        if (!known(type)) throw new IOException("unknown message type " + type);
        long pts = in.readLong();
        int length = in.readInt();
        if (length < 0 || length > MAX_PAYLOAD) throw new IOException("message too large: " + length);
        byte[] payload = new byte[length];
        in.readFully(payload);
        return new Message(type, pts, payload);
    }
}
