// Binary protocol v5 decoder and transactional applier for Dala UI updates.
//
// Generated constants and tables live in protocol_generated.rs (from priv/protocol/v5.json).
// Header: [0xDA][0xA1][u16 version=5][u16 flags][u8 msg_type][u8 reserved][u64 render_gen][u32 count]

use crate::protocol_generated::*;
use crate::tree::{
    AlignItems, EventBinding, FlexDirection, JustifyContent, Layout, Node, NodeId, NodeKind, Patch,
    Props, ScalarValue, Tree,
};
use std::collections::HashMap;
use std::fmt;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProtocolError {
    Truncated { needed: usize, remaining: usize },
    InvalidMagic,
    UnsupportedVersion(u16),
    UnsupportedFlags(u16),
    UnknownMessageType(u8),
    UnexpectedMessageType { expected: u8, got: u8 },
    LimitExceeded(&'static str),
    UnknownNodeKind(u8),
    UnknownOpcode(u8),
    InvalidUtf8,
    InvalidPropWidth { tag: u8, len: usize },
    InvalidBoolValue { tag: u8, value: u8 },
    InvalidScalarMarker { tag: u8, marker: Option<u8> },
    InvalidScalarWidth { tag: u8, marker: u8, len: usize },
    InvalidScalarBool { tag: u8, value: u8 },
    NonFiniteFloat { tag: u8 },
    InvalidEnumValue { tag: u8, value: u8 },
    InvalidJson { tag: u8 },
    UnknownInternedString(u16),
    DuplicateProperty(u8),
    UnmaskablePropertyTag(u8),
    DuplicateNodeId(NodeId),
    UnknownNode(NodeId),
    ChildIdMismatch { expected: NodeId, actual: NodeId },
    NodeCountMismatch { declared: u32, actual: usize },
    FieldMaskMismatch { mask: u64, expected: u64 },
    TrailingBytes(usize),
    UnknownEventKind(u8),
    DuplicateEventBinding(u8),
    StaleGeneration { got: u64, current: u64 },
    TreeOperation(String),
}

impl fmt::Display for ProtocolError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            ProtocolError::Truncated { needed, remaining } => {
                write!(
                    f,
                    "truncated input: needed {} bytes, {} remaining",
                    needed, remaining
                )
            }
            ProtocolError::InvalidMagic => write!(f, "invalid magic header"),
            ProtocolError::UnsupportedVersion(v) => {
                write!(
                    f,
                    "unsupported protocol version {} (expected {})",
                    v, VERSION
                )
            }
            ProtocolError::UnsupportedFlags(flags) => {
                write!(f, "unsupported protocol flags 0x{:04x}", flags)
            }
            ProtocolError::UnknownMessageType(t) => write!(f, "unknown message type {}", t),
            ProtocolError::UnexpectedMessageType { expected, got } => {
                write!(f, "unexpected message type {} (expected {})", got, expected)
            }
            ProtocolError::LimitExceeded(what) => write!(f, "limit exceeded: {}", what),
            ProtocolError::UnknownNodeKind(k) => write!(f, "unknown node kind {}", k),
            ProtocolError::UnknownOpcode(op) => write!(f, "unknown opcode 0x{:02x}", op),
            ProtocolError::InvalidUtf8 => write!(f, "invalid UTF-8 payload"),
            ProtocolError::InvalidPropWidth { tag, len } => {
                write!(f, "invalid width {} for property tag {}", len, tag)
            }
            ProtocolError::InvalidBoolValue { tag, value } => {
                write!(f, "invalid bool byte {} for property tag {}", value, tag)
            }
            ProtocolError::InvalidScalarMarker { tag, marker } => match marker {
                Some(marker) => write!(
                    f,
                    "invalid scalar marker 0x{:02x} for property tag {}",
                    marker, tag
                ),
                None => write!(f, "missing scalar marker for property tag {}", tag),
            },
            ProtocolError::InvalidScalarWidth { tag, marker, len } => write!(
                f,
                "invalid scalar payload width {} for marker 0x{:02x} on property tag {}",
                len, marker, tag
            ),
            ProtocolError::InvalidScalarBool { tag, value } => write!(
                f,
                "invalid scalar bool byte {} for property tag {}",
                value, tag
            ),
            ProtocolError::NonFiniteFloat { tag } => {
                write!(f, "non-finite float scalar for property tag {}", tag)
            }
            ProtocolError::InvalidEnumValue { tag, value } => {
                write!(f, "invalid enum value {} for property tag {}", value, tag)
            }
            ProtocolError::InvalidJson { tag } => {
                write!(f, "invalid JSON payload for property tag {}", tag)
            }
            ProtocolError::UnknownInternedString(id) => {
                write!(f, "unknown interned string id {}", id)
            }
            ProtocolError::DuplicateProperty(tag) => {
                write!(f, "duplicate property tag {}", tag)
            }
            ProtocolError::UnmaskablePropertyTag(tag) => {
                write!(
                    f,
                    "property tag {} cannot be represented in a field mask",
                    tag
                )
            }
            ProtocolError::DuplicateNodeId(id) => write!(f, "duplicate node id {}", id),
            ProtocolError::UnknownNode(id) => write!(f, "unknown node id {}", id),
            ProtocolError::ChildIdMismatch { expected, actual } => write!(
                f,
                "child id mismatch: declared {}, decoded {}",
                expected, actual
            ),
            ProtocolError::NodeCountMismatch { declared, actual } => {
                write!(
                    f,
                    "node count mismatch: declared {}, decoded {}",
                    declared, actual
                )
            }
            ProtocolError::FieldMaskMismatch { mask, expected } => write!(
                f,
                "field mask mismatch: got 0x{:016x}, expected 0x{:016x}",
                mask, expected
            ),
            ProtocolError::TrailingBytes(n) => write!(f, "{} trailing bytes after message", n),
            ProtocolError::UnknownEventKind(kind) => write!(f, "unknown event kind {}", kind),
            ProtocolError::DuplicateEventBinding(kind) => {
                write!(f, "duplicate event binding kind {}", kind)
            }
            ProtocolError::StaleGeneration { got, current } => write!(
                f,
                "stale render generation {} (current {})",
                got, current
            ),
            ProtocolError::TreeOperation(message) => {
                write!(f, "tree operation failed: {}", message)
            }
        }
    }
}

