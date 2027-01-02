package com.example.dala;

/** Pure-Java motion sampling state (host-testable). */
final class DalaMotionState {
    static final class State {
        boolean running;
        boolean wantAccel;
        boolean wantGyro;
        int intervalMs = 100;
        long lastTimestampMs;
        float ax, ay, az;
        float gx, gy, gz;
    }

    static final class Sample {
        final float ax, ay, az, gx, gy, gz;
        final long timestampMs;
        Sample(float ax, float ay, float az, float gx, float gy, float gz, long timestampMs) {
            this.ax = ax; this.ay = ay; this.az = az;
            this.gx = gx; this.gy = gy; this.gz = gz;
            this.timestampMs = timestampMs;
        }
    }

    static synchronized void start(State state, boolean accel, boolean gyro, int intervalMs) {
        state.running = true;
        state.wantAccel = accel;
        state.wantGyro = gyro;
        state.intervalMs = intervalMs <= 0 ? 100 : intervalMs;
    }

    static synchronized boolean stop(State state) {
        if (!state.running) {
            state.wantAccel = false;
            state.wantGyro = false;
            return false;
        }
        state.running = false;
        state.wantAccel = false;
        state.wantGyro = false;
        state.ax = state.ay = state.az = 0f;
        state.gx = state.gy = state.gz = 0f;
        state.lastTimestampMs = 0;
        return true;
    }

    static synchronized void updateAccel(State state, float x, float y, float z) {
        state.ax = x; state.ay = y; state.az = z;
    }

    static synchronized void updateGyro(State state, float x, float y, float z) {
        state.gx = x; state.gy = y; state.gz = z;
    }

    static synchronized Sample snapshot(State state, long timestampMs) {
        float ax = state.wantAccel ? state.ax : 0f;
        float ay = state.wantAccel ? state.ay : 0f;
        float az = state.wantAccel ? state.az : 0f;
        float gx = state.wantGyro ? state.gx : 0f;
        float gy = state.wantGyro ? state.gy : 0f;
        float gz = state.wantGyro ? state.gz : 0f;
        state.lastTimestampMs = timestampMs;
        return new Sample(ax, ay, az, gx, gy, gz, timestampMs);
    }
}
