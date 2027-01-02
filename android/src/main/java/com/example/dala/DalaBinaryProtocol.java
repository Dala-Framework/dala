package com.example.dala;

import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.CharsetDecoder;
import java.nio.charset.CodingErrorAction;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Pure-Java decoder/validator/applier for Dala binary protocol v5.
 *
 * Keeps no Android framework dependencies so it can be compiled and exercised
 * by a host JVM golden-vector harness as well as on-device.
 */
public final class DalaBinaryProtocol {
    private DalaBinaryProtocol() {}

    public static final class ProtocolException extends Exception {
        private static final long serialVersionUID = 1L;
        private final String errorKind;

        public ProtocolException(String message) {
            this(null, message);
        }

        public ProtocolException(String errorKind, String message) {
            super(message);
            this.errorKind = errorKind;
        }

        /** Structured error kind used by vector expectations, or null for generic errors. */
        public String errorKind() {
            return errorKind;
        }
    }

    /** Immutable typed value for property tag 25 (`value` / `selected_value`). */
    public static final class ScalarValue {
        public enum Kind {
            STRING("string"),
            BOOL("bool"),
            INT64("int64"),
            FLOAT64("float64");

            private final String wireName;

            Kind(String wireName) {
                this.wireName = wireName;
            }

            public String wireName() {
                return wireName;
            }
        }

        private final Kind kind;
        private final String stringValue;
        private final boolean boolValue;
        private final long int64Value;
        private final double float64Value;

        private ScalarValue(Kind kind, String stringValue, boolean boolValue,
                            long int64Value, double float64Value) {
            this.kind = kind;
            this.stringValue = stringValue;
            this.boolValue = boolValue;
            this.int64Value = int64Value;
            this.float64Value = float64Value;
        }

        public static ScalarValue ofString(String value) {
            if (value == null) throw new IllegalArgumentException("scalar string is null");
            return new ScalarValue(Kind.STRING, value, false, 0L, 0.0);
        }

        public static ScalarValue ofBool(boolean value) {
            return new ScalarValue(Kind.BOOL, null, value, 0L, 0.0);
        }

        public static ScalarValue ofInt64(long value) {
            return new ScalarValue(Kind.INT64, null, false, value, 0.0);
        }

        public static ScalarValue ofFloat64(double value) {
            if (Double.isNaN(value) || Double.isInfinite(value)) {
                throw new IllegalArgumentException("scalar float must be finite");
            }
            return new ScalarValue(Kind.FLOAT64, null, false, 0L, value);
        }

        public Kind kind() {
            return kind;
        }

        public String kindName() {
            return kind.wireName();
        }

        public boolean isString() {
            return kind == Kind.STRING;
        }

        public boolean isBool() {
            return kind == Kind.BOOL;
        }

        public boolean isInt64() {
            return kind == Kind.INT64;
        }

        public boolean isFloat64() {
            return kind == Kind.FLOAT64;
        }

        public String asString() {
            if (kind != Kind.STRING) {
                throw new IllegalStateException("scalar is " + kind.wireName() + ", not string");
            }
            return stringValue;
        }

        public boolean asBool() {
            if (kind != Kind.BOOL) {
                throw new IllegalStateException("scalar is " + kind.wireName() + ", not bool");
            }
            return boolValue;
        }

        public long asInt64() {
            if (kind != Kind.INT64) {
                throw new IllegalStateException("scalar is " + kind.wireName() + ", not int64");
            }
            return int64Value;
        }

        public double asFloat64() {
            if (kind != Kind.FLOAT64) {
                throw new IllegalStateException("scalar is " + kind.wireName() + ", not float64");
            }
            return float64Value;
        }

        @Override
        public boolean equals(Object other) {
            if (this == other) return true;
            if (!(other instanceof ScalarValue)) return false;
            ScalarValue that = (ScalarValue) other;
            if (kind != that.kind) return false;
            switch (kind) {
                case STRING:
                    return stringValue.equals(that.stringValue);
                case BOOL:
                    return boolValue == that.boolValue;
                case INT64:
                    return int64Value == that.int64Value;
                case FLOAT64:
                    return Double.doubleToLongBits(float64Value)
                            == Double.doubleToLongBits(that.float64Value);
                default:
                    return false;
            }
        }

