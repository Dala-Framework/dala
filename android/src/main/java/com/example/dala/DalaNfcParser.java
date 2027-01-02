package com.example.dala;

import java.nio.charset.StandardCharsets;
import java.util.Arrays;

/** Pure-Java NDEF payload parsing/lifecycle helpers (host-testable). */
final class DalaNfcParser {
    static final class ScanState {
        boolean scanning;
    }

    static synchronized boolean start(ScanState state) {
        boolean was = state.scanning;
        state.scanning = true;
        return !was;
    }

    static synchronized boolean stop(ScanState state) {
        boolean was = state.scanning;
        state.scanning = false;
        return was;
    }

    static String parseTextRecord(byte[] payload) {
        if (payload == null || payload.length == 0) return "";
        int status = payload[0] & 0xFF;
        int langLen = status & 0x3F;
        boolean utf16 = (status & 0x80) != 0;
        int start = 1 + langLen;
        if (start < 0 || start > payload.length) return hexFallback(payload);
        byte[] textBytes = Arrays.copyOfRange(payload, start, payload.length);
        try {
            return new String(textBytes, utf16 ? StandardCharsets.UTF_16 : StandardCharsets.UTF_8);
        } catch (Exception e) {
            return hexFallback(textBytes);
        }
    }

    static String parseUriRecord(byte[] payload) {
        if (payload == null || payload.length == 0) return "";
        int prefixCode = payload[0] & 0xFF;
        String prefix = uriPrefix(prefixCode);
        byte[] uriBytes = Arrays.copyOfRange(payload, 1, payload.length);
        String uri;
        try {
            uri = new String(uriBytes, StandardCharsets.UTF_8);
        } catch (Exception e) {
            uri = hexFallback(uriBytes);
        }
        return prefix + uri;
    }

    static String parsePayload(String type, byte[] payload) {
        if (payload == null) return "";
        if ("T".equals(type)) return parseTextRecord(payload);
        if ("U".equals(type)) return parseUriRecord(payload);
        if (payload.length == 0) return "";
        try {
            String utf8 = new String(payload, StandardCharsets.UTF_8);
            // If it contains replacement chars we can't detect easily; keep simple.
            return utf8;
        } catch (Exception e) {
            return hexFallback(payload);
        }
    }

    static String hexFallback(byte[] bytes) {
        if (bytes == null || bytes.length == 0) return "";
        StringBuilder out = new StringBuilder(bytes.length * 2);
        for (byte b : bytes) out.append(String.format("%02x", b & 0xFF));
        return out.toString();
    }

    private static String uriPrefix(int code) {
        switch (code) {
            case 0x01: return "http://www.";
            case 0x02: return "https://www.";
            case 0x03: return "http://";
            case 0x04: return "https://";
            case 0x05: return "tel:";
            case 0x06: return "mailto:";
            default: return "";
        }
    }
}