impl std::error::Error for ProtocolError {}

pub struct Reader<'a> {
    bytes: &'a [u8],
    pos: usize,
}

impl<'a> Reader<'a> {
    pub fn new(bytes: &'a [u8]) -> Self {
        Reader { bytes, pos: 0 }
    }

    pub fn remaining(&self) -> usize {
        self.bytes.len().saturating_sub(self.pos)
    }

    pub fn is_empty(&self) -> bool {
        self.pos >= self.bytes.len()
    }

    pub fn take(&mut self, len: usize) -> Result<&'a [u8], ProtocolError> {
        let remaining = self.remaining();
        if len > remaining {
            return Err(ProtocolError::Truncated {
                needed: len,
                remaining,
            });
        }
        let start = self.pos;
        let end = start + len;
        self.pos = end;
        Ok(&self.bytes[start..end])
    }

    pub fn read_u8(&mut self) -> Result<u8, ProtocolError> {
        let bytes = self.take(1)?;
        Ok(bytes[0])
    }

    pub fn read_u16(&mut self) -> Result<u16, ProtocolError> {
        let bytes = self.take(2)?;
        Ok(u16::from_le_bytes([bytes[0], bytes[1]]))
    }

    pub fn read_u32(&mut self) -> Result<u32, ProtocolError> {
        let bytes = self.take(4)?;
        Ok(u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]))
    }

    #[allow(dead_code)]
    pub fn read_i32(&mut self) -> Result<i32, ProtocolError> {
        let bytes = self.take(4)?;
        Ok(i32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]))
    }

    pub fn read_u64(&mut self) -> Result<u64, ProtocolError> {
        let bytes = self.take(8)?;
        Ok(u64::from_le_bytes([
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
        ]))
    }

    #[allow(dead_code)]
    pub fn read_f32(&mut self) -> Result<f32, ProtocolError> {
        let bytes = self.take(4)?;
        Ok(f32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]))
    }
}

struct DecodedNode {
    root: Node,
    nodes: HashMap<NodeId, Node>,
}

struct DecodedProps {
    props: Props,
    tags: Vec<u8>,
}

