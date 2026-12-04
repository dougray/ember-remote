package org.embertv.receiver;

import android.app.Activity;
import android.graphics.Color;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.os.Build;
import android.os.Bundle;
import android.provider.Settings;
import android.view.Gravity;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.nio.ByteBuffer;

/**
 * Full screen: a waiting screen until a Mac connects, then the Mac's
 * picture. Advertises itself on the network as _ember._tcp.
 */
public class ReceiverActivity extends Activity implements Server.Listener {
    static final int PORT = 47800, TIMEOUT_MS = 3000;
    static final int RED = Color.rgb(0xFF, 0x45, 0x45);

    private LinearLayout waiting;
    private SurfaceView surface;
    private Server server;
    private VideoSink video;
    private final AudioSink audio = new AudioSink();
    private NsdManager nsd;
    private NsdManager.RegistrationListener registration;
    private String tvName;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        tvName = deviceName();
        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Color.BLACK);
        surface = new SurfaceView(this);
        root.addView(surface);
        waiting = new LinearLayout(this);
        waiting.setOrientation(LinearLayout.VERTICAL);
        waiting.setGravity(Gravity.CENTER);
        waiting.setBackgroundColor(Color.BLACK);
        waiting.addView(text(getString(R.string.app_name), 48));
        waiting.addView(text(getString(R.string.waiting), 28));
        waiting.addView(text(tvName, 22));
        root.addView(waiting);
        setContentView(root);

        surface.getHolder().addCallback(new SurfaceHolder.Callback() {
            public void surfaceCreated(SurfaceHolder h) { startServing(); }
            public void surfaceChanged(SurfaceHolder h, int f, int w, int hh) {}
            public void surfaceDestroyed(SurfaceHolder h) { stopServing(); }
        });
    }

    private void startServing() {
        if (server != null) return;
        video = new VideoSink(surface.getHolder().getSurface(),
                () -> { Server s = server; if (s != null) s.send(Wire.KEYFRAME_REQUEST, 0, new byte[0]); });
        video.setOnFirstFrame(() -> runOnUiThread(() -> waiting.setVisibility(View.GONE)));
        server = new Server(PORT, TIMEOUT_MS, Capabilities.helloJson(tvName, VideoSink.supports4k(), VideoSink.hasHevc()), this);
        server.start();
        advertise();
    }

    private void stopServing() {
        if (server != null) { server.stop(); server = null; }
        if (video != null) { video.release(); video = null; }
        audio.release();
        if (nsd != null && registration != null) {
            try { nsd.unregisterService(registration); } catch (Exception ignored) {}
            registration = null;
        }
    }

    @Override protected void onDestroy() {
        stopServing();
        super.onDestroy();
    }

    private void advertise() {
        nsd = (NsdManager) getSystemService(NSD_SERVICE);
        NsdServiceInfo info = new NsdServiceInfo();
        info.setServiceName(tvName);
        info.setServiceType("_ember._tcp");
        info.setPort(PORT);
        registration = new NsdManager.RegistrationListener() {
            public void onServiceRegistered(NsdServiceInfo i) {}
            public void onRegistrationFailed(NsdServiceInfo i, int code) {}
            public void onServiceUnregistered(NsdServiceInfo i) {}
            public void onUnregistrationFailed(NsdServiceInfo i, int code) {}
        };
        nsd.registerService(info, NsdManager.PROTOCOL_DNS_SD, registration);
    }

    // Server.Listener (called on the network thread)

    @Override public void onConnected(String peer) {
        runOnUiThread(() -> getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON));
    }

    @Override public void onMessage(Wire.Message m) {
        VideoSink v = video;
        switch (m.type) {
            case Wire.VIDEO_CONFIG: {
                int n = m.payload.length;
                if (n < 4 || v == null) return;
                int w = ((m.payload[n - 4] & 0xFF) << 8) | (m.payload[n - 3] & 0xFF);
                int h = ((m.payload[n - 2] & 0xFF) << 8) | (m.payload[n - 1] & 0xFF);
                v.configure(java.util.Arrays.copyOf(m.payload, n - 4), w, h);
                break;
            }
            case Wire.VIDEO_FRAME:
                if (v != null && m.payload.length > 1) {
                    v.frame(java.util.Arrays.copyOfRange(m.payload, 1, m.payload.length), m.ptsMicros, (m.payload[0] & 1) != 0);
                }
                break;
            case Wire.AUDIO_CONFIG: {
                if (m.payload.length < 6) return;
                ByteBuffer b = ByteBuffer.wrap(m.payload);
                int rate = b.getInt();
                int ch = b.get() & 0xFF;
                byte[] asc = new byte[m.payload.length - 5];
                b.get(asc);
                audio.configure(rate, ch, asc);
                break;
            }
            case Wire.AUDIO_FRAME:
                audio.frame(m.payload, m.ptsMicros);
                break;
            default:
                break;
        }
    }

    @Override public void onDisconnected(String why) {
        audio.release();
        VideoSink v = video;
        if (v != null) v.release();
        runOnUiThread(() -> {
            waiting.setVisibility(View.VISIBLE);
            getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        });
    }

    private String deviceName() {
        String n = Settings.Global.getString(getContentResolver(), "device_name");
        return n == null || n.isEmpty() ? Build.MODEL : n;
    }

    private TextView text(String s, float sp) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextColor(RED);
        t.setTextSize(sp);
        t.setGravity(Gravity.CENTER);
        return t;
    }
}
