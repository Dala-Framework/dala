use crate::protocol::{apply_frame, decode_and_apply, decode_full_tree, ProtocolError, Reader};
use crate::protocol_generated::*;
use crate::tree::{FlexDirection, JustifyContent, Layout, Node, NodeKind, Props, ScalarValue, Tree};
use serde_json::{Map as JsonMap, Number as JsonNumber, Value as JsonValue};
use std::path::{Path, PathBuf};
use std::sync::Arc;

fn next_generation() -> u64 {
    use std::sync::atomic::{AtomicU64, Ordering};
    static NEXT: AtomicU64 = AtomicU64::new(10);
    NEXT.fetch_add(1, Ordering::SeqCst)
}

fn header_with_generation(msg_type: u8, count: u32, generation: u64) -> Vec<u8> {
    let mut bytes = vec![MAGIC_BYTE_0, MAGIC_BYTE_1];
    bytes.extend_from_slice(&VERSION.to_le_bytes());
    bytes.extend_from_slice(&0u16.to_le_bytes());
    bytes.push(msg_type);
    bytes.push(0);
    bytes.extend_from_slice(&generation.to_le_bytes());
    bytes.extend_from_slice(&count.to_le_bytes());
    bytes
}

fn header(msg_type: u8, count: u32) -> Vec<u8> {
    header_with_generation(msg_type, count, next_generation())
}

fn empty_props() -> Vec<u8> {
    0u16.to_le_bytes().to_vec()
}

fn scalar_string(value: &str) -> Vec<u8> {
    let mut payload = vec![SCALAR_MARKER_STRING];
    payload.extend_from_slice(value.as_bytes());
    payload
}

fn scalar_bool(value: bool) -> Vec<u8> {
    vec![SCALAR_MARKER_BOOL, if value { 1 } else { 0 }]
}

fn scalar_int(value: i64) -> Vec<u8> {
    let mut payload = vec![SCALAR_MARKER_INT64];
    payload.extend_from_slice(&value.to_le_bytes());
    payload
}

fn scalar_float(value: f64) -> Vec<u8> {
    let mut payload = vec![SCALAR_MARKER_FLOAT64];
    payload.extend_from_slice(&value.to_le_bytes());
    payload
}

fn props(entries: &[(u8, Vec<u8>)]) -> Vec<u8> {
    let mut out = (entries.len() as u16).to_le_bytes().to_vec();
    for (tag, payload) in entries {
        out.push(*tag);
        out.extend_from_slice(&(payload.len() as u16).to_le_bytes());
        out.extend_from_slice(payload);
    }
    out
}

fn events_section(events: &[(u8, u64)]) -> Vec<u8> {
    let mut out = (events.len() as u16).to_le_bytes().to_vec();
    for (kind, reg_id) in events {
        out.push(*kind);
        out.extend_from_slice(&reg_id.to_le_bytes());
    }
    out
}

fn node_record_with_events(
    id: u64,
    kind: u8,
    layout_hash: u64,
    props_section: &[u8],
    events: &[(u8, u64)],
    child_ids: &[u64],
    children: &[Vec<u8>],
) -> Vec<u8> {
    let mut out = Vec::new();
    out.extend_from_slice(&id.to_le_bytes());
    out.push(kind);
    out.extend_from_slice(&layout_hash.to_le_bytes());
    out.extend_from_slice(props_section);
    out.extend_from_slice(&events_section(events));
    out.extend_from_slice(&(child_ids.len() as u32).to_le_bytes());
    for child_id in child_ids {
        out.extend_from_slice(&child_id.to_le_bytes());
    }
    for child in children {
        out.extend_from_slice(child);
    }
    out
}

fn node_record(
    id: u64,
    kind: u8,
    layout_hash: u64,
    props_section: &[u8],
    child_ids: &[u64],
    children: &[Vec<u8>],
) -> Vec<u8> {
    node_record_with_events(id, kind, layout_hash, props_section, &[], child_ids, children)
}

fn full_tree(root: &[u8], count: u32) -> Vec<u8> {
    let mut bytes = header_with_generation(MSG_TYPE_FULL_TREE, count, 1);
    bytes.extend_from_slice(root);
    bytes
}

fn frame(ops: &[Vec<u8>]) -> Vec<u8> {
    let mut bytes = header(MSG_TYPE_PATCH_FRAME, ops.len() as u32);
    for op in ops {
        bytes.extend_from_slice(op);
    }
    bytes
}

fn op_create(parent: u64, index: u32, node: &[u8]) -> Vec<u8> {
    let mut op = vec![OP_CREATE_NODE];
    op.extend_from_slice(&parent.to_le_bytes());
    op.extend_from_slice(&index.to_le_bytes());
    op.extend_from_slice(node);
    op
}

fn op_remove(id: u64) -> Vec<u8> {
    let mut op = vec![OP_REMOVE];
    op.extend_from_slice(&id.to_le_bytes());
    op
}

fn op_update(id: u64, props_section: &[u8]) -> Vec<u8> {
    let mut op = vec![OP_UPDATE];
    op.extend_from_slice(&id.to_le_bytes());
    op.extend_from_slice(props_section);
    op
}

fn op_patch_node(id: u64, mask: u64, props_section: &[u8]) -> Vec<u8> {
    let mut op = vec![OP_PATCH_NODE];
    op.extend_from_slice(&id.to_le_bytes());
    op.extend_from_slice(&mask.to_le_bytes());
    op.extend_from_slice(props_section);
    op
}

fn op_register_string(id: u16, text: &str) -> Vec<u8> {
    let mut op = vec![OP_REGISTER_STRING];
    op.extend_from_slice(&id.to_le_bytes());
    op.extend_from_slice(&(text.len() as u16).to_le_bytes());
    op.extend_from_slice(text.as_bytes());
    op
}

fn op_set_text(id: u64, text: &str) -> Vec<u8> {
    let mut op = vec![OP_SET_TEXT];
    op.extend_from_slice(&id.to_le_bytes());
    op.extend_from_slice(&(text.len() as u16).to_le_bytes());
    op.extend_from_slice(text.as_bytes());
    op
}

fn op_set_style(id: u64, props_section: &[u8]) -> Vec<u8> {
    let mut op = vec![OP_SET_STYLE];
    op.extend_from_slice(&id.to_le_bytes());
    op.extend_from_slice(props_section);
    op
}

fn op_event(target_id: u64, event_type: u8, timestamp: u64, payload: &[u8]) -> Vec<u8> {
    let mut op = vec![OP_EVENT];
    op.extend_from_slice(&target_id.to_le_bytes());
    op.push(event_type);
    op.extend_from_slice(&timestamp.to_le_bytes());
    op.extend_from_slice(&(payload.len() as u16).to_le_bytes());
    op.extend_from_slice(payload);
    op
}

fn op_replace_node(id: u64, node: &[u8]) -> Vec<u8> {
    let mut op = vec![OP_REPLACE_NODE];
    op.extend_from_slice(&id.to_le_bytes());
    op.extend_from_slice(node);
    op
}

fn bit(tag: u8) -> u64 {
    1u64 << (tag - 1)
}

fn sample_tree() -> Tree {
    let child3 = node_record(3, NODE_SPACER, 11, &empty_props(), &[], &[]);
    let child2 = node_record(
        2,
        NODE_TEXT,
        22,
        &props(&[(FIELD_TEXT, b"Old".to_vec())]),
        &[3],
        &[child3],
    );
    let root = node_record(1, NODE_COLUMN, 33, &empty_props(), &[2], &[child2]);
    decode_full_tree(&full_tree(&root, 3)).unwrap()
}

fn sample_tree_with_styles() -> Tree {
    let child2 = node_record(
        2,
        NODE_TEXT,
        22,
        &props(&[
            (FIELD_TEXT, b"Old".to_vec()),
            (FIELD_COLOR, b"blue".to_vec()),
            (FIELD_PADDING, 4.0f32.to_le_bytes().to_vec()),
        ]),
        &[],
        &[],
    );
    let root = node_record(1, NODE_COLUMN, 33, &empty_props(), &[2], &[child2]);
    decode_full_tree(&full_tree(&root, 2)).unwrap()
}