fn parse_header(reader: &mut Reader, expected_type: u8) -> Result<(u32, u64), ProtocolError> {
    let m0 = reader.read_u8()?;
    let m1 = reader.read_u8()?;
    if m0 != MAGIC_BYTE_0 || m1 != MAGIC_BYTE_1 {
        return Err(ProtocolError::InvalidMagic);
    }

    let version = reader.read_u16()?;
    if version != VERSION {
        return Err(ProtocolError::UnsupportedVersion(version));
    }

    let flags = reader.read_u16()?;
    if flags != 0 {
        return Err(ProtocolError::UnsupportedFlags(flags));
    }

    let msg_type = reader.read_u8()?;
    if msg_type != expected_type {
        if msg_type == MSG_TYPE_FULL_TREE || msg_type == MSG_TYPE_PATCH_FRAME {
            return Err(ProtocolError::UnexpectedMessageType {
                expected: expected_type,
                got: msg_type,
            });
        }
        return Err(ProtocolError::UnknownMessageType(msg_type));
    }

    let _reserved = reader.read_u8()?;
    let generation = reader.read_u64()?;
    let count = reader.read_u32()?;

    let limit = if expected_type == MSG_TYPE_FULL_TREE {
        MAX_NODE_COUNT
    } else {
        MAX_OP_COUNT
    };

    if count as usize > limit {
        return Err(ProtocolError::LimitExceeded(
            if expected_type == MSG_TYPE_FULL_TREE {
                "node_count"
            } else {
                "op_count"
            },
        ));
    }

    Ok((count, generation))
}

/// Decode a full-tree v5 payload into a complete retained tree.
pub fn decode_full_tree(bytes: &[u8]) -> Result<Tree, ProtocolError> {
    let mut reader = Reader::new(bytes);
    let (count, generation) = parse_header(&mut reader, MSG_TYPE_FULL_TREE)?;

    if count == 0 {
        if !reader.is_empty() {
            return Err(ProtocolError::TrailingBytes(reader.remaining()));
        }
        let mut tree = Tree::new();
        tree.generation = generation;
        return Ok(tree);
    }

    let empty_strings = HashMap::new();
    let decoded = decode_node_record(&mut reader, 0, None, &empty_strings)?;

    if decoded.nodes.len() != count as usize {
        return Err(ProtocolError::NodeCountMismatch {
            declared: count,
            actual: decoded.nodes.len(),
        });
    }

    if !reader.is_empty() {
        return Err(ProtocolError::TrailingBytes(reader.remaining()));
    }

    Ok(Tree::from_nodes(
        Some(decoded.root.id),
        decoded.nodes,
        generation,
    ))
}

/// Decode a v5 patch frame against `tree` and return the resulting staged tree.
/// On any error the input tree is left untouched.
pub fn decode_and_apply(tree: &Tree, bytes: &[u8]) -> Result<Tree, ProtocolError> {
    let mut reader = Reader::new(bytes);
    let (op_count, generation) = parse_header(&mut reader, MSG_TYPE_PATCH_FRAME)?;

    if generation <= tree.generation {
        return Err(ProtocolError::StaleGeneration {
            got: generation,
            current: tree.generation,
        });
    }

    let mut staged = tree.clone();
    let mut strings: HashMap<u16, String> = HashMap::new();

    for _ in 0..op_count {
        let opcode = reader.read_u8()?;
        apply_op(opcode, &mut reader, &mut staged, &mut strings)?;
    }

    if !reader.is_empty() {
        return Err(ProtocolError::TrailingBytes(reader.remaining()));
    }

    staged.generation = generation;
    staged.recompute_layout();
    for node in staged.nodes.values_mut() {
        let new_hash = node.compute_layout_hash();
        node.layout_hash = new_hash;
    }
    Ok(staged)
}

/// Apply a v4 patch frame transactionally: commit only if the whole frame validates.
#[allow(dead_code)]
pub fn apply_frame(tree: &mut Tree, bytes: &[u8]) -> Result<(), ProtocolError> {
    let staged = decode_and_apply(tree, bytes)?;
    *tree = staged;
    Ok(())
}