        @Override
        public int hashCode() {
            int result = kind.hashCode();
            switch (kind) {
                case STRING:
                    return 31 * result + stringValue.hashCode();
                case BOOL:
                    return 31 * result + (boolValue ? 1231 : 1237);
                case INT64:
                    return 31 * result + (int) (int64Value ^ (int64Value >>> 32));
                case FLOAT64:
                    long bits = Double.doubleToLongBits(float64Value);
                    return 31 * result + (int) (bits ^ (bits >>> 32));
                default:
                    return result;
            }
        }

        @Override
        public String toString() {
            switch (kind) {
                case STRING:
                    return stringValue;
                case BOOL:
                    return Boolean.toString(boolValue);
                case INT64:
                    return Long.toString(int64Value);
                case FLOAT64:
                    return Double.toString(float64Value);
                default:
                    return kind.wireName();
            }
        }
    }

    public static final class EventBinding {
        public int kind;
        public long regId;

        public EventBinding() {}

        public EventBinding(int kind, long regId) {
            this.kind = kind;
            this.regId = regId;
        }

        public EventBinding copy() {
            return new EventBinding(kind, regId);
        }
    }

    public static final class Node {
        public long id;
        public int kind;
        public long layoutHash;
        public Map<Integer, Object> props = new HashMap<>();
        public List<EventBinding> events = new ArrayList<>();
        public List<Node> children = new ArrayList<>();
        public Node parent;
        /** Only meaningful on the root node. */
        public long generation;

        public Node copy() {
            Node out = new Node();
            out.id = id;
            out.kind = kind;
            out.layoutHash = layoutHash;
            out.props = new HashMap<>(props);
            for (EventBinding binding : events) out.events.add(binding.copy());
            out.generation = generation;
            for (Node child : children) {
                Node copy = child.copy();
                copy.parent = out;
                out.children.add(copy);
            }
            return out;
        }
    }

    private static final class Header {
        int count;
        long generation;
    }

    private static final class DecodedProps {
        final Map<Integer, Object> props = new HashMap<>();
        final List<Integer> tags = new ArrayList<>();
    }

    private static final class Reader {
        final byte[] data;
        int pos = 0;

        Reader(byte[] data) {
            this.data = data;
        }

        int remaining() {
            return data.length - pos;
        }

        void ensure(int n, String what) throws ProtocolException {
            if (n < 0 || n > remaining()) {
                throw new ProtocolException("truncated " + what);
            }
        }

        int u8() throws ProtocolException {
            ensure(1, "u8");
            return data[pos++] & 0xFF;
        }

        int u16() throws ProtocolException {
            ensure(2, "u16");
            int value = (data[pos] & 0xFF) | ((data[pos + 1] & 0xFF) << 8);
            pos += 2;
            return value;
        }

        long u32() throws ProtocolException {
            ensure(4, "u32");
            long value = (data[pos] & 0xFFL)
                    | ((data[pos + 1] & 0xFFL) << 8)
                    | ((data[pos + 2] & 0xFFL) << 16)
                    | ((data[pos + 3] & 0xFFL) << 24);
            pos += 4;
            return value;
        }

        long u64() throws ProtocolException {
            ensure(8, "u64");
            long value = 0;
            for (int k = 7; k >= 0; k--) {
                value = (value << 8) | (data[pos + k] & 0xFFL);
            }
            pos += 8;
            return value;
        }

        byte[] bytes(int length, String what) throws ProtocolException {
            ensure(length, what);
            byte[] out = new byte[length];
            System.arraycopy(data, pos, out, 0, length);
            pos += length;
            return out;
        }
    }

