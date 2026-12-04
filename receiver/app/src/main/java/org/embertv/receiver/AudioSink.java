package org.embertv.receiver;

import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;
import android.media.MediaCodec;
import android.media.MediaFormat;
import java.nio.ByteBuffer;

/**
 * AAC from the Mac, decoded and played as it arrives. If more than about
 * 200 ms of audio is waiting, the queue is flushed so sound can't drift
 * behind the picture.
 */
final class AudioSink {
    static final int MAX_QUEUED_MS = 200;

    private MediaCodec codec;
    private AudioTrack track;
    private Thread drain;
    private int sampleRate, channels;

    synchronized void configure(int sampleRate, int channels, byte[] asc) {
        release();
        this.sampleRate = sampleRate;
        this.channels = channels;
        try {
            MediaFormat f = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, sampleRate, channels);
            f.setByteBuffer("csd-0", ByteBuffer.wrap(asc));
            codec = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_AUDIO_AAC);
            codec.configure(f, null, null, 0);
            codec.start();
            int mask = channels == 1 ? AudioFormat.CHANNEL_OUT_MONO : AudioFormat.CHANNEL_OUT_STEREO;
            int min = AudioTrack.getMinBufferSize(sampleRate, mask, AudioFormat.ENCODING_PCM_16BIT);
            track = new AudioTrack.Builder()
                    .setAudioAttributes(new AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build())
                    .setAudioFormat(new AudioFormat.Builder()
                            .setSampleRate(sampleRate).setChannelMask(mask)
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build())
                    .setBufferSizeInBytes(min * 2)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .build();
            track.play();
        } catch (Exception e) {
            release();
            return;
        }
        final MediaCodec c = codec;
        final AudioTrack t = track;
        drain = new Thread(() -> drainLoop(c, t), "ember-audio-drain");
        drain.start();
    }

    synchronized void frame(byte[] aac, long ptsMicros) {
        if (codec == null) return;
        try {
            int i = codec.dequeueInputBuffer(5_000);
            if (i < 0) return;
            ByteBuffer in = codec.getInputBuffer(i);
            in.clear();
            in.put(aac);
            codec.queueInputBuffer(i, 0, aac.length, ptsMicros, 0);
        } catch (Exception ignored) {
        }
    }

    private void drainLoop(MediaCodec c, AudioTrack t) {
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        long written = 0;
        int bytesPerFrame = 2 * channels;
        try {
            while (!Thread.currentThread().isInterrupted()) {
                int i = c.dequeueOutputBuffer(info, 20_000);
                if (i < 0) continue;
                ByteBuffer out = c.getOutputBuffer(i);
                long played = t.getPlaybackHeadPosition() & 0xFFFFFFFFL;
                long queuedMs = (written / bytesPerFrame - played) * 1000 / sampleRate;
                if (queuedMs > MAX_QUEUED_MS) {
                    t.pause();
                    t.flush();
                    t.play();
                    written = 0;
                }
                byte[] pcm = new byte[info.size];
                out.get(pcm);
                t.write(pcm, 0, pcm.length);
                written += pcm.length;
                c.releaseOutputBuffer(i, false);
            }
        } catch (IllegalStateException e) {
            // released
        }
    }

    synchronized void release() {
        if (drain != null) { drain.interrupt(); drain = null; }
        if (codec != null) { try { codec.stop(); } catch (Exception ignored) {} codec.release(); codec = null; }
        if (track != null) { try { track.stop(); } catch (Exception ignored) {} track.release(); track = null; }
    }
}