fn apply_op(
    opcode: u8,
    reader: &mut Reader,
    tree: &mut Tree,
    strings: &mut HashMap<u16, String>,
) -> Result<(), ProtocolError> {
    match opcode {
        OP_CREATE_NODE => {
            let parent = reader.read_u64()?;
            let index = reader.read_u32()? as usize;
            let decoded = decode_node_record(reader, 0, Some(parent), strings)?;

            if !tree.nodes.contains_key(&parent) {
                return Err(ProtocolError::UnknownNode(parent));
            }
            for id in decoded.nodes.keys() {
                if tree.nodes.contains_key(id) {
                    return Err(ProtocolError::DuplicateNodeId(*id));
                }
            }

            tree.insert_subtree(parent, index, decoded.root, decoded.nodes)
                .map_err(ProtocolError::TreeOperation)?;
        }
        OP_REMOVE => {
            let id = reader.read_u64()?;
            if !tree.nodes.contains_key(&id) {
                return Err(ProtocolError::UnknownNode(id));
            }
            tree.apply_patch(Patch::Remove { id });
        }
        OP_UPDATE => {
            let id = reader.read_u64()?;
            if !tree.nodes.contains_key(&id) {
                return Err(ProtocolError::UnknownNode(id));
            }
            let decoded = decode_props(reader, strings)?;
            tree.apply_patch(Patch::UpdateProps {
                id,
                props: decoded.props,
            });
        }
        OP_PATCH_NODE => {
            let id = reader.read_u64()?;
            let mask = reader.read_u64()?;
            let decoded = decode_props(reader, strings)?;
            let expected = mask_for_tags(&decoded.tags)?;
            if mask != expected {
                return Err(ProtocolError::FieldMaskMismatch { mask, expected });
            }

            let node = match tree.nodes.get(&id) {
                Some(node) => node,
                None => return Err(ProtocolError::UnknownNode(id)),
            };
            let merged = merge_props(&node.props, &decoded.props, &decoded.tags);
            tree.apply_patch(Patch::UpdateProps { id, props: merged });
        }
        OP_REGISTER_STRING => {
            let string_id = reader.read_u16()?;
            let len = reader.read_u16()? as usize;
            if len > MAX_STRING_LENGTH {
                return Err(ProtocolError::LimitExceeded("string_length"));
            }
            let bytes = reader.take(len)?;
            let text = String::from_utf8(bytes.to_vec()).map_err(|_| ProtocolError::InvalidUtf8)?;
            strings.insert(string_id, text);
        }
        OP_SET_TEXT => {
            let id = reader.read_u64()?;
            let len = reader.read_u16()? as usize;
            if len > MAX_STRING_LENGTH {
                return Err(ProtocolError::LimitExceeded("string_length"));
            }
            let bytes = reader.take(len)?;
            let text = String::from_utf8(bytes.to_vec()).map_err(|_| ProtocolError::InvalidUtf8)?;
            let node = tree.nodes.get(&id).ok_or(ProtocolError::UnknownNode(id))?;
            let mut props = node.props.clone();
            props.text = Some(text);
            tree.apply_patch(Patch::UpdateProps { id, props });
        }
        OP_SET_STYLE => {
            let id = reader.read_u64()?;
            let decoded = decode_props(reader, strings)?;
            let node = tree.nodes.get(&id).ok_or(ProtocolError::UnknownNode(id))?;
            let merged = merge_props(&node.props, &decoded.props, &decoded.tags);
            tree.apply_patch(Patch::UpdateProps { id, props: merged });
        }
        OP_UPDATE_EVENTS => {
            let id = reader.read_u64()?;
            let bindings = decode_event_bindings(reader)?;
            let node = tree.nodes.get_mut(&id).ok_or(ProtocolError::UnknownNode(id))?;
            node.event_bindings = bindings;
        }
        OP_EVENT => {
            let _target_id = reader.read_u64()?;
            let _event_type = reader.read_u8()?;
            let _timestamp = reader.read_u64()?;
            let payload_len = reader.read_u16()? as usize;
            if payload_len > MAX_EVENTS_PAYLOAD {
                return Err(ProtocolError::LimitExceeded("event_payload"));
            }
            let _payload = reader.take(payload_len)?;
        }
        OP_REPLACE_NODE => {
            let id = reader.read_u64()?;
            if !tree.nodes.contains_key(&id) {
                return Err(ProtocolError::UnknownNode(id));
            }
            let decoded = decode_node_record(reader, 0, None, strings)?;
            tree.replace_subtree(id, decoded.root, decoded.nodes)
                .map_err(ProtocolError::TreeOperation)?;
        }
        OP_FRAME_BEGIN | OP_FRAME_END => {
            return Err(ProtocolError::UnknownOpcode(opcode));
        }
        other => return Err(ProtocolError::UnknownOpcode(other)),
    }

    Ok(())
}

