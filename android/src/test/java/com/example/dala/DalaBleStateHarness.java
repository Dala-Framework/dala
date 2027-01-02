package com.example.dala;

/** Host-JVM tests for BLE scan/operation state helper. */
public final class DalaBleStateHarness {
    private DalaBleStateHarness() {}

    public static void main(String[] args) {
        testScanGenerationAndTimeout();
        testValidation();
        testNotificationDedupAndAdapterState();
        System.out.println("java ble state harness: passed");
    }

    private static void testNotificationDedupAndAdapterState() {
        DalaBleState.NotificationState n = new DalaBleState.NotificationState();
        byte[] value = new byte[] {1, 2, 3};
        check(DalaBleState.shouldEmitNotification(n, "dev", "svc", "chr", value), "first notification emits");
        check(!DalaBleState.shouldEmitNotification(n, "dev", "svc", "chr", value), "duplicate notification suppressed");
        check(DalaBleState.shouldEmitNotification(n, "dev", "svc", "chr", new byte[] {1, 2, 4}), "changed value emits");
        DalaBleState.clearNotifications(n, "dev");
        check(DalaBleState.shouldEmitNotification(n, "dev", "svc", "chr", new byte[] {1, 2, 4}), "clear allows emit");

        check("powered_on".equals(DalaBleState.normalizeAdapterState(12)), "adapter on");
        check("powered_off".equals(DalaBleState.normalizeAdapterState(10)), "adapter off");
        check("turning_on".equals(DalaBleState.normalizeAdapterState(11)), "adapter turning on");
        check("turning_off".equals(DalaBleState.normalizeAdapterState(13)), "adapter turning off");
        check("unknown".equals(DalaBleState.normalizeAdapterState(999)), "adapter unknown");

        check(DalaBleState.validateCharacteristicArgs("AA:BB", "0000180d-0000-1000-8000-00805f9b34fb", "00002a37-0000-1000-8000-00805f9b34fb") == null, "valid char args");
        check("invalid_device_id".equals(DalaBleState.validateCharacteristicArgs("", "0000180d-0000-1000-8000-00805f9b34fb", "00002a37-0000-1000-8000-00805f9b34fb")), "invalid char device");
        check("invalid_uuid".equals(DalaBleState.validateCharacteristicArgs("AA:BB", "bad", "00002a37-0000-1000-8000-00805f9b34fb")), "invalid char uuid");
    }

    private static void testScanGenerationAndTimeout() {
        DalaBleState.ScanState state = new DalaBleState.ScanState();
        long g1 = DalaBleState.startScan(state);
        check(state.scanning, "scan started");
        check(g1 == 1, "first generation");

        // duplicate start replaces previous scan
        long g2 = DalaBleState.startScan(state);
        check(g2 == 2, "second generation");
        check(state.scanning, "still scanning");
        check(!DalaBleState.shouldStopForTimeout(state, g1), "old timeout ignored");
        check(DalaBleState.shouldStopForTimeout(state, g2), "current timeout applies");

        check(DalaBleState.stopScan(state), "stop active scan");
        check(!state.scanning, "scan stopped");
        check(!DalaBleState.stopScan(state), "stop is idempotent");
        check(!DalaBleState.shouldStopForTimeout(state, g2), "stopped scan has no timeout");
    }

    private static void testValidation() {
        check(DalaBleState.isValidUuid("0000180d-0000-1000-8000-00805f9b34fb"), "valid uuid");
        check(!DalaBleState.isValidUuid("not-a-uuid"), "invalid uuid");
        check(!DalaBleState.isValidUuid(""), "empty uuid");
        check(!DalaBleState.isValidUuid(null), "null uuid");

        check(DalaBleState.isValidDeviceId("AA:BB:CC:DD:EE:FF"), "valid device id");
        check(!DalaBleState.isValidDeviceId(""), "empty device id");
        check(!DalaBleState.isValidDeviceId("a"), "short device id");
        check(!DalaBleState.isValidDeviceId(null), "null device id");

        check("read_failed:status_133".equals(DalaBleState.gattStatusError(133, "read")), "gatt status error");
        check("discover_services_failed:status_257".equals(DalaBleState.gattStatusError(257, "discover_services")), "discover status error");
        check("connect_failed:status_8".equals(DalaBleState.gattStatusError(8, "connect")), "connect status error");
    }

    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError("DalaBleStateHarness: " + message);
    }
}
