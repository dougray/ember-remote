package org.embertv.receiver;

import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaFormat;
import android.view.Surface;
import java.nio.ByteBuffer;

/**
 * Hardware H.264 decode straight onto the screen. Frames are rendered as
 * soon as they decode; if decoded frames pile up, only the newest is shown,
 * so delay never grows. Until a keyframe arrives (after configure or an
 * error), delta frames are skipped and the Mac is asked for a keyframe.
 */
final class VideoSink {
    interface KeyframeNeeded { void request(); }

    private final Surface surface;
    private final KeyframeNeeded keyframeNeeded;
    private MediaCodec codec;
    private Thread drain;
    private volatile boolean needKeyframe = true;
    private long lastKeyframeRequest;
    private volatile Runnable onFirstFrame;

    VideoSink(Surface surface, KeyframeNeeded keyframeNeeded) {
        this.surface = surface;
        this.keyframeNeeded = keyframeNeeded;
    }

    void setOnFirstFrame(Runnable r) { onFirstFrame = r; }

    /** spsPps is Annex-B SPS then PPS. */
    synchronized void configure(byte[] spsPps, int width, int height) {
        release();
        byte[][] sets = splitParameterSets(spsPps);
        try {
            MediaFormat f = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height);
            f.setByteBuffer("csd-0", ByteBuffer.wrap(sets[0]));
            f.setByteBuffer("csd-1", ByteBuffer.wrap(sets[1]));
            f.setInteger(MediaFormat.KEY_PRIORITY, 0);  // realtime
            f.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, width * height);
            codec = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_VIDEO_AVC);
            codec.configure(f, surface, null, 0);
            codec.start();
        } catch (Exception e) {
            codec = null;
            return;
        }
        needKeyframe = true;
        final MediaCodec c = codec;
        drain = new Thread(() -> drainLoop(c), "ember-video-drain");
        drain.start();
    }

    synchronized void frame(byte[] annexB, long ptsMicros, boolean key) {
        if (codec == null) return;
        if (needKeyframe && !key) {
            askForKeyframe();
            return;
        }
        try {
            int i = codec.dequeueInputBuffer(10_000);
            if (i < 0) {
                // Decoder busy: drop rather than queue. Later frames would
                // reference this one, so wait for a keyframe.
                needKeyframe = true;
                askForKeyframe();
                return;
            }
            ByteBuffer in = codec.getInputBuffer(i);
            in.clear();
            in.put(annexB);
            codec.queueInputBuffer(i, 0, annexB.length, ptsMicros, 0);
            if (key) needKeyframe = false;
        } catch (Exception e) {
            needKeyframe = true;
            askForKeyframe();
        }
    }

    /** At most twice a second; the Mac answers with the next frame. */
    private void askForKeyframe() {
        long now = System.nanoTime();
        if (now - lastKeyframeRequest < 500_000_000L) return;
        lastKeyframeRequest = now;
        keyframeNeeded.request();
    }

    private void drainLoop(MediaCodec c) {
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        boolean first = true;
        try {
            while (!Thread.currentThread().isInterrupted()) {
                int last = -1;
                int i = c.dequeueOutputBuffer(info, 20_000);
                // Skip to the newest decoded frame.
                while (i >= 0) {
                    if (last >= 0) c.releaseOutputBuffer(last, false);
                    last = i;
                    i = c.dequeueOutputBuffer(info, 0);
                }
                if (last >= 0) {
                    c.releaseOutputBuffer(last, true);
                    if (first) {
                        first = false;
                        Runnable r = onFirstFrame;
                        if (r != null) r.run();
                    }
                }
            }
        } catch (IllegalStateException e) {
            // codec released
        }
    }

    synchronized void release() {
        if (drain != null) { drain.interrupt(); drain = null; }
        if (codec != null) {
            try { codec.stop(); } catch (Exception ignored) {}
            codec.release();
            codec = null;
        }
    }

    /** Splits Annex-B "SPS PPS" into the two units without start codes. */
    static byte[][] splitParameterSets(byte[] annexB) {
        java.util.List<byte[]> units = new java.util.ArrayList<>();
        int start = -1;
        for (int i = 0; i + 3 <= annexB.length; i++) {
            if (annexB[i] == 0 && annexB[i + 1] == 0 && annexB[i + 2] == 1) {
                if (start >= 0) units.add(trimZeros(java.util.Arrays.copyOfRange(annexB, start, i)));
                start = i + 3;
                i += 2;
            }
        }
        if (start >= 0) units.add(java.util.Arrays.copyOfRange(annexB, start, annexB.length));
        byte[] sps = units.size() > 0 ? withStartCode(units.get(0)) : new byte[0];
        byte[] pps = units.size() > 1 ? withStartCode(units.get(1)) : new byte[0];
        return new byte[][] {sps, pps};
    }

    private static byte[] trimZeros(byte[] b) {
        int n = b.length;
        while (n > 0 && b[n - 1] == 0) n--;
        return java.util.Arrays.copyOf(b, n);
    }

    private static byte[] withStartCode(byte[] unit) {
        byte[] out = new byte[unit.length + 4];
        out[3] = 1;
        System.arraycopy(unit, 0, out, 4, unit.length);
        return out;
    }

    static boolean supports4k() {
        for (MediaCodecInfo info : new android.media.MediaCodecList(android.media.MediaCodecList.REGULAR_CODECS).getCodecInfos()) {
            if (info.isEncoder()) continue;
            for (String type : info.getSupportedTypes()) {
                if (!type.equalsIgnoreCase(MediaFormat.MIMETYPE_VIDEO_AVC)) continue;
                MediaCodecInfo.VideoCapabilities v = info.getCapabilitiesForType(type).getVideoCapabilities();
                if (v != null && v.isSizeSupported(3840, 2160)) return true;
            }
        }
        return false;
    }

    static boolean hasHevc() {
        for (MediaCodecInfo info : new android.media.MediaCodecList(android.media.MediaCodecList.REGULAR_CODECS).getCodecInfos()) {
            if (info.isEncoder()) continue;
            for (String type : info.getSupportedTypes()) if (type.equalsIgnoreCase(MediaFormat.MIMETYPE_VIDEO_HEVC)) return true;
        }
        return false;
    }
}