fn decode_node_record(
    reader: &mut Reader,
    depth: usize,
    parent: Option<NodeId>,
    strings: &HashMap<u16, String>,
) -> Result<DecodedNode, ProtocolError> {
    if depth > MAX_TREE_DEPTH {
        return Err(ProtocolError::LimitExceeded("tree_depth"));
    }

    let id = reader.read_u64()?;
    let kind_byte = reader.read_u8()?;
    let kind = NodeKind::from_u8(kind_byte).ok_or(ProtocolError::UnknownNodeKind(kind_byte))?;
    let layout_hash = reader.read_u64()?;
    let decoded_props = decode_props(reader, strings)?;
    let event_bindings = decode_event_bindings(reader)?;

    let child_count = reader.read_u32()? as usize;
    if child_count > MAX_CHILDREN_PER_NODE {
        return Err(ProtocolError::LimitExceeded("children_per_node"));
    }

    let needed = child_count
        .checked_mul(8)
        .ok_or(ProtocolError::LimitExceeded("children_per_node"))?;
    if needed > reader.remaining() {
        return Err(ProtocolError::Truncated {
            needed,
            remaining: reader.remaining(),
        });
    }

    let mut child_ids = Vec::with_capacity(child_count);
    for _ in 0..child_count {
        child_ids.push(reader.read_u64()?);
    }

    let mut nodes: HashMap<NodeId, Node> = HashMap::new();

    for expected_id in &child_ids {
        let child = decode_node_record(reader, depth + 1, Some(id), strings)?;
        if child.root.id != *expected_id {
            return Err(ProtocolError::ChildIdMismatch {
                expected: *expected_id,
                actual: child.root.id,
            });
        }
        for (child_node_id, child_node) in child.nodes {
            if nodes.insert(child_node_id, child_node).is_some() {
                return Err(ProtocolError::DuplicateNodeId(child_node_id));
            }
        }
    }

    if nodes.contains_key(&id) {
        return Err(ProtocolError::DuplicateNodeId(id));
    }

    let node = Node {
        id,
        kind,
        props: decoded_props.props,
        event_bindings,
        parent,
        children: child_ids,
        layout: Layout::default(),
        dirty_layout: true,
        dirty_paint: true,
        layout_hash,
    };

    nodes.insert(id, node.clone());
    Ok(DecodedNode { root: node, nodes })
}

macro_rules! set_field {
    ($props:expr, $tags:expr, $tag:expr, $field:ident, $value:expr) => {{
        if $tags.contains(&$tag) {
            return Err(ProtocolError::DuplicateProperty($tag));
        }
        $props.$field = Some($value);
        $tags.push($tag);
    }};
}

macro_rules! set_direct {
    ($props:expr, $tags:expr, $tag:expr, $field:ident, $value:expr) => {{
        if $tags.contains(&$tag) {
            return Err(ProtocolError::DuplicateProperty($tag));
        }
        $props.$field = $value;
        $tags.push($tag);
    }};
}

fn decode_event_bindings(reader: &mut Reader) -> Result<Vec<EventBinding>, ProtocolError> {
    let count = reader.read_u16()? as usize;
    if count > MAX_EVENTS_PER_NODE {
        return Err(ProtocolError::LimitExceeded("event_count"));
    }

    let mut bindings: Vec<EventBinding> = Vec::with_capacity(count);
    for _ in 0..count {
        let kind = reader.read_u8()?;
        if event_kind_name(kind).is_none() {
            return Err(ProtocolError::UnknownEventKind(kind));
        }
        if bindings.iter().any(|b| b.kind == kind) {
            return Err(ProtocolError::DuplicateEventBinding(kind));
        }
        let reg_id = reader.read_u64()?;
        bindings.push(EventBinding { kind, reg_id });
    }
    Ok(bindings)
}

