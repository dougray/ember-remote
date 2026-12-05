package org.embertv.relay;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import org.embertv.adb.AdbKey;
import org.embertv.adb.FakeAdbd;
import org.junit.Test;

public class TvLinkTest {
    static final AdbKey KEY = AdbKey.generate();
    static final String DEV = "/dev/input/event4";

    /** A fake that looks like a Fire TV: 32-bit userspace, Amazon's virtual keyboard at event4. */
    static FakeAdbd tvLike() throws Exception {
        FakeAdbd d = new FakeAdbd();
        d.trust(KEY);
        d.shell.put("shell:getprop ro.product.cpu.abi", "armeabi-v7a\n");
        d.shell.put("shell:" + TvLink.INPUT_DEVICES,
                "add device 1: /dev/input/event2\n  name:     \"remote\"\nadd device 2: " + DEV + "\n  name:     \"amzkeyboard\"\n");
        return d;
    }

    static TvLink link(FakeAdbd d) {
        return new TvLink(new Tv("t1", "Living room", "127.0.0.1", "red"), KEY, d.port());
    }

    @Test public void pressWritesInputEventsOnStream() throws Exception {
        try (FakeAdbd d = tvLike(); TvLink l = link(d)) {
            l.send(Command.UP, null);
            assertTrue(d.opened.contains("exec:cat > " + DEV));
            assertEquals(1, d.streamWrites.size());
            assertEquals(64, d.streamWrites.get(0).length);
            assertTrue(l.reachable());
        }
    }

    /** The TV slept or rebooted: the next press reconnects by itself. */
    @Test public void commandAfterDropReconnects() throws Exception {
        try (FakeAdbd d = tvLike(); TvLink l = link(d)) {
            l.send(Command.UP, null);
            d.dropAfterWrites = 2;          // the second write kills the connection
            l.send(Command.DOWN, null);     // write lost with the old connection; resent on a new one
            l.send(Command.LEFT, null);
            assertEquals(2, d.sessions.get());
            assertTrue(l.reachable());
        }
    }

    /** The keep-alive replaces a connection that went stale (TV slept), so the next press doesn't pay for it. */
    @Test public void keepAliveReplacesAStaleConnection() throws Exception {
        try (FakeAdbd d = tvLike(); TvLink l = link(d)) {
            l.send(Command.UP, null);
            d.dropAll();                    // the TV slept: the open connection is dead
            l.keepAlive();
            assertEquals(2, d.sessions.get());
            assertTrue(l.reachable());
            l.send(Command.DOWN, null);     // goes straight out on the fresh connection
            assertEquals(2, d.sessions.get());
        }
    }

    @Test public void keepAliveMarksAnUnreachableTV() throws Exception {
        try (FakeAdbd d = tvLike(); TvLink l = link(d)) {
            l.send(Command.UP, null);
            d.dropAll();
            d.close();                       // and nothing is listening any more
            l.keepAlive();
            assertFalse(l.reachable());
        }
    }

    @Test public void tvOffIsUnreachableThenRecovers() throws Exception {
        try (FakeAdbd d = tvLike(); TvLink l = link(d)) {
            d.refuseNext.set(1);
            try {
                l.send(Command.UP, null);
                fail("expected UnreachableException");
            } catch (UnreachableException expected) {
            }
            assertFalse(l.reachable());
            l.send(Command.UP, null);
            assertTrue(l.reachable());
        }
    }

    @Test public void concurrentPressesAreSerialized() throws Exception {
        try (FakeAdbd d = tvLike(); TvLink l = link(d)) {
            CountDownLatch go = new CountDownLatch(1);
            List<Thread> threads = new ArrayList<>();
            List<Throwable> errors = new java.util.concurrent.CopyOnWriteArrayList<>();
            for (int i = 0; i < 20; i++) {
                Thread t = new Thread(() -> {
                    try {
                        go.await();
                        l.send(Command.UP, null);
                    } catch (Throwable e) {
                        errors.add(e);
                    }
                });
                t.start();
                threads.add(t);
            }
            go.countDown();
            for (Thread t : threads) t.join(10_000);
            assertEquals(List.of(), errors);
            assertEquals(20, d.streamWrites.size());
            for (byte[] w : d.streamWrites) assertEquals(64, w.length);
            assertEquals(1, d.sessions.get());
        }
    }

