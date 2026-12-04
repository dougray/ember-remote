package org.embertv.receiver;

import static org.junit.Assert.assertArrayEquals;

import org.junit.Test;

public class VideoSinkTest {
    @Test public void splitsSpsAndPps() {
        byte[] annexB = {0, 0, 0, 1, 0x67, 0x42, 0x00, 0x1f, 0, 0, 0, 1, 0x68, (byte) 0xce, 0x38, (byte) 0x80};
        byte[][] sets = VideoSink.splitParameterSets(annexB);
        assertArrayEquals(new byte[] {0, 0, 0, 1, 0x67, 0x42, 0x00, 0x1f}, sets[0]);
        assertArrayEquals(new byte[] {0, 0, 0, 1, 0x68, (byte) 0xce, 0x38, (byte) 0x80}, sets[1]);
    }

    @Test public void threeByteStartCodes() {
        byte[] annexB = {0, 0, 1, 0x67, 0x11, 0, 0, 1, 0x68, 0x22};
        byte[][] sets = VideoSink.splitParameterSets(annexB);
        assertArrayEquals(new byte[] {0, 0, 0, 1, 0x67, 0x11}, sets[0]);
        assertArrayEquals(new byte[] {0, 0, 0, 1, 0x68, 0x22}, sets[1]);
    }
}
