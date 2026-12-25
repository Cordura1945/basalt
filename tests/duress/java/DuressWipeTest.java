package com.android.server.locksettings;

import android.os.IVold;
import android.os.SystemClock;

import com.android.server.power.PowerManagerService;
import com.android.server.recoverysystem.RecoverySystemService;

import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/** Runs the real DuressWipe and ExtendedWipeWithoutReboot against fakes. See run_java_test.sh. */
public class DuressWipeTest {
    static final int NORMAL = 0, FAIL = 1, HANG = 2;

    static void act(List<String> log, String name, int mode) {
        log.add(name);
        if (mode == FAIL) throw new IllegalStateException(name + " failed (expected by the test)");
        if (mode == HANG) {
            try {
                new CountDownLatch(1).await();
            } catch (InterruptedException e) {
                throw new RuntimeException(e);
            }
        }
    }

    static List<String> run(int overwrite, int keyMint, long waitMs) throws Exception {
        List<String> log = Collections.synchronizedList(new ArrayList<>());
        var off = new CountDownLatch(1);
        IVold.Stub.instance = new IVold() {
            public void overwriteMetadataKey(String p) { act(log, "overwrite " + p, overwrite); }
            public void destroyUserStorageKeys2(int u, boolean e) { log.add("user " + u); }
            public void destroySystemStorageKey() { log.add("system"); }
            public void destroyMetadataKey(String p) { log.add("destroy " + p); }
        };
        RecoverySystemService.deleteAllKeys = () -> act(log, "deleteAllKeys", keyMint);
        PowerManagerService.shutdown = () -> { log.add("poweroff"); off.countDown(); };
        var t = new Thread(() -> DuressWipe.run(null));
        t.setDaemon(true);
        t.start();
        if (!off.await(waitMs, TimeUnit.MILLISECONDS)) log.add("still on");
        return new ArrayList<>(log);
    }

    // One scenario per process, a timer that is still running would disturb the next one.
    public static void main(String[] args) throws Exception {
        List<String> actual = run(Integer.parseInt(args[1]), Integer.parseInt(args[2]),
                Long.parseLong(args[3]));
        boolean ok = actual.equals(List.of(args[4].split(", ")));
        System.out.println((ok ? "ok    " : "FAIL  ") + args[0] + (ok ? "" : ": " + actual));
        System.exit(ok ? 0 : 1);
    }
}