    @Test public void openAppRejectsShellMetacharacters() throws Exception {
        try (FakeAdbd d = tvLike(); TvLink l = link(d)) {
            try {
                l.send(Command.OPEN_APP, "a;reboot");
                fail("expected IllegalArgumentException");
            } catch (IllegalArgumentException expected) {
            }
            assertFalse(d.opened.stream().anyMatch(s -> s.contains("reboot")));
        }
    }

    @Test public void openAppResolvesThenStarts() throws Exception {
        try (FakeAdbd d = tvLike(); TvLink l = link(d)) {
            d.shell.put("shell:cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.LEANBACK_LAUNCHER com.plexapp.android",
                    "priority=0 preferredOrder=0\ncom.plexapp.android/com.plexapp.Main\n");
            l.send(Command.OPEN_APP, "com.plexapp.android");
            assertEquals("shell:am start -n com.plexapp.android/com.plexapp.Main", d.lastShell);
        }
    }

    /** Sleep when the TV is awake, Wake otherwise: the toggle didn't reliably turn the TV back on. */
    @Test public void powerSleepsAnAwakeTV() throws Exception {
        try (FakeAdbd d = tvLike(); TvLink l = link(d)) {
            d.shell.put("shell:dumpsys power | grep -m1 mWakefulness", "  mWakefulness=Awake\n");
            l.send(Command.POWER, null);
            assertEquals("shell:input keyevent 223", d.lastShell);
        }
    }

    @Test public void powerWakesASleepingTV() throws Exception {
        try (FakeAdbd d = tvLike(); TvLink l = link(d)) {
            d.shell.put("shell:dumpsys power | grep -m1 mWakefulness", "  mWakefulness=Asleep\n");
            l.send(Command.POWER, null);
            assertEquals("shell:input keyevent 224", d.lastShell);
        }
    }

    @Test public void appsComeFromEmberHome() throws Exception {
        try (FakeAdbd d = tvLike(); TvLink l = link(d)) {
            d.shell.put("shell:cat " + TvLink.HOME_JSON,
                    "{\"apps\":[{\"label\":\"Plex\",\"package\":\"com.plexapp.android\"}]}");
            l.refreshApps();
            assertEquals(List.of(new App("Plex", "com.plexapp.android")), l.apps());
            d.shell.put("shell:cat " + TvLink.HOME_JSON, "{");   // broken file: keep what we had
            l.refreshApps();
            assertEquals(List.of(new App("Plex", "com.plexapp.android")), l.apps());
        }
    }

    /** No amzkeyboard (or no exec support): fall back to input keyevent. */
    @Test public void noKeyboardFallsBackToKeyevent() throws Exception {
        try (FakeAdbd d = new FakeAdbd(); TvLink l = link(d)) {
            d.trust(KEY);
            l.send(Command.VOLUME_UP, null);
            assertEquals("shell:input keyevent 24", d.lastShell);
        }
    }

    /**
     * A press whose caller already got "Can't reach" must not reach the TV
     * later: the watch showed an error, so a late volume step or power toggle
     * would surprise the user.
     */
    @Test public void pressQueuedPastItsDeadlineIsDropped() throws Exception {
        try (FakeAdbd d = tvLike();
             TvLink l = new TvLink(new Tv("t1", "Living room", "127.0.0.1", "red"), KEY, d.port(), 600)) {
            l.send(Command.UP, null);                 // connected, fast keys open
            d.slowNextOkayMs = 1_400;                 // the TV stalls on the next press
            Thread a = new Thread(() -> { try { l.send(Command.DOWN, null); } catch (UnreachableException ignored) { } });
            a.start();
            Thread.sleep(100);
            try {                                     // queued behind the stall; its caller gives up at 600 ms
                l.send(Command.LEFT, null);
                fail("expected UnreachableException");
            } catch (UnreachableException expected) {
            }
            a.join(5_000);
            Thread.sleep(2_000);                      // past the stall: anything late has landed by now
            assertEquals(2, d.streamWrites.size());   // UP and DOWN only; LEFT was dropped, not sent late
        }
    }
}
