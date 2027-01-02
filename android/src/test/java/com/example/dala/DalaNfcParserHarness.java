package com.example.dala;

public final class DalaNfcParserHarness {
    private DalaNfcParserHarness() {}

    public static void main(String[] args) {
        testParsing();
        testLifecycle();
        System.out.println("java nfc parser harness: passed");
    }

    private static void testParsing() {
        // URI record: 0x04 = https:// + "example.com"
        byte[] uri = new byte[] {0x04, 'e','x','a','m','p','l','e','.','c','o','m'};
        check("https://example.com".equals(DalaNfcParser.parseUriRecord(uri)), "uri parse");
        check("https://example.com".equals(DalaNfcParser.parsePayload("U", uri)), "uri payload");

        // Text record: status byte (UTF-8, lang len 2) + "en" + "Hello"
        byte[] text = new byte[] {0x02, 'e','n','H','e','l','l','o'};
        check("Hello".equals(DalaNfcParser.parseTextRecord(text)), "text parse");
        check("Hello".equals(DalaNfcParser.parsePayload("T", text)), "text payload");

        // Empty/malformed
        check("".equals(DalaNfcParser.parsePayload("T", new byte[0])), "empty payload");
        check("".equals(DalaNfcParser.parsePayload("T", null)), "null payload");
        check("05".equals(DalaNfcParser.parseTextRecord(new byte[] {0x05})), "truncated text falls back to hex");
        check("".equals(DalaNfcParser.parseUriRecord(new byte[0])), "empty uri");

        // Fallback bytes
        check(DalaNfcParser.hexFallback(new byte[] {0x0A, (byte)0xFF}).equals("0aff"), "hex fallback");
    }

    private static void testLifecycle() {
        DalaNfcParser.ScanState state = new DalaNfcParser.ScanState();
        check(DalaNfcParser.start(state), "first start");
        check(!DalaNfcParser.start(state), "second start already scanning");
        check(DalaNfcParser.stop(state), "stop scanning");
        check(!DalaNfcParser.stop(state), "stop idempotent");
        check(DalaNfcParser.start(state), "start after stop");
    }

    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError("DalaNfcParserHarness: " + message);
    }
}
