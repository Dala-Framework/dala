package com.example.dala;

import java.io.File;
import java.math.BigInteger;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Host-JVM golden-vector harness for DalaBinaryProtocol. */
public final class DalaBinaryProtocolHarness {
    private DalaBinaryProtocolHarness() {}

    public static void main(String[] args) throws Exception {
        String dir = args.length > 0 ? args[0] : "priv/protocol/vectors";
        File[] files = new File(dir).listFiles((d, name) -> name.endsWith(".bin"));
        if (files == null || files.length == 0) {
            System.err.println("java protocol harness: no .bin vectors in " + dir);
            System.exit(1);
        }
        List<File> sorted = new ArrayList<>();
        for (File f : files) sorted.add(f);
        sorted.sort(Comparator.comparing(File::getName));

        int passed = 0;
        for (File binFile : sorted) {
            String filename = binFile.getName();
            String expectedName = filename.replace(".bin", ".expected.json");
            File expectedFile = new File(dir, expectedName);
            byte[] data = Files.readAllBytes(binFile.toPath());
            String expectedText = new String(Files.readAllBytes(expectedFile.toPath()), StandardCharsets.UTF_8);
            @SuppressWarnings("unchecked")
            Map<String, Object> expected = (Map<String, Object>) SimpleJson.parse(expectedText);
            String message = (String) expected.get("message");

            try {
                if ("full_tree".equals(message)) {
                    DalaBinaryProtocol.Node tree = DalaBinaryProtocol.decodeFullTree(data);
                    compareTree(tree, expected, filename);
                } else if ("patch_frame".equals(message)) {
                    String baseName = (String) expected.get("base");
                    byte[] baseData = Files.readAllBytes(new File(dir, baseName).toPath());
                    DalaBinaryProtocol.Node baseTree = DalaBinaryProtocol.decodeFullTree(baseData);
                    DalaBinaryProtocol.Node resultTree = DalaBinaryProtocol.applyPatches(baseTree, data);
                    Map<String, Object> resultExpected = new HashMap<>();
                    resultExpected.put("root_id", expected.get("result_root_id"));
                    resultExpected.put("nodes", expected.get("result_nodes"));
                    resultExpected.put("generation", expected.get("generation"));
                    compareTree(resultTree, resultExpected, filename + " (result)");

                    List<Map<String, Object>> ops = DalaBinaryProtocol.decodePatchFrame(data);
                    List<?> expectedOps = (List<?>) expected.get("ops");
                    if (ops.size() != expectedOps.size()) {
                        throw new AssertionError(filename + ": op count mismatch");
                    }
                    for (int i = 0; i < ops.size(); i++) {
                        String expectedOp = (String) ((Map<?, ?>) expectedOps.get(i)).get("op");
                        if (!expectedOp.equals(ops.get(i).get("op"))) {
                            throw new AssertionError(filename + ": op " + i + " name mismatch");
                        }
                    }
                } else if ("malformed".equals(message)) {
                    boolean rejected = false;
                    try {
                        if (filename.contains("stale_generation")) {
                            String baseName = (String) expected.get("base");
                            byte[] baseData = Files.readAllBytes(new File(dir, baseName).toPath());
                            DalaBinaryProtocol.Node baseTree = DalaBinaryProtocol.decodeFullTree(baseData);
                            DalaBinaryProtocol.applyPatches(baseTree, data);
                        } else if (filename.contains("unknown_opcode") || filename.contains("field_mask")) {
                            DalaBinaryProtocol.decodePatchFrame(data);
                        } else {
                            DalaBinaryProtocol.decodeFullTree(data);
                        }
                    } catch (DalaBinaryProtocol.ProtocolException err) {
                        rejected = true;
                    }
                    if (!rejected) {
                        throw new AssertionError(filename + ": malformed vector was accepted");
                    }
                } else {
                    throw new AssertionError(filename + ": unknown expected message " + message);
                }
                passed++;
            } catch (Throwable t) {
                System.err.println("java protocol harness failed on " + filename + ": " + t);
                System.exit(1);
            }
        }

        System.out.println("java protocol harness: " + passed + "/" + sorted.size() + " vectors passed");
    }

