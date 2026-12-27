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
 * Pure-Java decoder/validator for Dala binary protocol v4.
 *
 * Keeps no Android framework dependencies so it can be compiled and exercised
 * by a host JVM golden-vector harness as well as on-device.
 */
public final class DalaBinaryProtocol {
    private DalaBinaryProtocol() {}

    public static final class ProtocolException extends Exception {
        public ProtocolException(String message) {
            super(message);
        }
    }

    public static final class Node {
        public long id;
        public int kind;
        public long layoutHash;
        public Map<Integer, Object> props = new HashMap<>();
        public List<Node> children = new ArrayList<>();
        public Node parent;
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
            throw new ProtocolException("invalid UTF-8 payload");
        }
    }

    private static String kindName(int byteValue) {
        return DalaProtocol.kindName(byteValue);
    }

    private static void checkTagNotDuplicate(DecodedProps out, int canonicalTag) throws ProtocolException {
        if (out.tags.contains(canonicalTag)) {
            throw new ProtocolException("duplicate property tag " + canonicalTag);
        }
    }

    private static int readCount(Reader reader, int expectedType) throws ProtocolException {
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
        long count = reader.u32();
        int limit = expectedType == DalaProtocol.MSG_TYPE_FULL_TREE
                ? DalaProtocol.MAX_NODE_COUNT
                : DalaProtocol.MAX_OP_COUNT;
        if (count > limit) {
            throw new ProtocolException("limit exceeded: count");
        }
        return (int) count;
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
                case DalaProtocol.FIELD_VALUE:
                    value = utf8(payload);
                    break;
                case DalaProtocol.FIELD_ON_TAP:
                case DalaProtocol.FIELD_ON_CHANGE:
                case DalaProtocol.FIELD_ON_ACTION:
                case DalaProtocol.FIELD_ON_DISMISS: {
                    requireWidth(tag, len, 8);
                    long v = 0;
                    for (int k = 7; k >= 0; k--) {
                        v = (v << 8) | (payload[k] & 0xFFL);
                    }
                    value = v;
                    break;
                }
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
                    // Kept as UTF-8 JSON text; validation of JSON grammar is
                    // performed by the native renderer when it consumes props.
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

        if (kind < 0 || kind >= 58 || kindName(kind) == null) {
            throw new ProtocolException("unknown node kind " + kind);
        }
        if (!seenIds.add(id)) {
            throw new ProtocolException("duplicate node id " + Long.toUnsignedString(id));
        }

        DecodedProps decodedProps = decodeProps(reader, strings);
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

    /** Decode and validate a v4 full-tree payload, returning its root node. */
    public static Node decodeFullTree(byte[] data) throws ProtocolException {
        Reader reader = new Reader(data);
        int count = readCount(reader, DalaProtocol.MSG_TYPE_FULL_TREE);

        if (count == 0) {
            if (reader.remaining() != 0) {
                throw new ProtocolException("trailing bytes after message");
            }
            Node empty = new Node();
            empty.kind = DalaProtocol.KIND_COLUMN;
            return empty;
        }

        Set<Long> seenIds = new HashSet<>();
        Node root = decodeNode(reader, 0, null, new HashMap<>(), seenIds);
        if (seenIds.size() != count) {
            throw new ProtocolException("node count mismatch");
        }
        if (reader.remaining() != 0) {
            throw new ProtocolException("trailing bytes after message");
        }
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

    /** Decode and validate a v4 patch frame, returning per-op summary maps. */
    public static List<Map<String, Object>> decodePatchFrame(byte[] data)
            throws ProtocolException {
        Reader reader = new Reader(data);
        int opCount = readCount(reader, DalaProtocol.MSG_TYPE_PATCH_FRAME);
        List<Map<String, Object>> ops = new ArrayList<>();
        Map<Integer, String> strings = new HashMap<>();

        for (int opIndex = 0; opIndex < opCount; opIndex++) {
            int opcode = reader.u8();
            Map<String, Object> summary = new HashMap<>();
            Set<Long> nodeIds = new HashSet<>();

            switch (opcode) {
                case DalaProtocol.OP_CREATE_NODE: {
                    summary.put("op", "create_node");
                    reader.u64(); // parent
                    reader.u32(); // index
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
                case DalaProtocol.OP_EVENT: {
                    summary.put("op", "event");
                    reader.u64(); // target
                    reader.u8(); // event type
                    reader.u64(); // timestamp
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
}