fn decode_props(
    reader: &mut Reader,
    strings: &HashMap<u16, String>,
) -> Result<DecodedProps, ProtocolError> {
    let count = reader.read_u16()? as usize;
    if count > MAX_PROPS_PER_NODE {
        return Err(ProtocolError::LimitExceeded("prop_count"));
    }

    let mut props = Props::default();
    let mut tags = Vec::new();

    for _ in 0..count {
        let tag = reader.read_u8()?;
        let len = reader.read_u16()? as usize;
        if len > MAX_STRING_LENGTH {
            return Err(ProtocolError::LimitExceeded("property_length"));
        }
        let payload = reader.take(len)?;

        match tag {
            FIELD_TEXT => {
                let value = parse_prop_string(payload)?;
                set_field!(props, tags, FIELD_TEXT, text, value);
            }
            FIELD_TITLE => {
                let value = parse_prop_string(payload)?;
                set_field!(props, tags, FIELD_TITLE, title, value);
            }
            FIELD_COLOR => {
                let value = parse_prop_string(payload)?;
                set_field!(props, tags, FIELD_COLOR, color, value);
            }
            FIELD_BACKGROUND => {
                let value = parse_prop_string(payload)?;
                set_field!(props, tags, FIELD_BACKGROUND, background, value);
            }
            FIELD_WIDTH => {
                ensure_len(tag, payload, 4)?;
                set_field!(props, tags, FIELD_WIDTH, width, parse_f32(payload));
            }
            FIELD_HEIGHT => {
                ensure_len(tag, payload, 4)?;
                set_field!(props, tags, FIELD_HEIGHT, height, parse_f32(payload));
            }
            FIELD_PADDING => {
                ensure_len(tag, payload, 4)?;
                set_field!(props, tags, FIELD_PADDING, padding, parse_f32(payload));
            }
            FIELD_FLEX_GROW => {
                ensure_len(tag, payload, 4)?;
                set_field!(props, tags, FIELD_FLEX_GROW, flex_grow, parse_f32(payload));
            }
            FIELD_FLEX_DIRECTION => {
                ensure_len(tag, payload, 1)?;
                let value = match payload[0] {
                    ENUM_FLEX_DIRECTION_COLUMN => FlexDirection::Column,
                    ENUM_FLEX_DIRECTION_ROW => FlexDirection::Row,
                    other => return Err(ProtocolError::InvalidEnumValue { tag, value: other }),
                };
                set_direct!(props, tags, FIELD_FLEX_DIRECTION, flex_direction, value);
            }
            FIELD_JUSTIFY_CONTENT => {
                ensure_len(tag, payload, 1)?;
                let value = match payload[0] {
                    ENUM_JUSTIFY_CONTENT_START => JustifyContent::Start,
                    ENUM_JUSTIFY_CONTENT_CENTER => JustifyContent::Center,
                    ENUM_JUSTIFY_CONTENT_END => JustifyContent::End,
                    ENUM_JUSTIFY_CONTENT_SPACE_BETWEEN => JustifyContent::SpaceBetween,
                    other => return Err(ProtocolError::InvalidEnumValue { tag, value: other }),
                };
                set_direct!(props, tags, FIELD_JUSTIFY_CONTENT, justify_content, value);
            }
            FIELD_ALIGN_ITEMS => {
                ensure_len(tag, payload, 1)?;
                let value = match payload[0] {
                    ENUM_ALIGN_ITEMS_START => AlignItems::Start,
                    ENUM_ALIGN_ITEMS_CENTER => AlignItems::Center,
                    ENUM_ALIGN_ITEMS_END => AlignItems::End,
                    ENUM_ALIGN_ITEMS_STRETCH => AlignItems::Stretch,
                    other => return Err(ProtocolError::InvalidEnumValue { tag, value: other }),
                };
                set_direct!(props, tags, FIELD_ALIGN_ITEMS, align_items, value);
            }
            FIELD_THICKNESS => {
                ensure_len(tag, payload, 4)?;
                set_field!(props, tags, FIELD_THICKNESS, thickness, parse_f32(payload));
            }
            FIELD_FIXED_SIZE => {
                ensure_len(tag, payload, 4)?;
                set_field!(
                    props,
                    tags,
                    FIELD_FIXED_SIZE,
                    fixed_size,
                    parse_f32(payload)
                );
            }
            FIELD_LABEL => {
                let value = parse_prop_string(payload)?;
                set_field!(props, tags, FIELD_LABEL, label, value);
            }
            FIELD_URL => {
                let value = parse_prop_string(payload)?;
                set_field!(props, tags, FIELD_URL, url, value);
            }
            FIELD_PLACEHOLDER => {
                let value = parse_prop_string(payload)?;
                set_field!(props, tags, FIELD_PLACEHOLDER, placeholder, value);
            }
            FIELD_DISABLED => {
                let value = parse_bool(tag, payload)?;
                set_field!(props, tags, FIELD_DISABLED, disabled, value);
            }
            FIELD_UNDERLINE => {
                let value = parse_bool(tag, payload)?;
                set_field!(props, tags, FIELD_UNDERLINE, underline, value);
            }
            FIELD_SHOW_INDICATOR => {
                let value = parse_bool(tag, payload)?;
                set_field!(props, tags, FIELD_SHOW_INDICATOR, show_indicator, value);
            }
            FIELD_INDEX => {
                ensure_len(tag, payload, 4)?;
                set_field!(props, tags, FIELD_INDEX, index, parse_i32(payload));
            }
            FIELD_VALUE => {
                let scalar = parse_scalar(tag, payload)?;
                set_field!(props, tags, FIELD_VALUE, value, scalar);
            }
            FIELD_OPTIONS => {
                let value = parse_json(tag, payload)?;
                set_field!(props, tags, FIELD_OPTIONS, options, value);
            }
            FIELD_SPANS => {
                let value = parse_json(tag, payload)?;
                set_field!(props, tags, FIELD_SPANS, spans, value);
            }
            FIELD_LEADING_ACTIONS => {
                let value = parse_json(tag, payload)?;
                set_field!(props, tags, FIELD_LEADING_ACTIONS, leading_actions, value);
            }
            FIELD_TRAILING_ACTIONS => {
                let value = parse_json(tag, payload)?;
                set_field!(props, tags, FIELD_TRAILING_ACTIONS, trailing_actions, value);
            }
            FIELD_TEXT_INTERNED => {
                let value = parse_interned_string(tag, payload, strings)?;
                set_field!(props, tags, FIELD_TEXT, text, value);
            }
            FIELD_TITLE_INTERNED => {
                let value = parse_interned_string(tag, payload, strings)?;
                set_field!(props, tags, FIELD_TITLE, title, value);
            }
            FIELD_COLOR_INTERNED => {
                let value = parse_interned_string(tag, payload, strings)?;
                set_field!(props, tags, FIELD_COLOR, color, value);
            }
            FIELD_BACKGROUND_INTERNED => {
                let value = parse_interned_string(tag, payload, strings)?;
                set_field!(props, tags, FIELD_BACKGROUND, background, value);
            }
            _ => {
                // Unknown tag: payload was already consumed by its TLV length.
            }
        }
    }

    Ok(DecodedProps { props, tags })
}

