#!/bin/bash
# Compile DuressWipe and ExtendedWipeWithoutReboot against small stand-ins for the Android classes
# and check the order of the steps, also when vold or KeyMint fail or hang. Needs a JDK 17+.
#
# RecoverySystemService is too large for this. Its stand-in repeats what deleteSecrets() does.
# Android's sleep() runs 20 times faster here.
#
# Usage: run_java_test.sh <frameworks/base with the patches applied>

set -o errexit -o nounset -o pipefail

server=$(realpath "$1")/services/core/java/com/android/server
here=$(realpath "$(dirname "${BASH_SOURCE[0]}")")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# stub <package> <class> <body, or the whole declaration>
stub() {
    mkdir -p "$work/src/${1//./\/}"
    printf 'package %s;\n%s\n' "$1" "$3" > "$work/src/${1//./\/}/$2.java"
}

for name in UptimeMillisLong UserIdInt; do
    stub android.annotation $name "public @interface $name {}"
done
stub android.content Context 'public class Context {}'
stub android.content.pm UserInfo 'public class UserInfo {}'
stub android.os IBinder 'public interface IBinder {}'
stub android.os IVold 'public interface IVold extends IBinder {
    void overwriteMetadataKey(String path);
    void destroyUserStorageKeys2(int userId, boolean evict);
    void destroySystemStorageKey();
    void destroyMetadataKey(String path);
    class Stub {
        public static volatile IVold instance;
        public static IVold asInterface(IBinder b) { return (IVold) b; }
    }
}'
stub android.os ServiceManager 'public class ServiceManager {
    public static IBinder getServiceOrThrow(String name) { return IVold.Stub.instance; }
}'
stub android.os SystemClock 'public class SystemClock {
    public static long uptimeMillis() { return System.nanoTime() / 1_000_000; }
    public static void sleep(long ms) {
        try { Thread.sleep(ms / 20); } catch (InterruptedException e) { }
    }
}'
stub android.os SystemProperties 'public class SystemProperties {
    public static void set(String k, String v) { }
    public static String get(String k) { return ""; }
}'
stub android.os UserHandle 'public class UserHandle {}'
stub android.telephony.euicc EuiccCardManager 'public class EuiccCardManager {
    public static final int RESET_FLAG_IS_FOR_DURESS_WIPE = 1;
}'
stub android.util Slog 'public class Slog {
    public static int d(String t, String m) { return 0; }
    public static int w(String t, String m, Throwable e) { return 0; }
    public static int e(String t, String m) { return 0; }
    public static int e(String t, String m, Throwable e) { return 0; }
}'
stub com.android.internal.telephony.euicc EuiccWipe 'public class EuiccWipe {
    public static void run(android.content.Context c, int flags) { throw new RuntimeException("no eSIM"); }
}'
stub com.android.server LocalServices 'public class LocalServices {
    public static <T> T getService(Class<T> c) {
        return c.cast(new com.android.server.pm.UserManagerInternal());
    }
}'
stub com.android.server.pm UserManagerInternal 'public class UserManagerInternal {
    public int[] getUserIds() { return new int[] {0, 10}; }
}'
stub com.android.server.power PowerManagerService 'public class PowerManagerService {
    public static volatile Runnable shutdown;
    public static void lowLevelShutdown(String reason) { shutdown.run(); }
}'
stub com.android.server.recoverysystem RecoverySystemService 'public class RecoverySystemService {
    public static volatile Runnable deleteAllKeys;
    public static boolean overwriteMetadataKey(long timeoutMs) {
        return ExtendedWipeWithoutReboot.overwriteMetadataKey(timeoutMs);
    }
    public static void deleteSecrets() {
        try { deleteAllKeys.run(); } catch (Throwable e) { }
        try { ExtendedWipeWithoutReboot.run(); } catch (Throwable e) { }
    }
}'

mapfile -t stubs < <(find "$work/src" -name '*.java')
javac -nowarn -d "$work/out" "${stubs[@]}" "$here/java/DuressWipeTest.java" \
    "$server/locksettings/DuressWipe.java" "$server/recoverysystem/ExtendedWipeWithoutReboot.java"

normal=0 fail=1 hang=2
all='overwrite /data, deleteAllKeys, user 0, user 10, system, destroy /data, poweroff'
failed=0
# check <description> <vold overwrite> <KeyMint deleteAllKeys> <time limit in ms> <expected steps>
check() { java -cp "$work/out" com.android.server.locksettings.DuressWipeTest "$@" || failed=1; }

check 'files are overwritten first, then all original steps run' $normal $normal 20000 "$all"
check 'all original steps run when overwriting fails' $fail $normal 20000 "$all"
check 'all original steps run when vold hangs' $hang $normal 20000 "$all"
check 'all other steps run when KeyMint reports an error' $normal $fail 20000 "$all"
check 'KeyMint hangs: files are overwritten and the device powers off' $normal $hang 20000 \
    'overwrite /data, deleteAllKeys, poweroff'
# Without the overwritten files KeyMint is the only chance to delete the key, so it gets the time.
check 'KeyMint hangs and overwriting failed: no early poweroff' $fail $hang 8000 \
    'overwrite /data, deleteAllKeys, still on'

[[ $failed -eq 0 ]] && echo passed || echo FAILED
exit $failed
