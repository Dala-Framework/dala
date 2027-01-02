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
                    String actualErrorKind = null;
                    try {
                        if (filename.contains("stale_generation")) {
                            String baseName = (String) expected.get("base");
                            byte[] baseData = Files.readAllBytes(new File(dir, baseName).toPath());
                            DalaBinaryProtocol.Node baseTree = DalaBinaryProtocol.decodeFullTree(baseData);
                            DalaBinaryProtocol.applyPatches(baseTree, data);
                        } else if (expected.get("base") != null) {
                            String baseName = (String) expected.get("base");
                            byte[] baseData = Files.readAllBytes(new File(dir, baseName).toPath());
                            DalaBinaryProtocol.Node baseTree = DalaBinaryProtocol.decodeFullTree(baseData);
                            List<String> before = scalarSignature(baseTree);
                            try {
                                DalaBinaryProtocol.applyPatches(baseTree, data);
                            } catch (DalaBinaryProtocol.ProtocolException err) {
                                if (!before.equals(scalarSignature(baseTree))) {
                                    throw new AssertionError(
                                            filename + ": failed patch mutated retained tree");
                                }
                                throw err;
                            }
                        } else if (filename.contains("unknown_opcode") || filename.contains("field_mask")) {
                            DalaBinaryProtocol.decodePatchFrame(data);
                        } else {
                            DalaBinaryProtocol.decodeFullTree(data);
                        }
                    } catch (DalaBinaryProtocol.ProtocolException err) {
                        rejected = true;
                        actualErrorKind = err.errorKind();
                    }
                    if (!rejected) {
                        throw new AssertionError(filename + ": malformed vector was accepted");
                    }
                    String expectedErrorKind = (String) expected.get("error_kind");
                    if (isStructuredScalarError(expectedErrorKind)
                            && !expectedErrorKind.equals(actualErrorKind)) {
                        throw new AssertionError(filename + ": error kind mismatch: expected "
                                + expectedErrorKind + " got " + actualErrorKind);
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

        runScalarProtocolTests(dir);
        System.out.println("java protocol harness: " + passed + "/" + sorted.size() + " vectors passed");
    }

    private static void runScalarProtocolTests(String dir) throws Exception {
        File dirFile = new File(dir);
        byte[] fullBytes = Files.readAllBytes(
                new File(dirFile, "full_tree_scalar_values_v5.bin").toPath());
        DalaBinaryProtocol.Node fullTree = DalaBinaryProtocol.decodeFullTree(fullBytes);
        List<DalaBinaryProtocol.ScalarValue> scalars = new ArrayList<>();
        List<DalaBinaryProtocol.Node> nodes = DalaComposeModel.flatten(fullTree);
        for (DalaBinaryProtocol.Node node : nodes) {
            DalaBinaryProtocol.ScalarValue scalar = DalaComposeModel.scalarProp(
                    node, DalaProtocol.FIELD_VALUE);
            if (scalar != null) scalars.add(scalar);
        }
        check(scalars.contains(DalaBinaryProtocol.ScalarValue.ofString("")), "empty string scalar");
        check(scalars.contains(DalaBinaryProtocol.ScalarValue.ofString("héllo ✓")),
                "UTF-8 string scalar");
        check(scalars.contains(DalaBinaryProtocol.ScalarValue.ofBool(true)), "true bool scalar");
        check(scalars.contains(DalaBinaryProtocol.ScalarValue.ofBool(false)), "false bool scalar");
        check(scalars.contains(DalaBinaryProtocol.ScalarValue.ofInt64(-42)), "negative int64 scalar");
        check(scalars.contains(DalaBinaryProtocol.ScalarValue.ofInt64(5_000_000_000L)),
                "large int64 scalar");
        check(scalars.contains(DalaBinaryProtocol.ScalarValue.ofFloat64(2.5)), "float64 scalar");

        DalaBinaryProtocol.Node stringNode = findNodeWithScalar(
                fullTree, DalaBinaryProtocol.ScalarValue.ofString("héllo ✓"));
        check(DalaComposeModel.scalarString(
                stringNode, DalaProtocol.FIELD_VALUE, "missing").equals("héllo ✓"),
                "scalarString accessor");
        check(DalaComposeModel.stringProp(
                stringNode, DalaProtocol.FIELD_VALUE, "missing").equals("héllo ✓"),
                "stringProp scalar accessor");
        DalaBinaryProtocol.Node boolNode = findNodeWithScalar(
                fullTree, DalaBinaryProtocol.ScalarValue.ofBool(true));
        check(DalaComposeModel.scalarBool(boolNode, DalaProtocol.FIELD_VALUE, false),
                "scalarBool accessor");
        DalaBinaryProtocol.Node intNode = findNodeWithScalar(
                fullTree, DalaBinaryProtocol.ScalarValue.ofInt64(-42));
        check(DalaComposeModel.scalarLong(intNode, DalaProtocol.FIELD_VALUE, 0L) == -42L,
                "scalarLong accessor");
        DalaBinaryProtocol.Node floatNode = findNodeWithScalar(
                fullTree, DalaBinaryProtocol.ScalarValue.ofFloat64(2.5));
        check(DalaComposeModel.scalarDouble(floatNode, DalaProtocol.FIELD_VALUE, 0.0) == 2.5,
                "scalarDouble accessor");
        check(DalaComposeModel.numberProp(floatNode, DalaProtocol.FIELD_VALUE, 0.0) == 2.5,
                "numberProp scalar accessor");

        // Typed accessors must not silently coerce to a different scalar kind.
        check(DalaComposeModel.scalarString(boolNode, DalaProtocol.FIELD_VALUE, "fallback")
                .equals("fallback"), "scalarString rejects bool kind");
        check(!DalaComposeModel.scalarBool(stringNode, DalaProtocol.FIELD_VALUE, false),
                "scalarBool rejects string kind");

        byte[] baseBytes = Files.readAllBytes(
                new File(dirFile, "patch_scalar_base_v5.bin").toPath());
        byte[] patchBytes = Files.readAllBytes(
                new File(dirFile, "patch_scalar_v5.bin").toPath());
        DalaBinaryProtocol.Node baseTree = DalaBinaryProtocol.decodeFullTree(baseBytes);
        DalaBinaryProtocol.Node patched = DalaBinaryProtocol.applyPatches(baseTree, patchBytes);
        List<DalaBinaryProtocol.ScalarValue> patchedScalars = collectScalars(patched);
        check(patchedScalars.contains(DalaBinaryProtocol.ScalarValue.ofBool(true)),
                "patch string -> bool");
        check(patchedScalars.contains(DalaBinaryProtocol.ScalarValue.ofString("patched")),
                "patch bool -> string");
        check(patchedScalars.contains(DalaBinaryProtocol.ScalarValue.ofFloat64(2.5)),
                "patch int64 -> float64");
        check(patchedScalars.contains(DalaBinaryProtocol.ScalarValue.ofInt64(-42)),
                "patch float64 -> int64");

        String[][] malformedCases = {
            {"malformed_scalar_marker_v5", "invalid_scalar_marker"},
            {"malformed_scalar_width_v5", "invalid_scalar_width"},
            {"malformed_scalar_bool_v5", "invalid_scalar_bool"},
            {"malformed_scalar_utf8_v5", "invalid_utf8"},
            {"malformed_scalar_non_finite_v5", "non_finite_float"},
        };
        for (String[] testCase : malformedCases) {
            byte[] malformed = Files.readAllBytes(
                    new File(dirFile, testCase[0] + ".bin").toPath());
            String actualKind = null;
            try {
                DalaBinaryProtocol.decodeFullTree(malformed);
            } catch (DalaBinaryProtocol.ProtocolException err) {
                actualKind = err.errorKind();
            }
            check(testCase[1].equals(actualKind), testCase[0] + " structured error kind");
        }

        byte[] malformedPatch = Files.readAllBytes(
                new File(dirFile, "malformed_scalar_patch_v5.bin").toPath());
        List<String> baseSignatureBefore = scalarSignature(baseTree);
        List<DalaBinaryProtocol.ScalarValue> baseScalarsBefore = collectScalars(baseTree);
        String patchErrorKind = null;
        try {
            DalaBinaryProtocol.applyPatches(baseTree, malformedPatch);
        } catch (DalaBinaryProtocol.ProtocolException err) {
            patchErrorKind = err.errorKind();
        }
        check("invalid_scalar_marker".equals(patchErrorKind),
                "malformed scalar patch structured error kind");
        check(baseSignatureBefore.equals(scalarSignature(baseTree)),
                "failed scalar patch leaves retained tree unchanged");
        check(baseScalarsBefore.equals(collectScalars(baseTree)),
                "failed scalar patch leaves retained scalar values intact");
    }

    private static DalaBinaryProtocol.Node findNodeWithScalar(
            DalaBinaryProtocol.Node root, DalaBinaryProtocol.ScalarValue expected) {
        for (DalaBinaryProtocol.Node node : DalaComposeModel.flatten(root)) {
            Object value = node.props.get(DalaProtocol.FIELD_VALUE);
            if (expected.equals(value)) return node;
        }
        throw new AssertionError("node with scalar " + expected + " not found");
    }

    private static List<DalaBinaryProtocol.ScalarValue> collectScalars(
            DalaBinaryProtocol.Node root) {
        List<DalaBinaryProtocol.ScalarValue> out = new ArrayList<>();
        for (DalaBinaryProtocol.Node node : DalaComposeModel.flatten(root)) {
            Object value = node.props.get(DalaProtocol.FIELD_VALUE);
            if (value instanceof DalaBinaryProtocol.ScalarValue) {
                out.add((DalaBinaryProtocol.ScalarValue) value);
            }
        }
        return out;
    }

    private static List<String> scalarSignature(DalaBinaryProtocol.Node root) {
        List<String> out = new ArrayList<>();
        for (DalaBinaryProtocol.Node node : DalaComposeModel.flatten(root)) {
            Object value = node.props.get(DalaProtocol.FIELD_VALUE);
            if (value instanceof DalaBinaryProtocol.ScalarValue) {
                DalaBinaryProtocol.ScalarValue scalar =
                        (DalaBinaryProtocol.ScalarValue) value;
                out.add(Long.toUnsignedString(node.id) + ":" + scalar.kindName()
                        + ":" + scalar);
            }
        }
        return out;
    }

    private static boolean isStructuredScalarError(String kind) {
        return "invalid_scalar_marker".equals(kind)
                || "invalid_scalar_width".equals(kind)
                || "invalid_scalar_bool".equals(kind)
                || "invalid_utf8".equals(kind)
                || "non_finite_float".equals(kind);
    }

    private static void check(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
    }

    private static boolean scalarMatches(
            DalaBinaryProtocol.ScalarValue scalar, Object expected) {
        switch (scalar.kind()) {
            case STRING:
                return expected instanceof String && scalar.asString().equals(expected);
            case BOOL:
                return expected instanceof Boolean && scalar.asBool() == (Boolean) expected;
            case INT64:
                return expected instanceof BigInteger
                        && BigInteger.valueOf(scalar.asInt64()).equals(expected);
            case FLOAT64:
                return expected instanceof Number && !(expected instanceof BigInteger)
                        && Math.abs(scalar.asFloat64() - ((Number) expected).doubleValue())
                                < 1e-9;
            default:
                return false;
        }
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
            Map<String, Object> expScalarKinds =
                    exp.get("scalar_kinds") instanceof Map
                            ? (Map<String, Object>) exp.get("scalar_kinds")
                            : new HashMap<>();
            Object actualScalar = actual.props.get(DalaProtocol.FIELD_VALUE);
            if (actualScalar != null) {
                if (!(actualScalar instanceof DalaBinaryProtocol.ScalarValue)) {
                    throw new AssertionError(filename + ": node " + id + " tag 25 not typed");
                }
                String expectedKind = (String) expScalarKinds.get("value");
                String actualKind = ((DalaBinaryProtocol.ScalarValue) actualScalar).kindName();
                if (!actualKind.equals(expectedKind)) {
                    throw new AssertionError(filename + ": node " + id + " scalar kind mismatch: "
                            + actualKind + " vs " + expectedKind);
                }
            } else if (expScalarKinds.containsKey("value")) {
                throw new AssertionError(filename + ": node " + id + " missing scalar kind");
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
                if (tag == DalaProtocol.FIELD_VALUE) {
                    if (!(actualValue instanceof DalaBinaryProtocol.ScalarValue)
                            || !scalarMatches(
                                    (DalaBinaryProtocol.ScalarValue) actualValue, expectedValue)) {
                        throw new AssertionError(filename + ": node " + id + " scalar prop "
                                + name + " mismatch: " + actualValue + " vs " + expectedValue);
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
