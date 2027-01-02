package com.example.dala;

public final class DalaMotionStateHarness {
    private DalaMotionStateHarness() {}

    public static void main(String[] args) {
        testSnapshotSelectionAndStop();
        System.out.println("java motion state harness: passed");
    }

    private static void testSnapshotSelectionAndStop() {
        DalaMotionState.State state = new DalaMotionState.State();
        DalaMotionState.start(state, true, false, 50);
        DalaMotionState.updateAccel(state, 1f, 2f, 3f);
        DalaMotionState.updateGyro(state, 9f, 8f, 7f);
        DalaMotionState.Sample s = DalaMotionState.snapshot(state, 1234L);
        check(s.ax == 1f && s.ay == 2f && s.az == 3f, "accel selected");
        check(s.gx == 0f && s.gy == 0f && s.gz == 0f, "gyro zeroed when not requested");
        check(s.timestampMs == 1234L, "timestamp");
        check(state.intervalMs == 50, "interval honored");

        DalaMotionState.start(state, false, true, 0);
        DalaMotionState.Sample s2 = DalaMotionState.snapshot(state, 5678L);
        check(s2.ax == 0f && s2.ay == 0f && s2.az == 0f, "accel zeroed");
        check(s2.gx == 9f && s2.gy == 8f && s2.gz == 7f, "gyro selected");
        check(state.intervalMs == 100, "default interval");

        check(DalaMotionState.stop(state), "stop running");
        check(!state.running, "not running");
        check(!DalaMotionState.stop(state), "stop idempotent");
        DalaMotionState.Sample s3 = DalaMotionState.snapshot(state, 9999L);
        check(s3.ax == 0f && s3.gx == 0f && s3.timestampMs == 9999L, "stopped snapshot zeroed");
    }

    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError("DalaMotionStateHarness: " + message);
    }
}
