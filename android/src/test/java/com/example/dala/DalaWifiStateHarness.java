package com.example.dala;

import java.util.ArrayList;
import java.util.List;

/** Host-JVM tests for WiFi payload/scan helpers. */
public final class DalaWifiStateHarness {
    private DalaWifiStateHarness() {}

    public static void main(String[] args) {
        testEscapingAndPayloads();
        testScanStateDecisions();
        System.out.println("java wifi state harness: passed");
    }

    private static void testEscapingAndPayloads() {
        check(DalaWifiState.disconnectedInfoJson().equals(
                "{\"connected\":false,\"ssid\":\"\",\"bssid\":\"\",\"ip\":\"\",\"rssi\":0}"),
                "disconnected map");
        String json = DalaWifiState.connectedInfoJson("My\"Net\\", "aa:bb", "1.2.3.4", -40);
        check(json.contains("\"ssid\":\"My\\\"Net\\\\\""), "ssid escaped");
        check(json.contains("\"bssid\":\"aa:bb\""), "bssid present");
        check(json.contains("\"ip\":\"1.2.3.4\""), "ip present");
        check(json.contains("\"rssi\":-40"), "rssi present");

        List<String[]> rows = new ArrayList<>();
        rows.add(new String[] {"A\"B", "00:11", "-10", "WPA2"});
        String scan = DalaWifiState.buildScanResultsJson(rows);
        check(scan.contains("\"ssid\":\"A\\\"B\""), "scan ssid escaped");
        check(scan.contains("\"security\":\"WPA2\""), "scan security");
        check(DalaWifiState.scanErrorJson("scan_failed").equals("{\"error\":\"scan_failed\"}"), "scan error json");
    }

    private static void testScanStateDecisions() {
        DalaWifiState.ScanState state = new DalaWifiState.ScanState();
        long g1 = DalaWifiState.startScan(state);
        check(DalaWifiState.shouldDeliverScan(state, g1), "current scan delivers");
        long g2 = DalaWifiState.startScan(state);
        check(!DalaWifiState.shouldDeliverScan(state, g1), "old scan ignored");
        check(DalaWifiState.shouldDeliverScan(state, g2), "new scan delivers");
        check(DalaWifiState.finishScan(state, g2), "finish current scan");
        check(!DalaWifiState.finishScan(state, g2), "finish is one-shot");
        check(!DalaWifiState.shouldDeliverScan(state, g2), "finished scan not deliverable");
    }

    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError("DalaWifiStateHarness: " + message);
    }
}
