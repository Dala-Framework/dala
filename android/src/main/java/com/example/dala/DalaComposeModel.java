package com.example.dala;

import java.util.ArrayList;
import java.util.List;

/** Pure-Java helpers mapping retained v5 protocol nodes to Compose render data. */
public final class DalaComposeModel {
    private DalaComposeModel() {}

    public static List<DalaBinaryProtocol.Node> flatten(DalaBinaryProtocol.Node root) {
        List<DalaBinaryProtocol.Node> out = new ArrayList<>();
        flattenInto(root, out);
        return out;
    }

    private static void flattenInto(DalaBinaryProtocol.Node node, List<DalaBinaryProtocol.Node> out) {
        if (node == null) return;
        out.add(node);
        for (DalaBinaryProtocol.Node child : node.children) {
            flattenInto(child, out);
        }
    }

    public static DalaBinaryProtocol.EventBinding event(DalaBinaryProtocol.Node node, int kind) {
        if (node == null) return null;
        for (DalaBinaryProtocol.EventBinding binding : node.events) {
            if (binding.kind == kind) return binding;
        }
        return null;
    }

    public static String stringProp(DalaBinaryProtocol.Node node, int tag, String fallback) {
        if (node == null) return fallback;
        Object value = node.props.get(tag);
        return value instanceof String ? (String) value : fallback;
    }

    public static boolean boolProp(DalaBinaryProtocol.Node node, int tag, boolean fallback) {
        if (node == null) return fallback;
        Object value = node.props.get(tag);
        return value instanceof Boolean ? (Boolean) value : fallback;
    }

    public static double numberProp(DalaBinaryProtocol.Node node, int tag, double fallback) {
        if (node == null) return fallback;
        Object value = node.props.get(tag);
        return value instanceof Number ? ((Number) value).doubleValue() : fallback;
    }

    public static int intProp(DalaBinaryProtocol.Node node, int tag, int fallback) {
        if (node == null) return fallback;
        Object value = node.props.get(tag);
        return value instanceof Number ? ((Number) value).intValue() : fallback;
    }
}
