package org.embertv.relay;

import java.nio.file.Path;
import org.embertv.adb.AdbKey;
import org.embertv.adb.FakeAdbd;

/**
 * A fake TV on 127.0.0.1:5555 for trying the watch app in the simulator
 * without touching a real TV. Trusts the relay key in the given data dir and
 * serves a small Ember Home app list. Run by hand; not a test.
 */
public final class DevFakeTv {
    public static void main(String[] args) throws Exception {
        Path data = Path.of(args[0]);
        FakeAdbd d = new FakeAdbd(5555);
        d.trust(AdbKey.loadOrCreate(data.toFile()));
        d.userAllows = true;   // a new key (the iPhone simulator's) is allowed after a moment, as if tapped
        d.shell.put("shell:getprop ro.product.cpu.abi", "armeabi-v7a\n");
        d.shell.put("shell:" + TvLink.INPUT_DEVICES, "add device 1: /dev/input/event4\n  name:     \"amzkeyboard\"\n");
        d.shell.put("shell:cat " + TvLink.HOME_JSON, "{\"apps\":["
                + "{\"label\":\"Plex\",\"package\":\"com.plexapp.android\"},"
                + "{\"label\":\"YouTube\",\"package\":\"com.example.youtube\"},"
                + "{\"label\":\"Tubi\",\"package\":\"com.example.tubi\"},"
                + "{\"label\":\"Pluto TV\",\"package\":\"com.example.pluto\"},"
                + "{\"label\":\"Prime Video\",\"package\":\"com.example.prime\"},"
                + "{\"label\":\"Hoopla\",\"package\":\"com.example.hoopla\"}],"
                + "\"games\":[{\"label\":\"A Game\",\"package\":\"com.example.game\"}]}");
        System.out.println("fake TV on 5555");
        while (true) {
            Thread.sleep(2_000);
            if (!d.streamWrites.isEmpty()) {
                System.out.println("key writes so far: " + d.streamWrites.size() + ", last service " + d.lastShell);
            }
        }
    }
}