fn merge_props(base: &Props, patch: &Props, tags: &[u8]) -> Props {
    let mut merged = base.clone();

    for &tag in tags {
        match tag {
            FIELD_TEXT => merged.text = patch.text.clone(),
            FIELD_TITLE => merged.title = patch.title.clone(),
            FIELD_COLOR => merged.color = patch.color.clone(),
            FIELD_BACKGROUND => merged.background = patch.background.clone(),
            FIELD_WIDTH => merged.width = patch.width,
            FIELD_HEIGHT => merged.height = patch.height,
            FIELD_PADDING => merged.padding = patch.padding,
            FIELD_FLEX_GROW => merged.flex_grow = patch.flex_grow,
            FIELD_FLEX_DIRECTION => merged.flex_direction = patch.flex_direction,
            FIELD_JUSTIFY_CONTENT => merged.justify_content = patch.justify_content,
            FIELD_ALIGN_ITEMS => merged.align_items = patch.align_items,
            FIELD_THICKNESS => merged.thickness = patch.thickness,
            FIELD_FIXED_SIZE => merged.fixed_size = patch.fixed_size,
            FIELD_LABEL => merged.label = patch.label.clone(),
            FIELD_URL => merged.url = patch.url.clone(),
            FIELD_PLACEHOLDER => merged.placeholder = patch.placeholder.clone(),
            FIELD_DISABLED => merged.disabled = patch.disabled,
            FIELD_UNDERLINE => merged.underline = patch.underline,
            FIELD_SHOW_INDICATOR => merged.show_indicator = patch.show_indicator,
            FIELD_INDEX => merged.index = patch.index,
            FIELD_VALUE => merged.value = patch.value.clone(),
            FIELD_OPTIONS => merged.options = patch.options.clone(),
            FIELD_SPANS => merged.spans = patch.spans.clone(),
            FIELD_LEADING_ACTIONS => merged.leading_actions = patch.leading_actions.clone(),
            FIELD_TRAILING_ACTIONS => merged.trailing_actions = patch.trailing_actions.clone(),
            _ => {}
        }
    }

    merged
}