    private static void compareTree(DalaBinaryProtocol.Node root,
                                    Map<String, Object> expected,
                                    String filename) {
        BigInteger expectedRoot = (BigInteger) expected.get("root_id");
        if (!unsignedBig(root.id).equals(expectedRoot)) {
            throw new AssertionError(filename + ": root id mismatch");
        }
        if (expected.get("generation") != null) {
            BigInteger expectedGen = (BigInteger) expected.get("generation");
            if (!unsignedBig(root.generation).equals(expectedGen)) {
                throw new AssertionError(filename + ": generation mismatch: "
                        + Long.toUnsignedString(root.generation) + " vs " + expectedGen);
            }
        }

        Map<String, DalaBinaryProtocol.Node> byId = new HashMap<>();
        Map<String, String> parents = new HashMap<>();
        flatten(root, null, byId, parents);

        List<?> expectedNodes = (List<?>) expected.get("nodes");
        if (byId.size() != expectedNodes.size()) {
            throw new AssertionError(filename + ": node count mismatch");
        }

        for (Object obj : expectedNodes) {
            @SuppressWarnings("unchecked")
            Map<String, Object> exp = (Map<String, Object>) obj;
            String id = ((BigInteger) exp.get("id")).toString();
            DalaBinaryProtocol.Node actual = byId.get(id);
            if (actual == null) {
                throw new AssertionError(filename + ": missing node " + id);
            }
            if (!DalaProtocol.kindName(actual.kind).equals(exp.get("kind"))) {
                throw new AssertionError(filename + ": node " + id + " kind mismatch");
            }
            if (!unsignedBig(actual.layoutHash).equals(exp.get("layout_hash"))) {
                throw new AssertionError(filename + ": node " + id + " layout_hash mismatch");
            }
            Object expParent = exp.get("parent");
            String actualParent = parents.get(id);
            if (expParent == null) {
                if (actualParent != null) {
                    throw new AssertionError(filename + ": node " + id + " parent mismatch");
                }
            } else if (!((BigInteger) expParent).toString().equals(actualParent)) {
                throw new AssertionError(filename + ": node " + id + " parent mismatch");
            }

            List<?> expChildren = (List<?>) exp.get("children");
            if (expChildren.size() != actual.children.size()) {
                throw new AssertionError(filename + ": node " + id + " children count mismatch");
            }
            for (int i = 0; i < expChildren.size(); i++) {
                if (!((BigInteger) expChildren.get(i)).toString()
                        .equals(Long.toUnsignedString(actual.children.get(i).id))) {
                    throw new AssertionError(filename + ": node " + id + " child mismatch");
                }
            }

            List<?> expEvents = (List<?>) exp.get("events");
            if (expEvents == null) expEvents = new ArrayList<>();
            if (expEvents.size() != actual.events.size()) {
                throw new AssertionError(filename + ": node " + id + " events count mismatch");
            }
            for (int i = 0; i < expEvents.size(); i++) {
                Map<?, ?> expEvent = (Map<?, ?>) expEvents.get(i);
                DalaBinaryProtocol.EventBinding actualEvent = actual.events.get(i);
                if (!DalaProtocol.eventKindName(actualEvent.kind).equals(expEvent.get("kind"))) {
                    throw new AssertionError(filename + ": node " + id + " event kind mismatch");
                }
                BigInteger expReg = (BigInteger) expEvent.get("reg_id");
                if (!unsignedBig(actualEvent.regId).equals(expReg)) {
                    throw new AssertionError(filename + ": node " + id + " event reg_id mismatch");
                }
            }

            @SuppressWarnings("unchecked")
            Map<String, Object> expProps = (Map<String, Object>) exp.get("props");
            if (expProps.size() != actual.props.size()) {
                throw new AssertionError(filename + ": node " + id + " prop count mismatch");
            }
            for (Map.Entry<Integer, Object> entry : actual.props.entrySet()) {
                int tag = entry.getKey();
                String name = DalaProtocol.fieldName(tag);
                if (!expProps.containsKey(name)) {
                    throw new AssertionError(filename + ": node " + id + " unexpected prop " + name);
                }
                Object expectedValue = expProps.get(name);
                Object actualValue = entry.getValue();
                if (tag >= DalaProtocol.FIELD_OPTIONS && tag <= DalaProtocol.FIELD_TRAILING_ACTIONS) {
                    if (!(actualValue instanceof String) || ((String) actualValue).isEmpty()) {
                        throw new AssertionError(filename + ": node " + id + " invalid JSON prop " + name);
                    }
                    continue;
                }
                if (!valuesEqual(actualValue, expectedValue)) {
                    throw new AssertionError(filename + ": node " + id + " prop " + name
                            + " mismatch: " + actualValue + " vs " + expectedValue);
                }
            }
        }
    }