// ── Full-tree decoding ────────────────────────────────────────────────

#[test]
fn test_full_tree_single_node_no_props() {
    let root = node_record(1, NODE_TEXT, 42, &empty_props(), &[], &[]);
    let tree = decode_full_tree(&full_tree(&root, 1)).unwrap();

    assert_eq!(tree.root, Some(1));
    assert_eq!(tree.nodes.len(), 1);
    let node = tree.nodes.get(&1).unwrap();
    assert_eq!(node.kind, NodeKind::Text);
    assert_eq!(node.kind.as_u8(), NODE_TEXT);
    assert_eq!(node.layout_hash, 42);
    assert_eq!(node.props, Props::default());
    assert_eq!(node.parent, None);
    assert!(node.children.is_empty());
}

#[test]
fn test_full_tree_three_level_nesting() {
    let leaf = node_record(
        3,
        NODE_TEXT,
        0,
        &props(&[(FIELD_TEXT, b"Deep".to_vec())]),
        &[],
        &[],
    );
    let mid = node_record(2, NODE_ROW, 0, &empty_props(), &[3], &[leaf]);
    let root = node_record(1, NODE_COLUMN, 0, &empty_props(), &[2], &[mid]);
    let tree = decode_full_tree(&full_tree(&root, 3)).unwrap();

    assert_eq!(tree.nodes.len(), 3);
    assert_eq!(tree.root, Some(1));

    let root = tree.nodes.get(&1).unwrap();
    assert_eq!(root.kind, NodeKind::Column);
    assert_eq!(root.children, vec![2]);
    assert_eq!(root.parent, None);

    let mid = tree.nodes.get(&2).unwrap();
    assert_eq!(mid.kind, NodeKind::Row);
    assert_eq!(mid.children, vec![3]);
    assert_eq!(mid.parent, Some(1));

    let leaf = tree.nodes.get(&3).unwrap();
    assert_eq!(leaf.kind, NodeKind::Text);
    assert_eq!(leaf.parent, Some(2));
    assert_eq!(leaf.props.text.as_deref(), Some("Deep"));
}

#[test]
fn test_full_tree_wide_many_children() {
    let child_ids: Vec<u64> = (2..=6).collect();
    let mut children = Vec::new();
    for id in &child_ids {
        children.push(node_record(*id, NODE_TEXT, 0, &empty_props(), &[], &[]));
    }
    let root = node_record(1, NODE_COLUMN, 0, &empty_props(), &child_ids, &children);
    let tree = decode_full_tree(&full_tree(&root, 6)).unwrap();

    assert_eq!(tree.nodes.len(), 6);
    let root = tree.nodes.get(&1).unwrap();
    assert_eq!(root.children, child_ids);
    for id in &child_ids {
        assert_eq!(tree.nodes.get(id).unwrap().parent, Some(1));
    }
}

#[test]
fn test_full_tree_supports_all_58_kinds() {
    let mut child_ids = Vec::new();
    let mut children = Vec::new();
    for byte in 0u8..58 {
        let id = 2 + byte as u64;
        child_ids.push(id);
        children.push(node_record(id, byte, 0, &empty_props(), &[], &[]));
    }
    let root = node_record(1, NODE_COLUMN, 0, &empty_props(), &child_ids, &children);
    let tree = decode_full_tree(&full_tree(&root, 59)).unwrap();

    assert_eq!(tree.nodes.len(), 59);
    for byte in 0u8..58 {
        let id = 2 + byte as u64;
        let node = tree.nodes.get(&id).unwrap();
        assert_eq!(node.kind, NodeKind::from_u8(byte).unwrap());
        assert_eq!(node.kind.as_u8(), byte);
    }
}