    private static String utf8(byte[] bytes) throws ProtocolException {
        CharsetDecoder decoder = StandardCharsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT);
        try {
            return decoder.decode(ByteBuffer.wrap(bytes)).toString();
        } catch (CharacterCodingException e) {
            throw new ProtocolException("invalid_utf8", "invalid UTF-8 payload");
        }
    }

    private static ScalarValue parseScalar(int tag, byte[] payload) throws ProtocolException {
        if (payload.length == 0) {
            throw new ProtocolException("invalid_scalar_marker",
                    "missing scalar marker for property tag " + tag);
        }
        int marker = payload[0] & 0xFF;
        switch (marker) {
            case DalaProtocol.SCALAR_MARKER_STRING:
                return ScalarValue.ofString(utf8(slice(payload, 1, payload.length)));
            case DalaProtocol.SCALAR_MARKER_BOOL:
                if (payload.length != 2) {
                    throw new ProtocolException("invalid_scalar_width",
                            "invalid scalar bool width " + (payload.length - 1)
                                    + " for property tag " + tag);
                }
                int boolByte = payload[1] & 0xFF;
                if (boolByte > 1) {
                    throw new ProtocolException("invalid_scalar_bool",
                            "invalid scalar bool byte " + boolByte + " for property tag " + tag);
                }
                return ScalarValue.ofBool(boolByte == 1);
            case DalaProtocol.SCALAR_MARKER_INT64:
                if (payload.length != 9) {
                    throw new ProtocolException("invalid_scalar_width",
                            "invalid scalar int64 width " + (payload.length - 1)
                                    + " for property tag " + tag);
                }
                return ScalarValue.ofInt64(readLittleInt64(payload, 1));
            case DalaProtocol.SCALAR_MARKER_FLOAT64:
                if (payload.length != 9) {
                    throw new ProtocolException("invalid_scalar_width",
                            "invalid scalar float64 width " + (payload.length - 1)
                                    + " for property tag " + tag);
                }
                double floatValue = Double.longBitsToDouble(readLittleInt64(payload, 1));
                if (Double.isNaN(floatValue) || Double.isInfinite(floatValue)) {
                    throw new ProtocolException("non_finite_float",
                            "non-finite float scalar for property tag " + tag);
                }
                return ScalarValue.ofFloat64(floatValue);
            default:
                throw new ProtocolException("invalid_scalar_marker",
                        "invalid scalar marker " + marker + " for property tag " + tag);
        }
    }

    private static byte[] slice(byte[] data, int start, int end) {
        byte[] out = new byte[end - start];
        System.arraycopy(data, start, out, 0, out.length);
        return out;
    }

    private static long readLittleInt64(byte[] data, int offset) {
        long value = 0L;
        for (int i = 7; i >= 0; i--) {
            value = (value << 8) | (data[offset + i] & 0xFFL);
        }
        return value;
    }

    private static void checkTagNotDuplicate(DecodedProps out, int canonicalTag) throws ProtocolException {
        if (out.tags.contains(canonicalTag)) {
            throw new ProtocolException("duplicate property tag " + canonicalTag);
        }
    }

    private static Header readHeader(Reader reader, int expectedType) throws ProtocolException {
        int m0 = reader.u8();
        int m1 = reader.u8();
        if (m0 != DalaProtocol.MAGIC_0 || m1 != DalaProtocol.MAGIC_1) {
            throw new ProtocolException("invalid magic header");
        }
        int version = reader.u16();
        if (version != DalaProtocol.VERSION) {
            throw new ProtocolException("unsupported protocol version " + version);
        }
        int flags = reader.u16();
        if (flags != 0) {
            throw new ProtocolException("unsupported protocol flags " + flags);
        }
        int msgType = reader.u8();
        if (msgType != expectedType) {
            throw new ProtocolException("unexpected message type " + msgType);
        }
        reader.u8(); // reserved
        long generation = reader.u64();
        long count = reader.u32();
        int limit = expectedType == DalaProtocol.MSG_TYPE_FULL_TREE
                ? DalaProtocol.MAX_NODE_COUNT
                : DalaProtocol.MAX_OP_COUNT;
        if (count > limit) {
            throw new ProtocolException("limit exceeded: count");
        }
        Header header = new Header();
        header.count = (int) count;
        header.generation = generation;
        return header;
    }

    private static DecodedProps decodeProps(Reader reader, Map<Integer, String> strings)
            throws ProtocolException {
        int count = reader.u16();
        if (count > DalaProtocol.MAX_PROPS_PER_NODE) {
            throw new ProtocolException("limit exceeded: prop_count");
        }

        DecodedProps out = new DecodedProps();

        for (int n = 0; n < count; n++) {
            int tag = reader.u8();
            int len = reader.u16();
            if (len > DalaProtocol.MAX_STRING_LENGTH) {
                throw new ProtocolException("limit exceeded: property_length");
            }
            byte[] payload = reader.bytes(len, "property payload");

            if (tag >= 128 && tag <= 131) {
                if (len != 2) {
                    throw new ProtocolException("invalid width for interned tag " + tag);
                }
                int stringId = (payload[0] & 0xFF) | ((payload[1] & 0xFF) << 8);
                String value = strings.get(stringId);
                if (value == null) {
                    throw new ProtocolException("unknown interned string id " + stringId);
                }
                int canonical = tag - 127;
                checkTagNotDuplicate(out, canonical);
                out.props.put(canonical, value);
                out.tags.add(canonical);
                continue;
            }

            Object value = null;
            boolean known = true;

            switch (tag) {
                case DalaProtocol.FIELD_TEXT:
                case DalaProtocol.FIELD_TITLE:
                case DalaProtocol.FIELD_COLOR:
                case DalaProtocol.FIELD_BACKGROUND:
                case DalaProtocol.FIELD_LABEL:
                case DalaProtocol.FIELD_URL:
                case DalaProtocol.FIELD_PLACEHOLDER:
                    value = utf8(payload);
                    break;
                case DalaProtocol.FIELD_VALUE:
                    value = parseScalar(tag, payload);
                    break;
                case DalaProtocol.FIELD_WIDTH:
                case DalaProtocol.FIELD_HEIGHT:
                case DalaProtocol.FIELD_PADDING:
                case DalaProtocol.FIELD_FLEX_GROW:
                case DalaProtocol.FIELD_THICKNESS:
                case DalaProtocol.FIELD_FIXED_SIZE: {
                    requireWidth(tag, len, 4);
                    int bits = (payload[0] & 0xFF)
                            | ((payload[1] & 0xFF) << 8)
                            | ((payload[2] & 0xFF) << 16)
                            | ((payload[3] & 0xFF) << 24);
                    value = Float.intBitsToFloat(bits);
                    break;
                }
                case DalaProtocol.FIELD_FLEX_DIRECTION: {
                    requireWidth(tag, len, 1);
                    int b = payload[0] & 0xFF;
                    if (b == 0) value = "column";
                    else if (b == 1) value = "row";
                    else throw new ProtocolException("invalid enum value " + b);
                    break;
                }
                case DalaProtocol.FIELD_JUSTIFY_CONTENT: {
                    requireWidth(tag, len, 1);
                    int b = payload[0] & 0xFF;
                    String[] names = {"start", "center", "end", "space_between"};
                    if (b < 0 || b >= names.length) {
                        throw new ProtocolException("invalid enum value " + b);
                    }
                    value = names[b];
                    break;
                }
                case DalaProtocol.FIELD_ALIGN_ITEMS: {
                    requireWidth(tag, len, 1);
                    int b = payload[0] & 0xFF;
                    String[] names = {"start", "center", "end", "stretch"};
                    if (b < 0 || b >= names.length) {
                        throw new ProtocolException("invalid enum value " + b);
                    }
                    value = names[b];
                    break;
                }
                case DalaProtocol.FIELD_DISABLED:
                case DalaProtocol.FIELD_UNDERLINE:
                case DalaProtocol.FIELD_SHOW_INDICATOR: {
                    requireWidth(tag, len, 1);
                    int b = payload[0] & 0xFF;
                    if (b > 1) throw new ProtocolException("invalid bool value " + b);
                    value = Boolean.valueOf(b == 1);
                    break;
                }
                case DalaProtocol.FIELD_INDEX: {
                    requireWidth(tag, len, 4);
                    int v = (payload[0] & 0xFF)
                            | ((payload[1] & 0xFF) << 8)
                            | ((payload[2] & 0xFF) << 16)
                            | ((payload[3] & 0xFF) << 24);
                    value = Integer.valueOf(v);
                    break;
                }
                case DalaProtocol.FIELD_OPTIONS:
                case DalaProtocol.FIELD_SPANS:
                case DalaProtocol.FIELD_LEADING_ACTIONS:
                case DalaProtocol.FIELD_TRAILING_ACTIONS:
                    // Kept as UTF-8 JSON text; validation happens in the renderer.
                    value = utf8(payload);
                    break;
                default:
                    known = false;
                    break;
            }

            if (known) {
                checkTagNotDuplicate(out, tag);
                out.props.put(tag, value);
                out.tags.add(tag);
            }
        }

        return out;
    }

    private static List<EventBinding> decodeEventBindings(Reader reader) throws ProtocolException {
        int count = reader.u16();
        if (count > DalaProtocol.MAX_EVENTS_PER_NODE) {
            throw new ProtocolException("limit exceeded: event_count");
        }
        List<EventBinding> bindings = new ArrayList<>(count);
        Set<Integer> seenKinds = new HashSet<>();
        for (int n = 0; n < count; n++) {
            int kind = reader.u8();
            long regId = reader.u64();
            if (DalaProtocol.eventKindName(kind) == null) {
                throw new ProtocolException("unknown event kind " + kind);
            }
            if (!seenKinds.add(kind)) {
                throw new ProtocolException("duplicate event binding kind " + kind);
            }
            bindings.add(new EventBinding(kind, regId));
        }
        return bindings;
    }

    private static void requireWidth(int tag, int len, int expected) throws ProtocolException {
        if (len != expected) {
            throw new ProtocolException("invalid width for property tag " + tag);
        }
    }

    private static Node decodeNode(Reader reader, int depth, Node parent,
                                   Map<Integer, String> strings, Set<Long> seenIds)
            throws ProtocolException {
        if (depth > DalaProtocol.MAX_TREE_DEPTH) {
            throw new ProtocolException("limit exceeded: tree_depth");
        }

        long id = reader.u64();
        int kind = reader.u8();
        long layoutHash = reader.u64();

        if (kind < 0 || DalaProtocol.kindName(kind) == null) {
            throw new ProtocolException("unknown node kind " + kind);
        }
        if (!seenIds.add(id)) {
            throw new ProtocolException("duplicate node id " + Long.toUnsignedString(id));
        }

        DecodedProps decodedProps = decodeProps(reader, strings);
        List<EventBinding> events = decodeEventBindings(reader);
        int childCount = (int) reader.u32();
        if (childCount > DalaProtocol.MAX_CHILDREN_PER_NODE) {
            throw new ProtocolException("limit exceeded: children_per_node");
        }
        if ((long) childCount * 8L > reader.remaining()) {
            throw new ProtocolException("truncated child ids");
        }

        long[] expectedIds = new long[childCount];
        for (int c = 0; c < childCount; c++) {
            expectedIds[c] = reader.u64();
        }

        Node node = new Node();
        node.id = id;
        node.kind = kind;
        node.layoutHash = layoutHash;
        node.props = decodedProps.props;
        node.events = events;
        node.parent = parent;

        for (int c = 0; c < childCount; c++) {
            Node child = decodeNode(reader, depth + 1, node, strings, seenIds);
            if (child.id != expectedIds[c]) {
                throw new ProtocolException("child id mismatch");
            }
            node.children.add(child);
        }

        return node;
    }

    /** Decode and validate a v5 full-tree payload, returning its root node. */
    public static Node decodeFullTree(byte[] data) throws ProtocolException {
        Reader reader = new Reader(data);
        Header header = readHeader(reader, DalaProtocol.MSG_TYPE_FULL_TREE);

        if (header.count == 0) {
            if (reader.remaining() != 0) {
                throw new ProtocolException("trailing bytes after message");
            }
            Node empty = new Node();
            empty.kind = DalaProtocol.KIND_COLUMN;
            empty.generation = header.generation;
            return empty;
        }

        Set<Long> seenIds = new HashSet<>();
        Node root = decodeNode(reader, 0, null, new HashMap<>(), seenIds);
        if (seenIds.size() != header.count) {
            throw new ProtocolException("node count mismatch");
        }
        if (reader.remaining() != 0) {
            throw new ProtocolException("trailing bytes after message");
        }
        root.generation = header.generation;
        return root;
    }

    private static void maskMatches(List<Integer> tags, long mask) throws ProtocolException {
        long expected = 0;
        for (Integer tag : tags) {
            int t = tag;
            if (t <= 0 || t > 64) {
                throw new ProtocolException("unmaskable property tag " + t);
            }
            expected |= 1L << (t - 1);
        }
        if (mask != expected) {
            throw new ProtocolException("field mask mismatch");
        }
    }

    private static Node findNode(Node node, long id) {
        if (node == null) return null;
        if (node.id == id) return node;
        for (Node child : node.children) {
            Node found = findNode(child, id);
            if (found != null) return found;
        }
        return null;
    }

    private static Node findParent(Node node, long target, int[] indexOut) {
        if (node == null) return null;
        for (int idx = 0; idx < node.children.size(); idx++) {
            Node child = node.children.get(idx);
            if (child.id == target) {
                if (indexOut != null) indexOut[0] = idx;
                return node;
            }
            Node found = findParent(child, target, indexOut);
            if (found != null) return found;
        }
        return null;
    }

    private static void collectIds(Node node, Set<Long> ids) throws ProtocolException {
        if (!ids.add(node.id)) {
            throw new ProtocolException("duplicate node id " + Long.toUnsignedString(node.id));
        }
        for (Node child : node.children) collectIds(child, ids);
    }

    private static void removeIds(Node node, Set<Long> ids) {
        ids.remove(node.id);
        for (Node child : node.children) removeIds(child, ids);
    }

    private static void rebuildParents(Node node, Node parent) {
        node.parent = parent;
        for (Node child : node.children) rebuildParents(child, node);
    }

    /**
     * Apply a v5 patch frame to `base`, returning a new tree. The input tree is
     * never mutated; any error throws ProtocolException and leaves `base` intact.
     */
    public static Node applyPatches(Node base, byte[] data) throws ProtocolException {
        Reader reader = new Reader(data);
        Header header = readHeader(reader, DalaProtocol.MSG_TYPE_PATCH_FRAME);

        if (header.generation <= base.generation) {
            throw new ProtocolException("stale render generation " + header.generation
                    + " (current " + base.generation + ")");
        }

        Node root = base.copy();
        root.generation = base.generation;
        Map<Integer, String> strings = new HashMap<>();

        for (int opIndex = 0; opIndex < header.count; opIndex++) {
            int opcode = reader.u8();
            switch (opcode) {
                case DalaProtocol.OP_CREATE_NODE: {
                    long parentId = reader.u64();
                    int index = (int) reader.u32();
                    Set<Long> subtreeIds = new HashSet<>();
                    Node subtree = decodeNode(reader, 0, null, strings, subtreeIds);
                    Node parent = findNode(root, parentId);
                    if (parent == null) {
                        throw new ProtocolException("unknown node id " + Long.toUnsignedString(parentId));
                    }
                    Set<Long> existing = new HashSet<>();
                    collectIds(root, existing);
                    for (long id : subtreeIds) {
                        if (existing.contains(id)) {
                            throw new ProtocolException("duplicate node id " + Long.toUnsignedString(id));
                        }
                    }
                    subtree.parent = parent;
                    if (index <= parent.children.size()) {
                        parent.children.add(index, subtree);
                    } else {
                        parent.children.add(subtree);
                    }
                    break;
                }
                case DalaProtocol.OP_REMOVE: {
                    long targetId = reader.u64();
                    int[] index = new int[1];
                    Node parent = findParent(root, targetId, index);
                    if (parent != null) {
                        parent.children.remove(index[0]);
                    } else if (root.id == targetId) {
                        throw new ProtocolException("cannot remove root via patch");
                    } else {
                        throw new ProtocolException("unknown node id " + Long.toUnsignedString(targetId));
                    }
                    break;
                }
                case DalaProtocol.OP_UPDATE: {
                    long targetId = reader.u64();
                    DecodedProps props = decodeProps(reader, strings);
                    Node target = findNode(root, targetId);
                    if (target == null) {
                        throw new ProtocolException("unknown node id " + Long.toUnsignedString(targetId));
                    }
                    target.props = props.props;
                    break;
                }
                case DalaProtocol.OP_PATCH_NODE: {
                    long targetId = reader.u64();
                    long mask = reader.u64();
                    DecodedProps props = decodeProps(reader, strings);
                    maskMatches(props.tags, mask);
                    Node target = findNode(root, targetId);
                    if (target == null) {
                        throw new ProtocolException("unknown node id " + Long.toUnsignedString(targetId));
                    }
                    for (int tag : props.tags) {
                        target.props.put(tag, props.props.get(tag));
                    }
                    break;
                }
                case DalaProtocol.OP_REGISTER_STRING: {
                    int stringId = reader.u16();
                    int len = reader.u16();
                    String text = utf8(reader.bytes(len, "string"));
                    strings.put(stringId, text);
                    break;
                }
                case DalaProtocol.OP_SET_TEXT: {
                    long targetId = reader.u64();
                    int len = reader.u16();
                    String text = utf8(reader.bytes(len, "text"));
                    Node target = findNode(root, targetId);
                    if (target == null) {
                        throw new ProtocolException("unknown node id " + Long.toUnsignedString(targetId));
                    }
                    target.props.put(DalaProtocol.FIELD_TEXT, text);
                    break;
                }
                case DalaProtocol.OP_SET_STYLE: {
                    long targetId = reader.u64();
                    DecodedProps props = decodeProps(reader, strings);
                    Node target = findNode(root, targetId);
                    if (target == null) {
                        throw new ProtocolException("unknown node id " + Long.toUnsignedString(targetId));
                    }
                    for (int tag : props.tags) {
                        target.props.put(tag, props.props.get(tag));
                    }
                    break;
                }
                case DalaProtocol.OP_UPDATE_EVENTS: {
                    long targetId = reader.u64();
                    List<EventBinding> events = decodeEventBindings(reader);
                    Node target = findNode(root, targetId);
                    if (target == null) {
                        throw new ProtocolException("unknown node id " + Long.toUnsignedString(targetId));
                    }
                    target.events = events;
                    break;
                }
                case DalaProtocol.OP_EVENT: {
                    reader.u64(); // target
                    reader.u8(); // event type
                    reader.u64(); // timestamp
                    int payloadLen = reader.u16();
                    reader.bytes(payloadLen, "event payload");
                    break;
                }
                case DalaProtocol.OP_REPLACE_NODE: {
                    long oldId = reader.u64();
                    Set<Long> subtreeIds = new HashSet<>();
                    Node replacement = decodeNode(reader, 0, null, strings, subtreeIds);
                    int[] index = new int[1];
                    Node parent = findParent(root, oldId, index);
                    if (parent == null) {
                        if (root.id != oldId) {
                            throw new ProtocolException("unknown node id " + Long.toUnsignedString(oldId));
                        }
                        root = replacement;
                    } else {
                        Node oldNode = parent.children.get(index[0]);
                        Set<Long> existing = new HashSet<>();
                        collectIds(root, existing);
                        removeIds(oldNode, existing);
                        for (long id : subtreeIds) {
                            if (existing.contains(id)) {
                                throw new ProtocolException("duplicate node id " + Long.toUnsignedString(id));
                            }
                        }
                        replacement.parent = parent;
                        parent.children.set(index[0], replacement);
                    }
                    break;
                }
                default:
                    throw new ProtocolException("unknown opcode " + opcode);
            }
        }

        if (reader.remaining() != 0) {
            throw new ProtocolException("trailing bytes after message");
        }
        rebuildParents(root, null);
        recomputeLayoutHashes(root);
        root.generation = header.generation;
        return root;
    }

    /** Decode and validate a v5 patch frame, returning per-op summary maps. */
    public static List<Map<String, Object>> decodePatchFrame(byte[] data)
            throws ProtocolException {
        Reader reader = new Reader(data);
        Header header = readHeader(reader, DalaProtocol.MSG_TYPE_PATCH_FRAME);
        List<Map<String, Object>> ops = new ArrayList<>();
        Map<Integer, String> strings = new HashMap<>();

        for (int opIndex = 0; opIndex < header.count; opIndex++) {
            int opcode = reader.u8();
            Map<String, Object> summary = new HashMap<>();
            Set<Long> nodeIds = new HashSet<>();

            switch (opcode) {
                case DalaProtocol.OP_CREATE_NODE: {
                    summary.put("op", "create_node");
                    reader.u64();
                    reader.u32();
                    decodeNode(reader, 0, null, strings, nodeIds);
                    break;
                }
                case DalaProtocol.OP_REMOVE: {
                    summary.put("op", "remove");
                    summary.put("id", reader.u64());
                    break;
                }
                case DalaProtocol.OP_UPDATE: {
                    summary.put("op", "update");
                    reader.u64();
                    decodeProps(reader, strings);
                    break;
                }
                case DalaProtocol.OP_PATCH_NODE: {
                    summary.put("op", "patch_node");
                    reader.u64();
                    long mask = reader.u64();
                    DecodedProps props = decodeProps(reader, strings);
                    maskMatches(props.tags, mask);
                    break;
                }
                case DalaProtocol.OP_REGISTER_STRING: {
                    summary.put("op", "register_string");
                    int stringId = reader.u16();
                    int len = reader.u16();
                    String text = utf8(reader.bytes(len, "string"));
                    strings.put(stringId, text);
                    summary.put("id", stringId);
                    summary.put("text", text);
                    break;
                }
                case DalaProtocol.OP_SET_TEXT: {
                    summary.put("op", "set_text");
                    reader.u64();
                    int len = reader.u16();
                    String text = utf8(reader.bytes(len, "text"));
                    summary.put("text", text);
                    break;
                }
                case DalaProtocol.OP_SET_STYLE: {
                    summary.put("op", "set_style");
                    reader.u64();
                    decodeProps(reader, strings);
                    break;
                }
                case DalaProtocol.OP_UPDATE_EVENTS: {
                    summary.put("op", "update_events");
                    summary.put("id", reader.u64());
                    decodeEventBindings(reader);
                    break;
                }
                case DalaProtocol.OP_EVENT: {
                    summary.put("op", "event");
                    reader.u64();
                    reader.u8();
                    reader.u64();
                    int payloadLen = reader.u16();
                    reader.bytes(payloadLen, "event payload");
                    break;
                }
                case DalaProtocol.OP_REPLACE_NODE: {
                    summary.put("op", "replace_node");
                    reader.u64();
                    decodeNode(reader, 0, null, strings, nodeIds);
                    break;
                }
                default:
                    throw new ProtocolException("unknown opcode " + opcode);
            }
            ops.add(summary);
        }

        if (reader.remaining() != 0) {
            throw new ProtocolException("trailing bytes after message");
        }
        return ops;
    }

    // ── Layout hash recomputation (matches Elixir/Rust/ObjC) ─────────────

    private static long fnv1aFeed(long hash, byte[] bytes) {
        for (byte b : bytes) {
            hash ^= (b & 0xFFL);
            hash *= 0x100000001b3L;
        }
        return hash;
    }

    private static long fnv1aFeedByte(long hash, int b) {
        hash ^= (b & 0xFFL);
        hash *= 0x100000001b3L;
        return hash;
    }

    private static long feedOptionalF32(long hash, Map<Integer, Object> props, int tag) {
        Object value = props.get(tag);
        if (value instanceof Number) {
            float f = ((Number) value).floatValue();
            int bits = Float.floatToRawIntBits(f);
            byte[] data = new byte[] {
                (byte) 1,
                (byte) (bits & 0xFF),
                (byte) ((bits >> 8) & 0xFF),
                (byte) ((bits >> 16) & 0xFF),
                (byte) ((bits >> 24) & 0xFF),
            };
            return fnv1aFeed(hash, data);
        }
        return fnv1aFeedByte(hash, 0);
    }

    private static int enumByte(Map<Integer, Object> props, int tag, String[] names) {
        Object value = props.get(tag);
        if (value instanceof String) {
            for (int i = 0; i < names.length; i++) {
                if (names[i].equals(value)) return i;
            }
        }
        return 0;
    }

    private static long computeLayoutHash(Node node) {
        long hash = 0xcbf29ce484222325L;
        hash = fnv1aFeedByte(hash, node.kind);
        hash = feedOptionalF32(hash, node.props, DalaProtocol.FIELD_WIDTH);
        hash = feedOptionalF32(hash, node.props, DalaProtocol.FIELD_HEIGHT);
        hash = feedOptionalF32(hash, node.props, DalaProtocol.FIELD_PADDING);
        hash = feedOptionalF32(hash, node.props, DalaProtocol.FIELD_FLEX_GROW);
        hash = fnv1aFeedByte(hash, enumByte(node.props, DalaProtocol.FIELD_FLEX_DIRECTION,
                new String[] {"column", "row"}));
        hash = fnv1aFeedByte(hash, enumByte(node.props, DalaProtocol.FIELD_JUSTIFY_CONTENT,
                new String[] {"start", "center", "end", "space_between"}));
        hash = fnv1aFeedByte(hash, enumByte(node.props, DalaProtocol.FIELD_ALIGN_ITEMS,
                new String[] {"start", "center", "end", "stretch"}));
        int childCount = node.children.size();
        byte[] countBytes = new byte[] {
            (byte) (childCount & 0xFF),
            (byte) ((childCount >> 8) & 0xFF),
            (byte) ((childCount >> 16) & 0xFF),
            (byte) ((childCount >> 24) & 0xFF),
        };
        hash = fnv1aFeed(hash, countBytes);
        return hash;
    }

    private static void recomputeLayoutHashes(Node node) {
        node.layoutHash = computeLayoutHash(node);
        for (Node child : node.children) recomputeLayoutHashes(child);
    }
}
