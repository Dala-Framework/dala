package com.example.dala;

import java.util.ArrayList;
import java.util.List;

/** Pure-Java WiFi payload/scan state helpers (host-testable). */
final class DalaWifiState {
    static final class ScanState {
        boolean receiverRegistered;
        long generation;
        long activeGeneration;
    }

    static String escapeJson(String value) {
        if (value == null) return "";
        StringBuilder out = new StringBuilder(value.length() + 8);
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            switch (c) {
                case '\\': out.append("\\\\"); break;
                case '"': out.append("\\\""); break;
                case '\n': out.append("\\n"); break;
                case '\r': out.append("\\r"); break;
                case '\t': out.append("\\t"); break;
                default:
                    if (c < 0x20) out.append(String.format("\\u%04x", (int) c));
                    else out.append(c);
            }
        }
        return out.toString();
    }

    static String disconnectedInfoJson() {
        return "{\"connected\":false,\"ssid\":\"\",\"bssid\":\"\",\"ip\":\"\",\"rssi\":0}";
    }

    static String connectedInfoJson(String ssid, String bssid, String ip, int rssi) {
        return "{\"connected\":true,\"ssid\":\"" + escapeJson(ssid)
                + "\",\"bssid\":\"" + escapeJson(bssid)
                + "\",\"ip\":\"" + escapeJson(ip)
                + "\",\"rssi\":" + rssi + "}";
    }

    static String scanErrorJson(String error) {
        return "{\"error\":\"" + escapeJson(error) + "\"}";
    }

    static synchronized long startScan(ScanState state) {
        state.generation += 1;
        state.activeGeneration = state.generation;
        return state.activeGeneration;
    }

    static synchronized boolean shouldDeliverScan(ScanState state, long generation) {
        return state.activeGeneration == generation;
    }

    static synchronized boolean finishScan(ScanState state, long generation) {
        if (state.activeGeneration != generation) return false;
        state.activeGeneration = -1;
        return true;
    }

    static String buildScanResultsJson(List<String[]> networks) {
        // each entry: [ssid, bssid, rssi, security]
        StringBuilder out = new StringBuilder("[");
        if (networks != null) {
            for (int i = 0; i < networks.size(); i++) {
                String[] n = networks.get(i);
                if (i > 0) out.append(',');
                out.append("{\"ssid\":\"").append(escapeJson(n.length > 0 ? n[0] : ""))
                        .append("\",\"bssid\":\"").append(escapeJson(n.length > 1 ? n[1] : ""))
                        .append("\",\"rssi\":").append(n.length > 2 ? n[2] : "0")
                        .append(",\"security\":\"").append(escapeJson(n.length > 3 ? n[3] : ""))
                        .append("\"}");
            }
        }
        out.append(']');
        return out.toString();
    }
}