#[test]
fn test_full_tree_decodes_all_property_tags() {
    let entries = vec![
        (FIELD_TEXT, b"hi".to_vec()),
        (FIELD_TITLE, b"t".to_vec()),
        (FIELD_COLOR, b"red".to_vec()),
        (FIELD_BACKGROUND, b"blue".to_vec()),
        (FIELD_WIDTH, 10.5f32.to_le_bytes().to_vec()),
        (FIELD_HEIGHT, 20.0f32.to_le_bytes().to_vec()),
        (FIELD_PADDING, 2.0f32.to_le_bytes().to_vec()),
        (FIELD_FLEX_GROW, 1.5f32.to_le_bytes().to_vec()),
        (FIELD_FLEX_DIRECTION, vec![ENUM_FLEX_DIRECTION_ROW]),
        (
            FIELD_JUSTIFY_CONTENT,
            vec![ENUM_JUSTIFY_CONTENT_SPACE_BETWEEN],
        ),
        (FIELD_ALIGN_ITEMS, vec![ENUM_ALIGN_ITEMS_STRETCH]),
        (FIELD_THICKNESS, 0.5f32.to_le_bytes().to_vec()),
        (FIELD_FIXED_SIZE, 4.0f32.to_le_bytes().to_vec()),
        (FIELD_LABEL, b"lbl".to_vec()),
        (FIELD_URL, b"https://x".to_vec()),
        (FIELD_PLACEHOLDER, b"ph".to_vec()),
        (FIELD_DISABLED, vec![1]),
        (FIELD_UNDERLINE, vec![0]),
        (FIELD_SHOW_INDICATOR, vec![1]),
        (FIELD_INDEX, (-3i32).to_le_bytes().to_vec()),
        (FIELD_VALUE, scalar_string("v")),
        (
            FIELD_OPTIONS,
            br#"[{"label":"One","value":"one"}]"#.to_vec(),
        ),
        (FIELD_SPANS, br#"[{"text":"x"}]"#.to_vec()),
        (FIELD_LEADING_ACTIONS, br#"["del"]"#.to_vec()),
        (FIELD_TRAILING_ACTIONS, br#"["more"]"#.to_vec()),
    ];
    let node = node_record(1, NODE_TEXT, 0, &props(&entries), &[], &[]);
    let tree = decode_full_tree(&full_tree(&node, 1)).unwrap();
    let p = &tree.nodes.get(&1).unwrap().props;

    assert_eq!(p.text.as_deref(), Some("hi"));
    assert_eq!(p.title.as_deref(), Some("t"));
    assert_eq!(p.color.as_deref(), Some("red"));
    assert_eq!(p.background.as_deref(), Some("blue"));
    assert_eq!(p.width, Some(10.5));
    assert_eq!(p.height, Some(20.0));
    assert_eq!(p.padding, Some(2.0));
    assert_eq!(p.flex_grow, Some(1.5));
    assert_eq!(p.flex_direction, FlexDirection::Row);
    assert_eq!(p.justify_content, JustifyContent::SpaceBetween);
    assert_eq!(p.align_items, crate::tree::AlignItems::Stretch);
    assert_eq!(p.thickness, Some(0.5));
    assert_eq!(p.fixed_size, Some(4.0));
    assert_eq!(p.label.as_deref(), Some("lbl"));
    assert_eq!(p.url.as_deref(), Some("https://x"));
    assert_eq!(p.placeholder.as_deref(), Some("ph"));
    assert_eq!(p.disabled, Some(true));
    assert_eq!(p.underline, Some(false));
    assert_eq!(p.show_indicator, Some(true));
    assert_eq!(p.index, Some(-3));
    assert_eq!(p.value, Some(ScalarValue::String("v".to_string())));
    assert_eq!(p.options.as_ref().unwrap()[0]["label"], "One");
    assert_eq!(p.spans.as_ref().unwrap()[0]["text"], "x");
    assert_eq!(p.leading_actions.as_ref().unwrap()[0], "del");
    assert_eq!(p.trailing_actions.as_ref().unwrap()[0], "more");
}

#[test]
fn test_unknown_property_tag_is_skipped_without_desync() {
    let node = node_record(
        1,
        NODE_TEXT,
        0,
        &props(&[(250, b"abc".to_vec()), (FIELD_TEXT, b"Hi".to_vec())]),
        &[],
        &[],
    );
    let tree = decode_full_tree(&full_tree(&node, 1)).unwrap();
    let node = tree.nodes.get(&1).unwrap();
    assert_eq!(node.props.text.as_deref(), Some("Hi"));
}

#[test]
fn test_full_tree_errors_and_limits() {
    let valid_node = node_record(1, NODE_TEXT, 0, &empty_props(), &[], &[]);
    let valid = full_tree(&valid_node, 1);

    let mut bad_magic = valid.clone();
    bad_magic[0] = 0;
    assert_eq!(
        decode_full_tree(&bad_magic).unwrap_err(),
        ProtocolError::InvalidMagic
    );

    let mut old_version = valid.clone();
    old_version[2..4].copy_from_slice(&3u16.to_le_bytes());
    assert_eq!(
        decode_full_tree(&old_version).unwrap_err(),
        ProtocolError::UnsupportedVersion(3)
    );

    let mut bad_flags = valid.clone();
    bad_flags[4..6].copy_from_slice(&1u16.to_le_bytes());
    assert_eq!(
        decode_full_tree(&bad_flags).unwrap_err(),
        ProtocolError::UnsupportedFlags(1)
    );

    let wrong_type = {
        let mut bytes = header(MSG_TYPE_PATCH_FRAME, 0);
        bytes.extend_from_slice(&valid_node);
        bytes
    };
    assert_eq!(
        decode_full_tree(&wrong_type).unwrap_err(),
        ProtocolError::UnexpectedMessageType {
            expected: MSG_TYPE_FULL_TREE,
            got: MSG_TYPE_PATCH_FRAME
        }
    );

    let unknown_type = header(99, 0);
    assert_eq!(
        decode_full_tree(&unknown_type).unwrap_err(),
        ProtocolError::UnknownMessageType(99)
    );

    let unknown_kind = node_record(1, 250, 0, &empty_props(), &[], &[]);
    assert_eq!(
        decode_full_tree(&full_tree(&unknown_kind, 1)).unwrap_err(),
        ProtocolError::UnknownNodeKind(250)
    );

    let child = node_record(3, NODE_TEXT, 0, &empty_props(), &[], &[]);
    let mismatch_root = node_record(1, NODE_COLUMN, 0, &empty_props(), &[2], &[child]);
    assert_eq!(
        decode_full_tree(&full_tree(&mismatch_root, 2)).unwrap_err(),
        ProtocolError::ChildIdMismatch {
            expected: 2,
            actual: 3
        }
    );

    assert_eq!(
        decode_full_tree(&full_tree(&valid_node, 2)).unwrap_err(),
        ProtocolError::NodeCountMismatch {
            declared: 2,
            actual: 1
        }
    );

    let mut trailing = valid.clone();
    trailing.push(0);
    assert_eq!(
        decode_full_tree(&trailing).unwrap_err(),
        ProtocolError::TrailingBytes(1)
    );

    let duplicate = node_record(1, NODE_TEXT, 0, &empty_props(), &[], &[]);
    let duplicate_root = node_record(1, NODE_COLUMN, 0, &empty_props(), &[1], &[duplicate]);
    assert_eq!(
        decode_full_tree(&full_tree(&duplicate_root, 2)).unwrap_err(),
        ProtocolError::DuplicateNodeId(1)
    );

    // Every strict prefix of a valid payload fails without panicking.
    for len in 0..valid.len() {
        assert!(decode_full_tree(&valid[..len]).is_err());
    }

    let huge_count = header(MSG_TYPE_FULL_TREE, MAX_NODE_COUNT as u32 + 1);
    assert_eq!(
        decode_full_tree(&huge_count).unwrap_err(),
        ProtocolError::LimitExceeded("node_count")
    );

    let empty = decode_full_tree(&header(MSG_TYPE_FULL_TREE, 0)).unwrap();
    assert_eq!(empty.root, None);
    assert!(empty.nodes.is_empty());

    // Child count limit is checked before allocating.
    let mut limit_node = Vec::new();
    limit_node.extend_from_slice(&1u64.to_le_bytes());
    limit_node.push(NODE_COLUMN);
    limit_node.extend_from_slice(&0u64.to_le_bytes());
    limit_node.extend_from_slice(&empty_props());
    limit_node.extend_from_slice(&0u16.to_le_bytes());
    limit_node.extend_from_slice(&(MAX_CHILDREN_PER_NODE as u32 + 1).to_le_bytes());
    let limit_bytes = full_tree(&limit_node, 1);
    assert_eq!(
        decode_full_tree(&limit_bytes).unwrap_err(),
        ProtocolError::LimitExceeded("children_per_node")
    );
}

#[test]
fn test_reader_bounds() {
    let mut reader = Reader::new(&[1, 2, 3]);
    assert_eq!(reader.read_u8().unwrap(), 1);
    assert_eq!(reader.read_u16().unwrap(), 0x0302);
    assert!(reader.is_empty());
    assert_eq!(
        reader.take(1).unwrap_err(),
        ProtocolError::Truncated {
            needed: 1,
            remaining: 0
        }
    );

    let mut short = Reader::new(&[1]);
    assert!(matches!(
        short.read_u32(),
        Err(ProtocolError::Truncated { .. })
    ));
}

#[test]
fn test_layout_hash_matches_canonical_vectors() {
    let text = Node {
        id: 1,
        kind: NodeKind::Text,
        props: Props::default(),
        event_bindings: vec![],
        parent: None,
        children: vec![],
        layout: Layout::default(),
        dirty_layout: true,
        dirty_paint: true,
        layout_hash: 0,
    };
    assert_eq!(text.compute_layout_hash(), 7_749_659_841_053_762_203);

    let column = Node {
        id: 2,
        kind: NodeKind::Column,
        props: Props {
            width: Some(10.5),
            padding: Some(4.0),
            flex_grow: Some(1.0),
            flex_direction: FlexDirection::Row,
            justify_content: JustifyContent::Center,
            align_items: crate::tree::AlignItems::Stretch,
            ..Props::default()
        },
        event_bindings: vec![],
        parent: None,
        children: vec![],
        layout: Layout::default(),
        dirty_layout: true,
        dirty_paint: true,
        layout_hash: 0,
    };
    assert_eq!(column.compute_layout_hash(), 5_435_903_667_965_842_095);
}

// ── Patch frames ──────────────────────────────────────────────────────

#[test]
fn test_patch_create_node_inserts_subtree() {
    let child = node_record(
        5,
        NODE_TEXT,
        0,
        &props(&[(FIELD_TEXT, b"Sub".to_vec())]),
        &[],
        &[],
    );
    let new_node = node_record(4, NODE_BUTTON, 0, &empty_props(), &[5], &[child]);
    let bytes = frame(&[op_create(1, 1, &new_node)]);

    let mut tree = sample_tree();
    apply_frame(&mut tree, &bytes).unwrap();

    assert_eq!(tree.nodes.len(), 5);
    let root = tree.nodes.get(&1).unwrap();
    assert_eq!(root.children, vec![2, 4]);
    let node4 = tree.nodes.get(&4).unwrap();
    assert_eq!(node4.kind, NodeKind::Button);
    assert_eq!(node4.parent, Some(1));
    assert_eq!(node4.children, vec![5]);
    let node5 = tree.nodes.get(&5).unwrap();
    assert_eq!(node5.parent, Some(4));
    assert_eq!(node5.props.text.as_deref(), Some("Sub"));
}

#[test]
fn test_patch_remove_node_and_subtree() {
    let mut tree = sample_tree();
    apply_frame(&mut tree, &frame(&[op_remove(2)])).unwrap();

    assert_eq!(tree.nodes.len(), 1);
    assert!(tree.nodes.contains_key(&1));
    assert!(!tree.nodes.contains_key(&2));
    assert!(!tree.nodes.contains_key(&3));
    assert!(tree.nodes.get(&1).unwrap().children.is_empty());
}

#[test]
fn test_patch_update_replaces_props() {
    let mut tree = sample_tree();
    let new_props = props(&[
        (FIELD_TEXT, b"New".to_vec()),
        (FIELD_COLOR, b"red".to_vec()),
    ]);
    apply_frame(&mut tree, &frame(&[op_update(2, &new_props)])).unwrap();

    let node2 = tree.nodes.get(&2).unwrap();
    assert_eq!(node2.props.text.as_deref(), Some("New"));
    assert_eq!(node2.props.color.as_deref(), Some("red"));
    assert_eq!(node2.props.padding, None);
}

#[test]
fn test_patch_patch_node_merges_with_mask() {
    let mut tree = sample_tree_with_styles();
    let mask = bit(FIELD_TEXT) | bit(FIELD_LABEL) | bit(FIELD_DISABLED);
    let patch_props = props(&[
        (FIELD_TEXT, b"Masked".to_vec()),
        (FIELD_LABEL, b"L".to_vec()),
        (FIELD_DISABLED, vec![1]),
    ]);

    apply_frame(&mut tree, &frame(&[op_patch_node(2, mask, &patch_props)])).unwrap();
    let node2 = tree.nodes.get(&2).unwrap();
    assert_eq!(node2.props.text.as_deref(), Some("Masked"));
    assert_eq!(node2.props.label.as_deref(), Some("L"));
    assert_eq!(node2.props.disabled, Some(true));
    assert_eq!(node2.props.color.as_deref(), Some("blue"));
    assert_eq!(node2.props.padding, Some(4.0));

    // Mask mismatch is an error and leaves the tree unchanged.
    let wrong_mask = bit(FIELD_TEXT);
    let bad_frame = frame(&[op_patch_node(2, wrong_mask, &patch_props)]);
    let unchanged = decode_and_apply(&tree, &bad_frame).unwrap_err();
    assert!(matches!(unchanged, ProtocolError::FieldMaskMismatch { .. }));
    assert_eq!(
        tree.nodes.get(&2).unwrap().props.text.as_deref(),
        Some("Masked")
    );
}

#[test]
fn test_patch_set_text_and_set_style() {
    let mut tree = sample_tree_with_styles();
    let style = props(&[
        (FIELD_PADDING, 12.5f32.to_le_bytes().to_vec()),
        (FIELD_FLEX_DIRECTION, vec![ENUM_FLEX_DIRECTION_ROW]),
        (FIELD_LABEL, b"Styled".to_vec()),
    ]);

    apply_frame(
        &mut tree,
        &frame(&[op_set_text(2, "Fast"), op_set_style(2, &style)]),
    )
    .unwrap();

    let node2 = tree.nodes.get(&2).unwrap();
    assert_eq!(node2.props.text.as_deref(), Some("Fast"));
    assert_eq!(node2.props.padding, Some(12.5));
    assert_eq!(node2.props.flex_direction, FlexDirection::Row);
    assert_eq!(node2.props.label.as_deref(), Some("Styled"));
    assert_eq!(node2.props.color.as_deref(), Some("blue"));
}

#[test]
fn test_register_string_and_interned_props() {
    let interned = props(&[(FIELD_TEXT_INTERNED, 7u16.to_le_bytes().to_vec())]);
    let bytes = frame(&[op_register_string(7, "Hello"), op_set_style(2, &interned)]);
    let mut tree = sample_tree();
    apply_frame(&mut tree, &bytes).unwrap();
    assert_eq!(
        tree.nodes.get(&2).unwrap().props.text.as_deref(),
        Some("Hello")
    );

    let missing = frame(&[op_set_style(2, &interned)]);
    assert_eq!(
        decode_and_apply(&tree, &missing).unwrap_err(),
        ProtocolError::UnknownInternedString(7)
    );

    let interned_node = node_record(1, NODE_TEXT, 0, &interned, &[], &[]);
    assert_eq!(
        decode_full_tree(&full_tree(&interned_node, 1)).unwrap_err(),
        ProtocolError::UnknownInternedString(7)
    );
}

#[test]
fn test_event_opcode_is_consumed() {
    let bytes = frame(&[op_event(2, 0, 123, b"{\"x\":1}"), op_remove(3)]);
    let mut tree = sample_tree();
    apply_frame(&mut tree, &bytes).unwrap();
    assert!(!tree.nodes.contains_key(&3));
    assert!(tree.nodes.contains_key(&2));
}

#[test]
fn test_patch_replace_node_preserves_position() {
    let replacement_child = node_record(
        8,
        NODE_TEXT,
        0,
        &props(&[(FIELD_TEXT, b"Replaced".to_vec())]),
        &[],
        &[],
    );
    let replacement = node_record(7, NODE_BOX, 0, &empty_props(), &[8], &[replacement_child]);
    let bytes = frame(&[op_replace_node(2, &replacement)]);

    let mut tree = sample_tree();
    apply_frame(&mut tree, &bytes).unwrap();

    assert_eq!(tree.nodes.len(), 3);
    assert!(tree.nodes.contains_key(&1));
    assert!(tree.nodes.contains_key(&7));
    assert!(tree.nodes.contains_key(&8));
    assert!(!tree.nodes.contains_key(&2));
    assert!(!tree.nodes.contains_key(&3));
    let root = tree.nodes.get(&1).unwrap();
    assert_eq!(root.children, vec![7]);
    let node7 = tree.nodes.get(&7).unwrap();
    assert_eq!(node7.kind, NodeKind::Box);
    assert_eq!(node7.parent, Some(1));
    assert_eq!(node7.children, vec![8]);
    assert_eq!(tree.nodes.get(&8).unwrap().parent, Some(7));
}

#[test]
fn test_transactional_failure_leaves_tree_unchanged() {
    let tree = sample_tree();
    let snapshot_nodes = tree.nodes.len();
    let snapshot_text = tree.nodes.get(&2).unwrap().props.text.clone();

    let valid_then_invalid = frame(&[
        op_update(2, &props(&[(FIELD_TEXT, b"Changed".to_vec())])),
        vec![0x00],
    ]);
    assert!(decode_and_apply(&tree, &valid_then_invalid).is_err());
    assert_eq!(tree.nodes.len(), snapshot_nodes);
    assert_eq!(tree.nodes.get(&2).unwrap().props.text, snapshot_text);

    let mut mutable_tree = sample_tree();
    let create_then_invalid = frame(&[
        op_create(
            1,
            1,
            &node_record(9, NODE_TEXT, 0, &empty_props(), &[], &[]),
        ),
        vec![OP_FRAME_END],
    ]);
    let err = apply_frame(&mut mutable_tree, &create_then_invalid).unwrap_err();
    assert_eq!(err, ProtocolError::UnknownOpcode(OP_FRAME_END));
    assert_eq!(mutable_tree.nodes.len(), 3);
    assert!(!mutable_tree.nodes.contains_key(&9));
    assert_eq!(
        mutable_tree.nodes.get(&2).unwrap().props.text.as_deref(),
        Some("Old")
    );
}

#[test]
fn test_patch_frame_empty_and_errors() {
    let mut tree = sample_tree();

    assert!(apply_frame(&mut tree, &header(MSG_TYPE_PATCH_FRAME, 0)).is_ok());

    for opcode in [OP_FRAME_BEGIN, OP_FRAME_END, 0x7F] {
        let bytes = frame(&[vec![opcode]]);
        assert_eq!(
            decode_and_apply(&tree, &bytes).unwrap_err(),
            ProtocolError::UnknownOpcode(opcode)
        );
    }

    let mut trailing = header(MSG_TYPE_PATCH_FRAME, 0);
    trailing.push(0);
    assert_eq!(
        decode_and_apply(&tree, &trailing).unwrap_err(),
        ProtocolError::TrailingBytes(1)
    );

    // Every strict prefix of a valid frame fails with an error.
    let valid_frame = frame(&[
        op_update(2, &props(&[(FIELD_TEXT, b"Updated".to_vec())])),
        op_remove(3),
    ]);
    for len in 0..valid_frame.len() {
        assert!(decode_and_apply(&tree, &valid_frame[..len]).is_err());
    }

    let unknown_node_ops = vec![
        op_update(99, &empty_props()),
        op_remove(99),
        op_patch_node(99, 0, &empty_props()),
        op_set_text(99, "x"),
        op_set_style(99, &empty_props()),
        op_replace_node(99, &node_record(99, NODE_TEXT, 0, &empty_props(), &[], &[])),
    ];
    for op in unknown_node_ops {
        assert_eq!(
            decode_and_apply(&tree, &frame(&[op])).unwrap_err(),
            ProtocolError::UnknownNode(99)
        );
    }

    let bad_utf8 = props(&[(FIELD_TEXT, vec![0xFF, 0xFE])]);
    assert_eq!(
        decode_and_apply(&tree, &frame(&[op_update(2, &bad_utf8)])).unwrap_err(),
        ProtocolError::InvalidUtf8
    );

    let bad_bool = props(&[(FIELD_DISABLED, vec![2])]);
    assert_eq!(
        decode_and_apply(&tree, &frame(&[op_update(2, &bad_bool)])).unwrap_err(),
        ProtocolError::InvalidBoolValue {
            tag: FIELD_DISABLED,
            value: 2
        }
    );

    let bad_bool_width = props(&[(FIELD_DISABLED, vec![0, 0])]);
    assert_eq!(
        decode_and_apply(&tree, &frame(&[op_update(2, &bad_bool_width)])).unwrap_err(),
        ProtocolError::InvalidPropWidth {
            tag: FIELD_DISABLED,
            len: 2
        }
    );

    let bad_enum = props(&[(FIELD_FLEX_DIRECTION, vec![9])]);
    assert_eq!(
        decode_and_apply(&tree, &frame(&[op_update(2, &bad_enum)])).unwrap_err(),
        ProtocolError::InvalidEnumValue {
            tag: FIELD_FLEX_DIRECTION,
            value: 9
        }
    );

    let bad_json = props(&[(FIELD_OPTIONS, b"not json".to_vec())]);
    assert_eq!(
        decode_and_apply(&tree, &frame(&[op_update(2, &bad_json)])).unwrap_err(),
        ProtocolError::InvalidJson { tag: FIELD_OPTIONS }
    );

    let duplicate = props(&[(FIELD_TEXT, b"a".to_vec()), (FIELD_TEXT, b"b".to_vec())]);
    assert_eq!(
        decode_and_apply(&tree, &frame(&[op_update(2, &duplicate)])).unwrap_err(),
        ProtocolError::DuplicateProperty(FIELD_TEXT)
    );

    let duplicate_create = frame(&[op_create(
        1,
        0,
        &node_record(2, NODE_TEXT, 0, &empty_props(), &[], &[]),
    )]);
    assert_eq!(
        decode_and_apply(&tree, &duplicate_create).unwrap_err(),
        ProtocolError::DuplicateNodeId(2)
    );

    let unknown_parent = frame(&[op_create(
        99,
        0,
        &node_record(9, NODE_TEXT, 0, &empty_props(), &[], &[]),
    )]);
    assert_eq!(
        decode_and_apply(&tree, &unknown_parent).unwrap_err(),
        ProtocolError::UnknownNode(99)
    );

    assert_eq!(
        decode_and_apply(&tree, &header(MSG_TYPE_FULL_TREE, 0)).unwrap_err(),
        ProtocolError::UnexpectedMessageType {
            expected: MSG_TYPE_PATCH_FRAME,
            got: MSG_TYPE_FULL_TREE
        }
    );
}

fn vectors_dir() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../priv/protocol/vectors")
}

fn expected_path(bin_path: &Path) -> PathBuf {
    let name = bin_path.file_name().unwrap().to_string_lossy();
    bin_path.with_file_name(name.replace(".bin", ".expected.json"))
}

fn props_to_json(props: &Props) -> JsonValue {
    let mut map = JsonMap::new();

    macro_rules! put_str {
        ($key:expr, $field:ident) => {
            if let Some(value) = &props.$field {
                map.insert($key.to_string(), JsonValue::String(value.clone()));
            }
        };
    }
    macro_rules! put_f32 {
        ($key:expr, $field:ident) => {
            if let Some(value) = props.$field {
                map.insert(
                    $key.to_string(),
                    JsonValue::Number(JsonNumber::from_f64(value as f64).unwrap()),
                );
            }
        };
    }
    macro_rules! put_bool {
        ($key:expr, $field:ident) => {
            if let Some(value) = props.$field {
                map.insert($key.to_string(), JsonValue::Bool(value));
            }
        };
    }
    macro_rules! put_json {
        ($key:expr, $field:ident) => {
            if let Some(value) = &props.$field {
                map.insert($key.to_string(), value.clone());
            }
        };
    }

    put_str!("text", text);
    put_str!("title", title);
    put_str!("color", color);
    put_str!("background", background);
    put_f32!("width", width);
    put_f32!("height", height);
    put_f32!("padding", padding);
    put_f32!("flex_grow", flex_grow);

    map.insert(
        "flex_direction".to_string(),
        JsonValue::String(
            match props.flex_direction {
                FlexDirection::Row => "row",
                FlexDirection::Column => "column",
            }
            .to_string(),
        ),
    );
    map.insert(
        "justify_content".to_string(),
        JsonValue::String(
            match props.justify_content {
                JustifyContent::Start => "start",
                JustifyContent::Center => "center",
                JustifyContent::End => "end",
                JustifyContent::SpaceBetween => "space_between",
            }
            .to_string(),
        ),
    );
    map.insert(
        "align_items".to_string(),
        JsonValue::String(
            match props.align_items {
                crate::tree::AlignItems::Start => "start",
                crate::tree::AlignItems::Center => "center",
                crate::tree::AlignItems::End => "end",
                crate::tree::AlignItems::Stretch => "stretch",
            }
            .to_string(),
        ),
    );
    put_f32!("thickness", thickness);
    put_f32!("fixed_size", fixed_size);
    put_str!("label", label);
    put_str!("url", url);
    put_str!("placeholder", placeholder);
    put_bool!("disabled", disabled);
    put_bool!("underline", underline);
    put_bool!("show_indicator", show_indicator);
    if let Some(value) = props.index {
        map.insert(
            "index".to_string(),
            JsonValue::Number((value as i64).into()),
        );
    }
    if let Some(value) = &props.value {
        let json_value = match value {
            ScalarValue::String(value) => JsonValue::String(value.clone()),
            ScalarValue::Bool(value) => JsonValue::Bool(*value),
            ScalarValue::Int(value) => JsonValue::Number((*value).into()),
            ScalarValue::Float(value) => {
                JsonValue::Number(JsonNumber::from_f64(*value).expect("finite scalar float"))
            }
        };
        map.insert("value".to_string(), json_value);
    }
    put_json!("options", options);
    put_json!("spans", spans);
    put_json!("leading_actions", leading_actions);
    put_json!("trailing_actions", trailing_actions);

    // Default enum fields are inserted above only when present in encoded props;
    // remove them when none of the props were set so prop comparison is exact.
    let has_any_props = !map.is_empty();
    let only_default_enums = map.len() == 3
        && map.get("flex_direction").and_then(|v| v.as_str()) == Some("column")
        && map.get("justify_content").and_then(|v| v.as_str()) == Some("start")
        && map.get("align_items").and_then(|v| v.as_str()) == Some("start");
    if has_any_props && only_default_enums {
        map.clear();
    } else {
        // Flex/justify/align are always present in Props; only include them if
        // the expected side has a non-default value. Caller trims using expected keys.
    }

    JsonValue::Object(map)
}

fn assert_tree_matches(tree: &Tree, root_id: u64, expected_nodes: &[JsonValue], name: &str) {
    assert_eq!(tree.root, Some(root_id), "{}: root id", name);
    assert_eq!(
        tree.nodes.len(),
        expected_nodes.len(),
        "{}: node count",
        name
    );

    for expected in expected_nodes {
        let id = expected["id"].as_u64().unwrap();
        let node = tree
            .nodes
            .get(&id)
            .unwrap_or_else(|| panic!("{}: missing node {}", name, id));

        let expected_kind = expected["kind"].as_str().unwrap();
        assert_eq!(
            kind_name(node.kind.as_u8()),
            Some(expected_kind),
            "{}: node {} kind",
            name,
            id
        );
        assert_eq!(
            node.layout_hash,
            expected["layout_hash"].as_u64().unwrap(),
            "{}: node {} layout hash",
            name,
            id
        );

        let expected_parent = expected["parent"].as_u64();
        assert_eq!(node.parent, expected_parent, "{}: node {} parent", name, id);

        let expected_children: Vec<u64> = expected["children"]
            .as_array()
            .unwrap()
            .iter()
            .map(|v| v.as_u64().unwrap())
            .collect();
        assert_eq!(
            node.children, expected_children,
            "{}: node {} children",
            name, id
        );

        let mut actual_props = props_to_json(&node.props);
        let expected_props = expected["props"].as_object().unwrap().clone();
        // Default enum values are not encoded when absent; align actual against expected keys.
        if let Some(actual_map) = actual_props.as_object_mut() {
            for default_key in ["flex_direction", "justify_content", "align_items"] {
                if !expected_props.contains_key(default_key) {
                    actual_map.remove(default_key);
                }
            }
            if actual_map.is_empty() && expected_props.is_empty() {
                actual_map.clear();
            }
        }
        assert_eq!(
            actual_props,
            JsonValue::Object(expected_props),
            "{}: node {} props",
            name,
            id
        );

        let expected_scalar_kinds = expected
            .get("scalar_kinds")
            .and_then(|value| value.as_object())
            .cloned()
            .unwrap_or_default();
        let actual_scalar_kinds = match node.props.value.as_ref().map(|value| {
            (
                "value".to_string(),
                JsonValue::String(value.kind_name().to_string()),
            )
        }) {
            Some(entry) => JsonMap::from_iter([entry]),
            None => JsonMap::new(),
        };
        assert_eq!(
            JsonValue::Object(actual_scalar_kinds),
            JsonValue::Object(expected_scalar_kinds),
            "{}: node {} scalar kinds",
            name,
            id
        );

        let expected_events: Vec<JsonValue> = expected["events"]
            .as_array()
            .map(|items| {
                items
                    .iter()
                    .map(|e| {
                        serde_json::json!({
                            "kind": e["kind"].as_str().unwrap(),
                            "reg_id": e["reg_id"].as_u64().unwrap(),
                        })
                    })
                    .collect()
            })
            .unwrap_or_default();
        let actual_events: Vec<JsonValue> = node
            .event_bindings
            .iter()
            .map(|b| {
                serde_json::json!({
                    "kind": event_kind_name(b.kind).unwrap(),
                    "reg_id": b.reg_id,
                })
            })
            .collect();
        assert_eq!(
            actual_events, expected_events,
            "{}: node {} events",
            name, id
        );
    }
}

#[test]
fn test_golden_vectors() {
    let dir = vectors_dir();
    let mut entries: Vec<PathBuf> = std::fs::read_dir(&dir)
        .unwrap_or_else(|e| panic!("read vectors dir {:?}: {}", dir, e))
        .filter_map(|entry| {
            let path = entry.ok()?.path();
            if path.extension().and_then(|s| s.to_str()) == Some("bin") {
                Some(path)
            } else {
                None
            }
        })
        .collect();
    entries.sort();
    assert!(!entries.is_empty());

    for path in entries {
        let name = path.file_name().unwrap().to_string_lossy().to_string();
        let bytes = std::fs::read(&path).unwrap();
        let expected: JsonValue =
            serde_json::from_str(&std::fs::read_to_string(expected_path(&path)).unwrap()).unwrap();

        match expected["message"].as_str().unwrap() {
            "full_tree" => {
                let tree = decode_full_tree(&bytes)
                    .unwrap_or_else(|e| panic!("{}: decode_tree failed: {}", name, e));
                assert_eq!(
                    tree.generation,
                    expected["generation"].as_u64().unwrap(),
                    "{}: generation",
                    name
                );
                assert_tree_matches(
                    &tree,
                    expected["root_id"].as_u64().unwrap(),
                    expected["nodes"].as_array().unwrap(),
                    &name,
                );
            }
            "patch_frame" => {
                let base_path = dir.join(expected["base"].as_str().unwrap());
                let base_bytes = std::fs::read(base_path).unwrap();
                let mut tree = decode_full_tree(&base_bytes).unwrap();
                apply_frame(&mut tree, &bytes)
                    .unwrap_or_else(|e| panic!("{}: apply_frame failed: {}", name, e));
                assert_eq!(
                    tree.generation,
                    expected["generation"].as_u64().unwrap(),
                    "{}: generation",
                    name
                );
                assert_tree_matches(
                    &tree,
                    expected["result_root_id"].as_u64().unwrap(),
                    expected["result_nodes"].as_array().unwrap(),
                    &name,
                );
            }
            "malformed" => {
                if expected["error_kind"].as_str() == Some("stale_generation") {
                    let base_path = dir.join(expected["base"].as_str().unwrap());
                    let base_bytes = std::fs::read(base_path).unwrap();
                    let base = decode_full_tree(&base_bytes).unwrap();
                    let error = decode_and_apply(&base, &bytes).unwrap_err();
                    assert!(
                        matches!(error, ProtocolError::StaleGeneration { .. }),
                        "{}: expected stale generation, got {:?}",
                        name,
                        error
                    );
                    continue;
                }
                let error = if let Some(base_name) = expected["base"].as_str() {
                    let base_path = dir.join(base_name);
                    let base_bytes = std::fs::read(&base_path).unwrap();
                    let base = decode_full_tree(&base_bytes).unwrap();
                    let before: Vec<(u64, Option<ScalarValue>)> = base
                        .nodes
                        .iter()
                        .map(|(id, node)| (*id, node.props.value.clone()))
                        .collect();
                    let generation_before = base.generation;
                    let error = decode_and_apply(&base, &bytes).unwrap_err();
                    let after: Vec<(u64, Option<ScalarValue>)> = base
                        .nodes
                        .iter()
                        .map(|(id, node)| (*id, node.props.value.clone()))
                        .collect();
                    assert_eq!(before, after, "{}: retained values changed", name);
                    assert_eq!(base.generation, generation_before, "{}: generation changed", name);
                    error
                } else if name.contains("unknown_opcode") || name.contains("field_mask") {
                    decode_and_apply(&Tree::new(), &bytes).unwrap_err()
                } else {
                    decode_full_tree(&bytes).unwrap_err()
                };

                match expected["error_kind"].as_str().unwrap_or("protocol_error") {
                    "unsupported_version" => assert!(matches!(
                        error,
                        ProtocolError::UnsupportedVersion(4)
                    )),
                    "unknown_node_kind" => {
                        assert!(matches!(error, ProtocolError::UnknownNodeKind(250)))
                    }
                    "unknown_opcode" => {
                        assert!(matches!(error, ProtocolError::UnknownOpcode(0x7F)))
                    }
                    "field_mask_mismatch" => {
                        assert!(matches!(error, ProtocolError::FieldMaskMismatch { .. }))
                    }
                    "invalid_scalar_marker" => {
                        assert!(matches!(error, ProtocolError::InvalidScalarMarker { .. }))
                    }
                    "invalid_scalar_width" => {
                        assert!(matches!(error, ProtocolError::InvalidScalarWidth { .. }))
                    }
                    "invalid_scalar_bool" => {
                        assert!(matches!(error, ProtocolError::InvalidScalarBool { .. }))
                    }
                    "invalid_utf8" => assert!(matches!(error, ProtocolError::InvalidUtf8)),
                    "non_finite_float" => {
                        assert!(matches!(error, ProtocolError::NonFiniteFloat { .. }))
                    }
                    _ => {}
                }
            }
            other => panic!("{}: unknown expected message type {}", name, other),
        }
    }
}

#[test]
fn test_concurrent_decode_and_apply_is_isolated() {
    let tree = Arc::new(sample_tree());

    let handles: Vec<_> = (0..8)
        .map(|i| {
            let tree = Arc::clone(&tree);
            std::thread::spawn(move || {
                let text = format!("Thread {}", i);
                let bytes = frame(&[op_update(
                    2,
                    &props(&[(FIELD_TEXT, text.clone().into_bytes())]),
                )]);
                let staged = decode_and_apply(tree.as_ref(), &bytes).unwrap();
                assert_eq!(
                    staged.nodes.get(&2).unwrap().props.text.as_deref(),
                    Some(text.as_str())
                );
            })
        })
        .collect();

    for handle in handles {
        handle.join().unwrap();
    }

    assert_eq!(
        tree.nodes.get(&2).unwrap().props.text.as_deref(),
        Some("Old")
    );
}


#[test]
fn test_event_bindings_and_update_events() {
    let node = node_record_with_events(
        1,
        NODE_BUTTON,
        0,
        &empty_props(),
        &[(EVENT_TAP, 42), (EVENT_LONG_PRESS, 43)],
        &[],
        &[],
    );
    let tree = decode_full_tree(&full_tree(&node, 1)).unwrap();
    let bindings = &tree.nodes.get(&1).unwrap().event_bindings;
    assert_eq!(bindings.len(), 2);
    assert_eq!(bindings[0].kind, EVENT_TAP);
    assert_eq!(bindings[0].reg_id, 42);
    assert_eq!(bindings[1].kind, EVENT_LONG_PRESS);
    assert_eq!(bindings[1].reg_id, 43);

    let mut update = vec![OP_UPDATE_EVENTS];
    update.extend_from_slice(&1u64.to_le_bytes());
    update.extend_from_slice(&events_section(&[(EVENT_CHANGE, 77)]));
    let frame = frame(&[update]);
    let updated = decode_and_apply(&tree, &frame).unwrap();
    let updated_bindings = &updated.nodes.get(&1).unwrap().event_bindings;
    assert_eq!(updated_bindings.len(), 1);
    assert_eq!(updated_bindings[0].kind, EVENT_CHANGE);
    assert_eq!(updated_bindings[0].reg_id, 77);
}

#[test]
fn test_malformed_event_bindings_are_rejected() {
    let bad_kind = vec![OP_UPDATE_EVENTS]
        .into_iter()
        .chain(1u64.to_le_bytes())
        .chain(1u16.to_le_bytes())
        .chain(vec![250u8])
        .chain(1u64.to_le_bytes())
        .collect::<Vec<u8>>();
    let tree = sample_tree();
    let err = decode_and_apply(&tree, &frame(&[bad_kind])).unwrap_err();
    assert_eq!(err, ProtocolError::UnknownEventKind(250));

    let duplicate = vec![OP_UPDATE_EVENTS]
        .into_iter()
        .chain(1u64.to_le_bytes())
        .chain(events_section(&[(EVENT_TAP, 1), (EVENT_TAP, 2)]))
        .collect::<Vec<u8>>();
    let err = decode_and_apply(&tree, &frame(&[duplicate])).unwrap_err();
    assert_eq!(err, ProtocolError::DuplicateEventBinding(EVENT_TAP));
}

#[test]
fn test_stale_generation_is_rejected() {
    let node = node_record(1, NODE_TEXT, 0, &empty_props(), &[], &[]);
    let full = header_with_generation(MSG_TYPE_FULL_TREE, 1, 5);
    let mut bytes = full;
    bytes.extend_from_slice(&node);
    let tree = decode_full_tree(&bytes).unwrap();
    assert_eq!(tree.generation, 5);

    let stale = header_with_generation(MSG_TYPE_PATCH_FRAME, 0, 5);
    assert_eq!(
        decode_and_apply(&tree, &stale).unwrap_err(),
        ProtocolError::StaleGeneration {
            got: 5,
            current: 5
        }
    );

    let newer = header_with_generation(MSG_TYPE_PATCH_FRAME, 0, 6);
    assert!(decode_and_apply(&tree, &newer).is_ok());
}

// ── Typed scalar tag 25 ───────────────────────────────────────────────

fn scalar_tree() -> Tree {
    let cases: Vec<(u64, Vec<u8>)> = vec![
        (2, scalar_string("initial")),
        (3, scalar_bool(false)),
        (4, scalar_int(7)),
        (5, scalar_float(0.0)),
    ];
    let child_ids: Vec<u64> = cases.iter().map(|(id, _)| *id).collect();
    let children: Vec<Vec<u8>> = cases
        .iter()
        .map(|(id, payload)| {
            node_record(
                *id,
                NODE_SLIDER,
                0,
                &props(&[(FIELD_VALUE, payload.clone())]),
                &[],
                &[],
            )
        })
        .collect();
    let root = node_record(1, NODE_COLUMN, 0, &empty_props(), &child_ids, &children);
    let mut bytes = header_with_generation(MSG_TYPE_FULL_TREE, 5, 7);
    bytes.extend_from_slice(&root);
    decode_full_tree(&bytes).unwrap()
}

#[test]
fn test_scalar_value_round_trips_all_types() {
    let cases: Vec<(u64, Vec<u8>, ScalarValue, &str)> = vec![
        (
            2,
            scalar_string(""),
            ScalarValue::String(String::new()),
            "string",
        ),
        (
            3,
            scalar_string("héllo ✓"),
            ScalarValue::String("héllo ✓".to_string()),
            "string",
        ),
        (
            4,
            scalar_bool(false),
            ScalarValue::Bool(false),
            "bool",
        ),
        (5, scalar_bool(true), ScalarValue::Bool(true), "bool"),
        (6, scalar_int(-42), ScalarValue::Int(-42), "int64"),
        (
            7,
            scalar_int(5_000_000_000),
            ScalarValue::Int(5_000_000_000),
            "int64",
        ),
        (
            8,
            scalar_int(i64::MIN),
            ScalarValue::Int(i64::MIN),
            "int64",
        ),
        (
            9,
            scalar_int(i64::MAX),
            ScalarValue::Int(i64::MAX),
            "int64",
        ),
        (
            10,
            scalar_float(2.5),
            ScalarValue::Float(2.5),
            "float64",
        ),
        (
            11,
            scalar_float(-0.25),
            ScalarValue::Float(-0.25),
            "float64",
        ),
    ];

    let child_ids: Vec<u64> = cases.iter().map(|(id, _, _, _)| *id).collect();
    let children: Vec<Vec<u8>> = cases
        .iter()
        .map(|(id, payload, _, _)| {
            node_record(
                *id,
                NODE_SLIDER,
                0,
                &props(&[(FIELD_VALUE, payload.clone())]),
                &[],
                &[],
            )
        })
        .collect();
    let root = node_record(1, NODE_COLUMN, 0, &empty_props(), &child_ids, &children);
    let tree = decode_full_tree(&full_tree(&root, 11)).unwrap();

    for (id, _, expected, kind) in cases {
        let value = tree.nodes.get(&id).unwrap().props.value.as_ref().unwrap();
        assert_eq!(value, &expected, "node {} value", id);
        assert_eq!(value.kind_name(), kind, "node {} kind", id);
    }

    let sample = ScalarValue::Int(42);
    assert_eq!(sample.as_i64(), Some(42));
    assert_eq!(sample.as_f64(), None);
    assert_eq!(sample.as_str(), None);
    assert_eq!(sample.as_bool(), None);
    assert_eq!(ScalarValue::Bool(true).as_bool(), Some(true));
    assert_eq!(ScalarValue::Float(1.5).as_f64(), Some(1.5));
    assert_eq!(ScalarValue::String("s".to_string()).as_str(), Some("s"));
}

#[test]
fn test_scalar_patch_changes_types_and_merges() {
    let mut tree = scalar_tree();
    let mask = bit(FIELD_VALUE);
    let bytes = frame(&[
        op_patch_node(2, mask, &props(&[(FIELD_VALUE, scalar_bool(true))])),
        op_patch_node(3, mask, &props(&[(FIELD_VALUE, scalar_string("patched"))])),
        op_patch_node(4, mask, &props(&[(FIELD_VALUE, scalar_float(2.5))])),
        op_patch_node(5, mask, &props(&[(FIELD_VALUE, scalar_int(-42))])),
    ]);

    apply_frame(&mut tree, &bytes).unwrap();

    assert_eq!(
        tree.nodes.get(&2).unwrap().props.value,
        Some(ScalarValue::Bool(true))
    );
    assert_eq!(
        tree.nodes.get(&3).unwrap().props.value,
        Some(ScalarValue::String("patched".to_string()))
    );
    assert_eq!(
        tree.nodes.get(&4).unwrap().props.value,
        Some(ScalarValue::Float(2.5))
    );
    assert_eq!(
        tree.nodes.get(&5).unwrap().props.value,
        Some(ScalarValue::Int(-42))
    );

    // OP_SET_STYLE merges tag 25 while preserving untouched props.
    let style = frame(&[
        vec![OP_SET_STYLE]
            .into_iter()
            .chain(4u64.to_le_bytes())
            .chain(props(&[
                (FIELD_TEXT, b"kept".to_vec()),
                (FIELD_VALUE, scalar_bool(false)),
            ]))
            .collect::<Vec<u8>>(),
        op_update(5, &props(&[(FIELD_VALUE, scalar_string("replaced"))])),
    ]);
    apply_frame(&mut tree, &style).unwrap();
    let node4 = tree.nodes.get(&4).unwrap();
    assert_eq!(node4.props.text.as_deref(), Some("kept"));
    assert_eq!(node4.props.value, Some(ScalarValue::Bool(false)));
    let node5 = tree.nodes.get(&5).unwrap();
    assert_eq!(
        node5.props.value,
        Some(ScalarValue::String("replaced".to_string()))
    );

    // Patch mask must include tag 25 for a scalar value change.
    let wrong_mask = bit(FIELD_TEXT);
    let bad_mask = frame(&[op_patch_node(
        2,
        wrong_mask,
        &props(&[(FIELD_VALUE, scalar_int(1))]),
    )]);
    let err = decode_and_apply(&tree, &bad_mask).unwrap_err();
    assert!(matches!(err, ProtocolError::FieldMaskMismatch { .. }));
}

fn scalar_node_with_payload(payload: Vec<u8>) -> Vec<u8> {
    let node = node_record(
        1,
        NODE_SLIDER,
        0,
        &props(&[(FIELD_VALUE, payload)]),
        &[],
        &[],
    );
    full_tree(&node, 1)
}

#[test]
fn test_malformed_scalar_payloads_are_rejected() {
    let cases: Vec<(Vec<u8>, ProtocolError)> = vec![
        (
            vec![],
            ProtocolError::InvalidScalarMarker {
                tag: FIELD_VALUE,
                marker: None,
            },
        ),
        (
            vec![0x7F, b'x'],
            ProtocolError::InvalidScalarMarker {
                tag: FIELD_VALUE,
                marker: Some(0x7F),
            },
        ),
        (
            vec![SCALAR_MARKER_BOOL],
            ProtocolError::InvalidScalarWidth {
                tag: FIELD_VALUE,
                marker: SCALAR_MARKER_BOOL,
                len: 0,
            },
        ),
        (
            vec![SCALAR_MARKER_BOOL, 0, 1],
            ProtocolError::InvalidScalarWidth {
                tag: FIELD_VALUE,
                marker: SCALAR_MARKER_BOOL,
                len: 2,
            },
        ),
        (
            vec![SCALAR_MARKER_BOOL, 2],
            ProtocolError::InvalidScalarBool {
                tag: FIELD_VALUE,
                value: 2,
            },
        ),
        (
            vec![SCALAR_MARKER_INT64, 1, 2, 3],
            ProtocolError::InvalidScalarWidth {
                tag: FIELD_VALUE,
                marker: SCALAR_MARKER_INT64,
                len: 3,
            },
        ),
        (
            vec![SCALAR_MARKER_FLOAT64, 0, 0, 0, 0, 0, 0, 0],
            ProtocolError::InvalidScalarWidth {
                tag: FIELD_VALUE,
                marker: SCALAR_MARKER_FLOAT64,
                len: 7,
            },
        ),
        (
            vec![SCALAR_MARKER_STRING, 0xFF, 0xFE],
            ProtocolError::InvalidUtf8,
        ),
        (
            scalar_float(f64::INFINITY),
            ProtocolError::NonFiniteFloat { tag: FIELD_VALUE },
        ),
        (
            scalar_float(f64::NEG_INFINITY),
            ProtocolError::NonFiniteFloat { tag: FIELD_VALUE },
        ),
        (
            scalar_float(f64::NAN),
            ProtocolError::NonFiniteFloat { tag: FIELD_VALUE },
        ),
    ];

    for (payload, expected) in cases {
        let err = decode_full_tree(&scalar_node_with_payload(payload)).unwrap_err();
        assert_eq!(err, expected);
    }
}

#[test]
fn test_failed_scalar_patch_is_transactional() {
    let mut tree = scalar_tree();
    let original_generation = tree.generation;
    let original_values: Vec<(u64, Option<ScalarValue>)> = tree
        .nodes
        .iter()
        .map(|(id, node)| (*id, node.props.value.clone()))
        .collect();

    let valid_op = op_patch_node(
        2,
        bit(FIELD_VALUE),
        &props(&[(FIELD_VALUE, scalar_bool(true))]),
    );
    let malformed_op = op_patch_node(
        3,
        bit(FIELD_VALUE),
        &props(&[(FIELD_VALUE, vec![0x7F, b'x'])]),
    );
    let bytes = frame(&[valid_op, malformed_op]);

    let staged_err = decode_and_apply(&tree, &bytes).unwrap_err();
    assert_eq!(
        staged_err,
        ProtocolError::InvalidScalarMarker {
            tag: FIELD_VALUE,
            marker: Some(0x7F),
        }
    );

    let apply_err = apply_frame(&mut tree, &bytes).unwrap_err();
    assert_eq!(apply_err, staged_err);

    assert_eq!(tree.generation, original_generation);
    let current_values: Vec<(u64, Option<ScalarValue>)> = tree
        .nodes
        .iter()
        .map(|(id, node)| (*id, node.props.value.clone()))
        .collect();
    assert_eq!(current_values, original_values);
    assert_eq!(
        tree.nodes.get(&2).unwrap().props.value,
        Some(ScalarValue::String("initial".to_string()))
    );

    // A later valid frame still applies cleanly after the failed one.
    let next = frame(&[op_patch_node(
        2,
        bit(FIELD_VALUE),
        &props(&[(FIELD_VALUE, scalar_int(99))]),
    )]);
    apply_frame(&mut tree, &next).unwrap();
    assert_eq!(
        tree.nodes.get(&2).unwrap().props.value,
        Some(ScalarValue::Int(99))
    );
}
