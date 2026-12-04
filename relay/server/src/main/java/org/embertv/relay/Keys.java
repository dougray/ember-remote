package org.embertv.relay;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;

/**
 * Remote buttons as key codes. Linux codes (Fire OS amzkeyboard.kl) go
 * straight into the TV's virtual keyboard; Android codes go through
 * `input keyevent`, the slow fallback. Same values as EmberCore's RemoteKey.
 */
final class Keys {
    private Keys() {}

    static int linux(Command c) {
        return switch (c) {
            case UP -> 103;
            case DOWN -> 108;
            case LEFT -> 105;
            case RIGHT -> 106;
            case OK -> 353;
            case BACK -> 158;
            case HOME -> 172;
            case PLAY_PAUSE -> 164;
            case VOLUME_UP -> 115;
            case VOLUME_DOWN -> 114;
            default -> throw new IllegalArgumentException(c + " is not a key");
        };
    }

    static int android(Command c) {
        return switch (c) {
            case UP -> 19;
            case DOWN -> 20;
            case LEFT -> 21;
            case RIGHT -> 22;
            case OK -> 23;
            case BACK -> 4;
            case HOME -> 3;
            case PLAY_PAUSE -> 85;
            case VOLUME_UP -> 24;
            case VOLUME_DOWN -> 25;
            case POWER -> 26;
            default -> throw new IllegalArgumentException(c + " is not a key");
        };
    }

    /** Linux input_event x4 (down, sync, up, sync); zero timeval, the kernel stamps its own. */
    static byte[] press(int code, int eventSize) {
        ByteBuffer b = ByteBuffer.allocate(eventSize * 4).order(ByteOrder.LITTLE_ENDIAN);
        event(b, eventSize, 1, code, 1);
        event(b, eventSize, 0, 0, 0);
        event(b, eventSize, 1, code, 0);
        event(b, eventSize, 0, 0, 0);
        return b.array();
    }

    private static void event(ByteBuffer b, int size, int type, int code, int value) {
        b.position(b.position() + size - 8);
        b.putShort((short) type).putShort((short) code).putInt(value);
    }

    /** 24-byte events from a 64-bit userspace, 16 from a 32-bit one. */
    static int eventSize(String abi) {
        return abi != null && abi.contains("64") ? 24 : 16;
    }
}