fn mask_for_tags(tags: &[u8]) -> Result<u64, ProtocolError> {
    let mut mask = 0u64;
    for &tag in tags {
        if tag == 0 || tag > 64 {
            return Err(ProtocolError::UnmaskablePropertyTag(tag));
        }
        mask |= 1u64 << (tag - 1);
    }
    Ok(mask)
}

fn ensure_len(tag: u8, payload: &[u8], expected: usize) -> Result<(), ProtocolError> {
    if payload.len() == expected {
        Ok(())
    } else {
        Err(ProtocolError::InvalidPropWidth {
            tag,
            len: payload.len(),
        })
    }
}

fn parse_prop_string(payload: &[u8]) -> Result<String, ProtocolError> {
    String::from_utf8(payload.to_vec()).map_err(|_| ProtocolError::InvalidUtf8)
}

fn parse_bool(tag: u8, payload: &[u8]) -> Result<bool, ProtocolError> {
    ensure_len(tag, payload, 1)?;
    match payload[0] {
        0 => Ok(false),
        1 => Ok(true),
        value => Err(ProtocolError::InvalidBoolValue { tag, value }),
    }
}

fn parse_json(tag: u8, payload: &[u8]) -> Result<serde_json::Value, ProtocolError> {
    serde_json::from_slice(payload).map_err(|_| ProtocolError::InvalidJson { tag })
}

fn parse_scalar(tag: u8, payload: &[u8]) -> Result<ScalarValue, ProtocolError> {
    let Some((&marker, rest)) = payload.split_first() else {
        return Err(ProtocolError::InvalidScalarMarker { tag, marker: None });
    };

    match marker {
        SCALAR_MARKER_STRING => String::from_utf8(rest.to_vec())
            .map(ScalarValue::String)
            .map_err(|_| ProtocolError::InvalidUtf8),
        SCALAR_MARKER_BOOL => {
            if rest.len() != 1 {
                return Err(ProtocolError::InvalidScalarWidth {
                    tag,
                    marker,
                    len: rest.len(),
                });
            }
            match rest[0] {
                0 => Ok(ScalarValue::Bool(false)),
                1 => Ok(ScalarValue::Bool(true)),
                value => Err(ProtocolError::InvalidScalarBool { tag, value }),
            }
        }
        SCALAR_MARKER_INT64 => {
            let bytes: [u8; 8] = rest.try_into().map_err(|_| ProtocolError::InvalidScalarWidth {
                tag,
                marker,
                len: rest.len(),
            })?;
            Ok(ScalarValue::Int(i64::from_le_bytes(bytes)))
        }
        SCALAR_MARKER_FLOAT64 => {
            let bytes: [u8; 8] = rest.try_into().map_err(|_| ProtocolError::InvalidScalarWidth {
                tag,
                marker,
                len: rest.len(),
            })?;
            let value = f64::from_le_bytes(bytes);
            if !value.is_finite() {
                return Err(ProtocolError::NonFiniteFloat { tag });
            }
            Ok(ScalarValue::Float(value))
        }
        other => Err(ProtocolError::InvalidScalarMarker {
            tag,
            marker: Some(other),
        }),
    }
}

fn parse_interned_string(
    tag: u8,
    payload: &[u8],
    strings: &HashMap<u16, String>,
) -> Result<String, ProtocolError> {
    ensure_len(tag, payload, 2)?;
    let string_id = u16::from_le_bytes([payload[0], payload[1]]);
    strings
        .get(&string_id)
        .cloned()
        .ok_or(ProtocolError::UnknownInternedString(string_id))
}

fn parse_f32(payload: &[u8]) -> f32 {
    f32::from_le_bytes([payload[0], payload[1], payload[2], payload[3]])
}

fn parse_i32(payload: &[u8]) -> i32 {
    i32::from_le_bytes([payload[0], payload[1], payload[2], payload[3]])
}

#[allow(dead_code)]
fn parse_u64(payload: &[u8]) -> u64 {
    u64::from_le_bytes([
        payload[0], payload[1], payload[2], payload[3], payload[4], payload[5], payload[6],
        payload[7],
    ])
}