    private static void flatten(DalaBinaryProtocol.Node node, String parentId,
                                Map<String, DalaBinaryProtocol.Node> byId,
                                Map<String, String> parents) {
        String id = Long.toUnsignedString(node.id);
        byId.put(id, node);
        parents.put(id, parentId);
        for (DalaBinaryProtocol.Node child : node.children) {
            flatten(child, id, byId, parents);
        }
    }

    private static BigInteger unsignedBig(long value) {
        return new BigInteger(Long.toUnsignedString(value));
    }

    private static boolean valuesEqual(Object actual, Object expected) {
        if (actual instanceof Boolean || expected instanceof Boolean) {
            return actual.equals(expected);
        }
        if (actual instanceof String || expected instanceof String) {
            return actual.equals(expected);
        }
        if (actual instanceof Number && expected instanceof Number) {
            if (expected instanceof BigInteger) {
                if (actual instanceof Float || actual instanceof Double) {
                    return false;
                }
                return new BigInteger(actual.toString()).equals(expected);
            }
            return Math.abs(((Number) actual).doubleValue() - ((Number) expected).doubleValue()) < 1e-5;
        }
        return actual.equals(expected);
    }

    /** Minimal JSON parser for expected fixtures (objects/arrays/strings/numbers/bool/null). */
    private static final class SimpleJson {
        private final String s;
        private int i = 0;

        private SimpleJson(String s) {
            this.s = s;
        }

        static Object parse(String s) {
            SimpleJson p = new SimpleJson(s);
            Object value = p.value();
            p.ws();
            if (p.i != s.length()) throw new IllegalArgumentException("trailing json");
            return value;
        }

        private void ws() {
            while (i < s.length() && Character.isWhitespace(s.charAt(i))) i++;
        }

        private Object value() {
            ws();
            if (i >= s.length()) throw new IllegalArgumentException("unexpected json end");
            char c = s.charAt(i);
            if (c == '{') return object();
            if (c == '[') return array();
            if (c == '"') return string();
            if (s.startsWith("true", i)) { i += 4; return Boolean.TRUE; }
            if (s.startsWith("false", i)) { i += 5; return Boolean.FALSE; }
            if (s.startsWith("null", i)) { i += 4; return null; }
            return number();
        }

        private Map<String, Object> object() {
            Map<String, Object> map = new HashMap<>();
            i++;
            ws();
            if (s.charAt(i) == '}') { i++; return map; }
            while (true) {
                ws();
                String key = string();
                ws();
                if (s.charAt(i++) != ':') throw new IllegalArgumentException("expected :");
                map.put(key, value());
                ws();
                char c = s.charAt(i++);
                if (c == '}') return map;
                if (c != ',') throw new IllegalArgumentException("expected ,");
            }
        }

        private List<Object> array() {
            List<Object> list = new ArrayList<>();
            i++;
            ws();
            if (s.charAt(i) == ']') { i++; return list; }
            while (true) {
                list.add(value());
                ws();
                char c = s.charAt(i++);
                if (c == ']') return list;
                if (c != ',') throw new IllegalArgumentException("expected ,");
            }
        }

        private String string() {
            if (s.charAt(i++) != '"') throw new IllegalArgumentException("expected string");
            StringBuilder sb = new StringBuilder();
            while (true) {
                char c = s.charAt(i++);
                if (c == '"') return sb.toString();
                if (c == '\\') {
                    char esc = s.charAt(i++);
                    switch (esc) {
                        case '"': sb.append('"'); break;
                        case '\\': sb.append('\\'); break;
                        case '/': sb.append('/'); break;
                        case 'b': sb.append('\b'); break;
                        case 'f': sb.append('\f'); break;
                        case 'n': sb.append('\n'); break;
                        case 'r': sb.append('\r'); break;
                        case 't': sb.append('\t'); break;
                        case 'u':
                            sb.append((char) Integer.parseInt(s.substring(i, i + 4), 16));
                            i += 4;
                            break;
                        default: throw new IllegalArgumentException("bad escape");
                    }
                } else {
                    sb.append(c);
                }
            }
        }

        private Object number() {
            int start = i;
            while (i < s.length()) {
                char c = s.charAt(i);
                if ((c >= '0' && c <= '9') || c == '-' || c == '+' || c == '.'
                        || c == 'e' || c == 'E') {
                    i++;
                } else {
                    break;
                }
            }
            String token = s.substring(start, i);
            if (token.contains(".") || token.contains("e") || token.contains("E")) {
                return Double.parseDouble(token);
            }
            return new BigInteger(token);
        }
    }
}
