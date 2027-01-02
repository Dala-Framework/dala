package com.example.dala;

import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;

/** Pure-Java BLE scan/operation state decisions (host-testable). */
final class DalaBleState {
    static final class ScanState {
        boolean scanning;
        long generation;
        long activeGeneration;
    }

    static final class NotificationState {
        final Map<String, Integer> lastPayloadHash = new HashMap<>();
    }

    static synchronized long startScan(ScanState state) {
        state.generation += 1;
        state.scanning = true;
        state.activeGeneration = state.generation;
        return state.activeGeneration;
    }

    static synchronized boolean shouldStopForTimeout(ScanState state, long generation) {
        return state.scanning && state.activeGeneration == generation;
    }

    static synchronized boolean stopScan(ScanState state) {
        if (!state.scanning) return false;
        state.scanning = false;
        state.activeGeneration = -1;
        return true;
    }

    static synchronized boolean isCurrentScan(ScanState state, long generation) {
        return state.scanning && state.activeGeneration == generation;
    }

    static boolean isValidUuid(String value) {
        if (value == null || value.trim().isEmpty()) return false;
        try {
            UUID.fromString(value);
            return true;
        } catch (IllegalArgumentException e) {
            return false;
        }
    }

    static boolean isValidDeviceId(String value) {
        if (value == null) return false;
        String v = value.trim();
        return v.length() >= 4 && v.length() <= 64;
    }

    static String gattStatusError(int status, String operation) {
        return operation + "_failed:status_" + status;
    }

    static String normalizeAdapterState(int state) {
        switch (state) {
            case 10: return "powered_off"; // STATE_OFF
            case 11: return "turning_on";
            case 12: return "powered_on"; // STATE_ON
            case 13: return "turning_off";
            default: return "unknown";
        }
    }

    static synchronized boolean shouldEmitNotification(NotificationState state, String deviceId,
                                                       String serviceUuid, String characteristicUuid,
                                                       byte[] value) {
        String key = String.valueOf(deviceId) + "|" + String.valueOf(serviceUuid) + "|"
                + String.valueOf(characteristicUuid);
        int hash = Arrays.hashCode(value == null ? new byte[0] : value);
        Integer previous = state.lastPayloadHash.get(key);
        if (previous != null && previous.intValue() == hash) {
            return false;
        }
        state.lastPayloadHash.put(key, Integer.valueOf(hash));
        return true;
    }

    static synchronized void clearNotifications(NotificationState state, String deviceId) {
        if (deviceId == null) {
            state.lastPayloadHash.clear();
            return;
        }
        String prefix = deviceId + "|";
        state.lastPayloadHash.keySet().removeIf(key -> key.startsWith(prefix));
    }

    static String validateCharacteristicArgs(String deviceId, String serviceUuid,
                                             String characteristicUuid) {
        if (!isValidDeviceId(deviceId)) return "invalid_device_id";
        if (!isValidUuid(serviceUuid) || !isValidUuid(characteristicUuid)) return "invalid_uuid";
        return null;
    }
}
