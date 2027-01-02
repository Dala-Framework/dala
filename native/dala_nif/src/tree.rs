// Patch-based rendering structures

use crate::protocol_generated::*;
use std::collections::HashMap;
use std::hash::{Hash, Hasher};

// NodeId - using u64 for cheap, stable identity
pub type NodeId = u64;

// NodeKind - represents the type of UI node.
// The discriminant values are the canonical v5 protocol node kind IDs
// generated from priv/protocol/v5.json (append-only, matches the Elixir
// Dala.Ui.Component catalog order).
#[repr(u8)]
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum NodeKind {
    ActivityIndicator = 0,
    AppBar = 1,
    Avatar = 2,
    Badge = 3,
    BottomSheet = 4,
    Box = 5,
    Button = 6,
    CameraPreview = 7,
    Card = 8,
    Carousel = 9,
    Checkbox = 10,
    Chip = 11,
    Column = 12,
    DatePicker = 13,
    Divider = 14,
    EmptyState = 15,
    Fab = 16,
    Grid = 17,
    Icon = 18,
    IconButton = 19,
    Image = 20,
    List = 21,
    ListItem = 22,
    Menu = 23,
    Modal = 24,
    NativeView = 25,
    NavBar = 26,
    NavDrawer = 27,
    NavRail = 28,
    Pressable = 29,
    ProgressBar = 30,
    Radio = 31,
    RefreshControl = 32,
    Row = 33,
    SafeArea = 34,
    Scroll = 35,
    SearchBar = 36,
    SegmentedButton = 37,
    Skeleton = 38,
    Slider = 39,
    Snackbar = 40,
    Spacer = 41,
    StatusBar = 42,
    Stepper = 43,
    Switch = 44,
    TabBar = 45,
    Text = 46,
    TextField = 47,
    TimePicker = 48,
    Toggle = 49,
    Tooltip = 50,
    Video = 51,
    WebView = 52,
    DropdownSelect = 53,
    Link = 54,
    Pager = 55,
    RichText = 56,
    SwipeActions = 57,
}

impl NodeKind {
    pub fn from_u8(byte: u8) -> Option<Self> {
        match byte {
            NODE_ACTIVITY_INDICATOR => Some(NodeKind::ActivityIndicator),
            NODE_APP_BAR => Some(NodeKind::AppBar),
            NODE_AVATAR => Some(NodeKind::Avatar),
            NODE_BADGE => Some(NodeKind::Badge),
            NODE_BOTTOM_SHEET => Some(NodeKind::BottomSheet),
            NODE_BOX => Some(NodeKind::Box),
            NODE_BUTTON => Some(NodeKind::Button),
            NODE_CAMERA_PREVIEW => Some(NodeKind::CameraPreview),
            NODE_CARD => Some(NodeKind::Card),
            NODE_CAROUSEL => Some(NodeKind::Carousel),
            NODE_CHECKBOX => Some(NodeKind::Checkbox),
            NODE_CHIP => Some(NodeKind::Chip),
            NODE_COLUMN => Some(NodeKind::Column),
            NODE_DATE_PICKER => Some(NodeKind::DatePicker),
            NODE_DIVIDER => Some(NodeKind::Divider),
            NODE_EMPTY_STATE => Some(NodeKind::EmptyState),
            NODE_FAB => Some(NodeKind::Fab),
            NODE_GRID => Some(NodeKind::Grid),
            NODE_ICON => Some(NodeKind::Icon),
            NODE_ICON_BUTTON => Some(NodeKind::IconButton),
            NODE_IMAGE => Some(NodeKind::Image),
            NODE_LIST => Some(NodeKind::List),
            NODE_LIST_ITEM => Some(NodeKind::ListItem),
            NODE_MENU => Some(NodeKind::Menu),
            NODE_MODAL => Some(NodeKind::Modal),
            NODE_NATIVE_VIEW => Some(NodeKind::NativeView),
            NODE_NAV_BAR => Some(NodeKind::NavBar),
            NODE_NAV_DRAWER => Some(NodeKind::NavDrawer),
            NODE_NAV_RAIL => Some(NodeKind::NavRail),
            NODE_PRESSABLE => Some(NodeKind::Pressable),
            NODE_PROGRESS_BAR => Some(NodeKind::ProgressBar),
            NODE_RADIO => Some(NodeKind::Radio),
            NODE_REFRESH_CONTROL => Some(NodeKind::RefreshControl),
            NODE_ROW => Some(NodeKind::Row),
            NODE_SAFE_AREA => Some(NodeKind::SafeArea),
            NODE_SCROLL => Some(NodeKind::Scroll),
            NODE_SEARCH_BAR => Some(NodeKind::SearchBar),
            NODE_SEGMENTED_BUTTON => Some(NodeKind::SegmentedButton),
            NODE_SKELETON => Some(NodeKind::Skeleton),
            NODE_SLIDER => Some(NodeKind::Slider),
            NODE_SNACKBAR => Some(NodeKind::Snackbar),
            NODE_SPACER => Some(NodeKind::Spacer),
            NODE_STATUS_BAR => Some(NodeKind::StatusBar),
            NODE_STEPPER => Some(NodeKind::Stepper),
            NODE_SWITCH => Some(NodeKind::Switch),
            NODE_TAB_BAR => Some(NodeKind::TabBar),
            NODE_TEXT => Some(NodeKind::Text),
            NODE_TEXT_FIELD => Some(NodeKind::TextField),
            NODE_TIME_PICKER => Some(NodeKind::TimePicker),
            NODE_TOGGLE => Some(NodeKind::Toggle),
            NODE_TOOLTIP => Some(NodeKind::Tooltip),
            NODE_VIDEO => Some(NodeKind::Video),
            NODE_WEBVIEW => Some(NodeKind::WebView),
            NODE_DROPDOWN_SELECT => Some(NodeKind::DropdownSelect),
            NODE_LINK => Some(NodeKind::Link),
            NODE_PAGER => Some(NodeKind::Pager),
            NODE_RICH_TEXT => Some(NodeKind::RichText),
            NODE_SWIPE_ACTIONS => Some(NodeKind::SwipeActions),
            _ => None,
        }
    }

    pub fn as_u8(self) -> u8 {
        self as u8
    }
}

// FlexDirection
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub enum FlexDirection {
    Row,
    #[default]
    Column,
}

impl FlexDirection {
    pub fn as_byte(self) -> u8 {
        match self {
            FlexDirection::Row => 1,
            FlexDirection::Column => 0,
        }
    }
}

// JustifyContent
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub enum JustifyContent {
    #[default]
    Start,
    Center,
    End,
    SpaceBetween,
}

impl JustifyContent {
    pub fn as_byte(self) -> u8 {
        match self {
            JustifyContent::Start => 0,
            JustifyContent::Center => 1,
            JustifyContent::End => 2,
            JustifyContent::SpaceBetween => 3,
        }
    }
}

// AlignItems
#[derive(Debug, Clone, Copy, PartialEq, Default)]
pub enum AlignItems {
    #[default]
    Start,
    Center,
    End,
    Stretch,
}

impl AlignItems {
    pub fn as_byte(self) -> u8 {
        match self {
            AlignItems::Start => 0,
            AlignItems::Center => 1,
            AlignItems::End => 2,
            AlignItems::Stretch => 3,
        }
    }
}

// Constraints for layout
#[derive(Clone, Copy)]
#[allow(dead_code)]
pub struct Constraints {
    pub max_width: f32,
    pub max_height: f32,
}

/// Typed value carried by property tag 25 (`value` / `selected_value`).
#[derive(Debug, Clone, PartialEq)]
#[allow(dead_code)]
pub enum ScalarValue {
    String(String),
    Bool(bool),
    Int(i64),
    Float(f64),
}

#[allow(dead_code)]
impl ScalarValue {
    /// Canonical scalar kind name used by protocol vectors and renderers.
    pub fn kind_name(&self) -> &'static str {
        match self {
            ScalarValue::String(_) => "string",
            ScalarValue::Bool(_) => "bool",
            ScalarValue::Int(_) => "int64",
            ScalarValue::Float(_) => "float64",
        }
    }

    pub fn as_str(&self) -> Option<&str> {
        match self {
            ScalarValue::String(value) => Some(value.as_str()),
            _ => None,
        }
    }

    pub fn as_bool(&self) -> Option<bool> {
        match self {
            ScalarValue::Bool(value) => Some(*value),
            _ => None,
        }
    }

    pub fn as_i64(&self) -> Option<i64> {
        match self {
            ScalarValue::Int(value) => Some(*value),
            _ => None,
        }
    }

    pub fn as_f64(&self) -> Option<f64> {
        match self {
            ScalarValue::Float(value) => Some(*value),
            _ => None,
        }
    }
}

// Props - all visual, content, and layout properties in one struct
#[derive(Debug, Clone, PartialEq, Default)]
pub struct Props {
    // Content props
    pub text: Option<String>,
    pub title: Option<String>,
    pub color: Option<String>,
    pub background: Option<String>,
    // Layout props (formerly in Style)
    pub width: Option<f32>,
    pub height: Option<f32>,
    pub padding: Option<f32>,
    pub flex_grow: Option<f32>,
    pub flex_direction: FlexDirection,
    pub justify_content: JustifyContent,
    pub align_items: AlignItems,
    // Extended canonical props (v5 non-event tags)
    pub thickness: Option<f32>,
    pub fixed_size: Option<f32>,
    pub label: Option<String>,
    pub url: Option<String>,
    pub placeholder: Option<String>,
    pub disabled: Option<bool>,
    pub underline: Option<bool>,
    pub show_indicator: Option<bool>,
    pub index: Option<i32>,
    pub value: Option<ScalarValue>,
    pub options: Option<serde_json::Value>,
    pub spans: Option<serde_json::Value>,
    pub leading_actions: Option<serde_json::Value>,
    pub trailing_actions: Option<serde_json::Value>,
}

#[allow(dead_code)]
impl Props {
    /// Resolve flex_direction with a default fallback
    pub fn flex_direction(&self) -> FlexDirection {
        self.flex_direction
    }

    /// Resolve justify_content with a default fallback
    pub fn justify_content(&self) -> JustifyContent {
        self.justify_content
    }

    /// Resolve align_items with a default fallback
    pub fn align_items(&self) -> AlignItems {
        self.align_items
    }

    /// Resolve flex_grow, defaulting to 0.0
    pub fn flex_grow_val(&self) -> f32 {
        self.flex_grow.unwrap_or(0.0)
    }

    /// Resolve padding, defaulting to 0.0
    pub fn padding_val(&self) -> f32 {
        self.padding.unwrap_or(0.0)
    }
}

// Layout - cached layout information
#[derive(Debug, Clone, Copy, Default)]
#[allow(dead_code)]
pub struct Layout {
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
}

/// One event handler binding on a node: canonical event kind + registration id.
#[derive(Debug, Clone, PartialEq, Eq)]
#[allow(dead_code)]
pub struct EventBinding {
    pub kind: u8,
    pub reg_id: u64,
}

// Node - the main UI tree node
#[derive(Debug, Clone)]
#[allow(dead_code)]
pub struct Node {
    pub id: NodeId,
    pub kind: NodeKind,
    pub props: Props,
    pub event_bindings: Vec<EventBinding>,
    pub parent: Option<NodeId>,
    pub children: Vec<NodeId>,
    pub layout: Layout,
    pub dirty_layout: bool,
    pub dirty_paint: bool,
    pub layout_hash: u64,
}

#[allow(dead_code)]
impl Node {
    /// Compute the canonical v5 FNV-1a 64-bit layout hash.
    /// Must match Dala.Protocol.Hash.layout_hash/3 in Elixir.
    pub fn compute_layout_hash(&self) -> u64 {
        const FNV_OFFSET_BASIS: u64 = 14_695_981_039_346_656_037;
        const FNV_PRIME: u64 = 1_099_511_628_211;

        fn feed(hash: &mut u64, bytes: &[u8]) {
            for &byte in bytes {
                *hash ^= byte as u64;
                *hash = hash.wrapping_mul(FNV_PRIME);
            }
        }

        fn feed_optional_f32(hash: &mut u64, value: Option<f32>) {
            match value {
                Some(v) => {
                    feed(hash, &[1]);
                    feed(hash, &v.to_bits().to_le_bytes());
                }
                None => feed(hash, &[0]),
            }
        }

        let mut hash = FNV_OFFSET_BASIS;
        feed(&mut hash, &[self.kind.as_u8()]);
        feed_optional_f32(&mut hash, self.props.width);
        feed_optional_f32(&mut hash, self.props.height);
        feed_optional_f32(&mut hash, self.props.padding);
        feed_optional_f32(&mut hash, self.props.flex_grow);
        feed(&mut hash, &[self.props.flex_direction.as_byte()]);
        feed(&mut hash, &[self.props.justify_content.as_byte()]);
        feed(&mut hash, &[self.props.align_items.as_byte()]);
        feed(&mut hash, &(self.children.len() as u32).to_le_bytes());
        hash
    }
}

// Patch - represents a change to apply to the tree
#[derive(Debug, Clone)]
#[allow(dead_code)]
pub enum Patch {
    Insert {
        parent: NodeId,
        index: usize,
        node: Node,
    },
    Remove {
        id: NodeId,
    },
    UpdateProps {
        id: NodeId,
        props: Props,
    },
    UpdateEvents {
        id: NodeId,
        bindings: Vec<EventBinding>,
    },
}

// Tree - the retained UI tree
#[derive(Clone, Debug)]
pub struct Tree {
    pub nodes: HashMap<NodeId, Node>,
    pub root: Option<NodeId>,
    pub generation: u64,
    pub dirty_layout: Vec<NodeId>,
    pub dirty_paint: Vec<NodeId>,
}

#[allow(dead_code)]
impl Tree {
    pub fn new() -> Self {
        Tree {
            nodes: HashMap::new(),
            root: None,
            generation: 0,
            dirty_layout: Vec::new(),
            dirty_paint: Vec::new(),
        }
    }

    /// Clear all nodes from the tree
    pub fn clear(&mut self) {
        self.nodes.clear();
        self.root = None;
        self.generation = 0;
        self.dirty_layout.clear();
        self.dirty_paint.clear();
    }

    /// Set the root node of the tree
    pub fn set_root(&mut self, node: Node) {
        let id = node.id;
        self.nodes.insert(id, node);
        self.root = Some(id);
        self.mark_dirty_layout(id);
    }

    /// Build a tree from a fully decoded node map.
    pub fn from_nodes(root: Option<NodeId>, nodes: HashMap<NodeId, Node>, generation: u64) -> Self {
        let mut tree = Tree {
            nodes,
            root,
            generation,
            dirty_layout: Vec::new(),
            dirty_paint: Vec::new(),
        };

        if let Some(root_id) = root {
            tree.mark_dirty_layout(root_id);
            tree.dirty_paint.push(root_id);
        }

        tree
    }

    /// Insert a decoded subtree (root plus descendants) under `parent`.
    pub fn insert_subtree(
        &mut self,
        parent: NodeId,
        index: usize,
        mut root: Node,
        nodes: HashMap<NodeId, Node>,
    ) -> Result<(), String> {
        if !self.nodes.contains_key(&parent) {
            return Err(format!("unknown parent node {}", parent));
        }

        let root_id = root.id;

        for id in nodes.keys().chain(std::iter::once(&root_id)) {
            if self.nodes.contains_key(id) {
                return Err(format!("duplicate node id {}", id));
            }
        }

        root.parent = Some(parent);
        root.dirty_layout = true;
        root.dirty_paint = true;

        let mut all = nodes;
        all.insert(root_id, root);
        self.nodes.extend(all);

        if let Some(parent_node) = self.nodes.get_mut(&parent) {
            if index <= parent_node.children.len() {
                parent_node.children.insert(index, root_id);
            } else {
                parent_node.children.push(root_id);
            }
        }

        self.mark_dirty_layout(parent);
        Ok(())
    }

    /// Replace `old_id` and its subtree with a decoded subtree, preserving
    /// the node's parent and position.
    pub fn replace_subtree(
        &mut self,
        old_id: NodeId,
        mut root: Node,
        nodes: HashMap<NodeId, Node>,
    ) -> Result<(), String> {
        let old_node = match self.nodes.get(&old_id) {
            Some(node) => node.clone(),
            None => return Err(format!("unknown node id {}", old_id)),
        };

        let was_root = self.root == Some(old_id);
        let parent_id = old_node.parent;
        let parent_index = match parent_id {
            Some(pid) => match self.nodes.get(&pid) {
                Some(parent) => parent.children.iter().position(|&c| c == old_id),
                None => return Err(format!("unknown parent node {}", pid)),
            },
            None => None,
        };

        let mut to_remove = Vec::new();
        let mut stack = vec![old_id];
        let mut seen = std::collections::HashSet::new();
        while let Some(id) = stack.pop() {
            if !seen.insert(id) {
                continue;
            }
            to_remove.push(id);
            if let Some(node) = self.nodes.get(&id) {
                for child in &node.children {
                    stack.push(*child);
                }
            }
        }

        for id in &to_remove {
            self.nodes.remove(id);
        }

        if was_root {
            self.root = None;
        }

        let root_id = root.id;
        for id in nodes.keys().chain(std::iter::once(&root_id)) {
            if self.nodes.contains_key(id) {
                return Err(format!("duplicate node id {}", id));
            }
        }

        if let Some(pid) = parent_id {
            if !self.nodes.contains_key(&pid) {
                return Err(format!("unknown parent node {}", pid));
            }
            root.parent = Some(pid);
        } else {
            root.parent = None;
        }

        root.dirty_layout = true;
        root.dirty_paint = true;

        let mut all = nodes;
        all.insert(root_id, root);
        self.nodes.extend(all);

        if let Some(pid) = parent_id {
            if let Some(parent) = self.nodes.get_mut(&pid) {
                match parent_index {
                    Some(idx) if idx < parent.children.len() => {
                        parent.children[idx] = root_id;
                    }
                    _ => parent.children.push(root_id),
                }
            }
            self.mark_dirty_layout(pid);
        } else {
            self.root = Some(root_id);
            self.mark_dirty_layout(root_id);
        }

        Ok(())
    }

    // Apply a list of patches
    pub fn apply_patches(&mut self, patches: Vec<Patch>) {
        for patch in patches {
            self.apply_patch(patch);
        }

        self.recompute_layout();
        self.repaint();
    }

    // Apply a single patch
    pub fn apply_patch(&mut self, patch: Patch) {
        match patch {
            Patch::Insert {
                parent,
                index,
                mut node,
            } => {
                // Compute layout_hash when the caller did not provide one.
                if node.layout_hash == 0 {
                    node.layout_hash = node.compute_layout_hash();
                }
                self.insert(parent, index, node);
            }
            Patch::Remove { id } => {
                self.remove(id);
            }
            Patch::UpdateProps { id, props } => {
                self.update_props(id, props);
            }
            Patch::UpdateEvents { id, bindings } => {
                if let Some(node) = self.nodes.get_mut(&id) {
                    node.event_bindings = bindings;
                }
            }
        }
    }

    // Insert a new node
    fn insert(&mut self, parent_id: NodeId, index: usize, mut node: Node) {
        let id = node.id;

        node.parent = Some(parent_id);
        node.dirty_layout = true;
        node.dirty_paint = true;

        self.nodes.insert(id, node);

        if let Some(parent) = self.nodes.get_mut(&parent_id) {
            if index <= parent.children.len() {
                parent.children.insert(index, id);
            } else {
                parent.children.push(id);
            }
        }

        self.mark_dirty_layout(parent_id);
    }

    // Remove a node and its subtree
    fn remove(&mut self, id: NodeId) {
        if let Some(node) = self.nodes.remove(&id) {
            if self.root == Some(id) {
                self.root = None;
            }

            // Remove from parent's children
            if let Some(parent_id) = node.parent {
                if let Some(parent) = self.nodes.get_mut(&parent_id) {
                    parent.children.retain(|&c| c != id);
                    self.mark_dirty_layout(parent_id);
                }
            }

            // Recursively remove children
            for child_id in node.children {
                self.remove(child_id);
            }
        }
    }

    // Update props on an existing node
    fn update_props(&mut self, id: NodeId, new_props: Props) {
        // Check if props actually changed and compute layout hash
        let (should_mark_dirty_layout, should_mark_dirty_paint) = {
            if let Some(node) = self.nodes.get(&id) {
                if node.props != new_props {
                    let old_hash = node.layout_hash;
                    let mut temp_node = node.clone();
                    temp_node.props = new_props.clone();
                    let new_hash = temp_node.compute_layout_hash();
                    (old_hash != new_hash, true)
                } else {
                    (false, false)
                }
            } else {
                return;
            }
        };

        if let Some(node) = self.nodes.get_mut(&id) {
            if node.props != new_props {
                node.props = new_props;
                let new_hash = node.compute_layout_hash();
                node.layout_hash = new_hash;

                if should_mark_dirty_layout {
                    node.dirty_layout = true;
                }
                if should_mark_dirty_paint {
                    node.dirty_paint = true;
                }
            }
        }

        if should_mark_dirty_layout {
            self.mark_dirty_layout(id);
        }
    }

    // Mark a node as dirty (needs layout recalculation)
    fn mark_dirty_layout(&mut self, id: NodeId) {
        if !self.dirty_layout.contains(&id) {
            self.dirty_layout.push(id);

            // Mark parent as dirty too
            if let Some(node) = self.nodes.get(&id) {
                if let Some(parent_id) = node.parent {
                    self.mark_dirty_layout(parent_id);
                }
            }
        }
    }

    // Recompute layout for dirty nodes
    pub(crate) fn recompute_layout(&mut self) {
        if let Some(root) = self.root {
            let constraints = Constraints {
                max_width: 800.0,
                max_height: 600.0,
            };

            self.layout_node(root, constraints);
        }
    }

    // Layout a single node
    fn layout_node(&mut self, id: NodeId, constraints: Constraints) -> Layout {
        let (flex_direction, children, _kind) = {
            if let Some(node) = self.nodes.get(&id) {
                (
                    node.props.flex_direction(),
                    node.children.clone(),
                    node.kind,
                )
            } else {
                return Layout::default();
            }
        };

        // Check if node is dirty
        if let Some(node) = self.nodes.get(&id) {
            if !node.dirty_layout && node.layout.width > 0.0 {
                return node.layout;
            }
        }

        if children.is_empty() {
            return self.layout_leaf(id, constraints);
        }

        match flex_direction {
            FlexDirection::Column => self.layout_column(id, constraints),
            FlexDirection::Row => self.layout_row(id, constraints),
        }
    }

    // Layout for leaf nodes (no children)
    fn layout_leaf(&mut self, id: NodeId, constraints: Constraints) -> Layout {
        let node = self.nodes.get_mut(&id).unwrap();

        let width = node.props.width.unwrap_or(constraints.max_width);
        let height = node.props.height.unwrap_or(20.0);

        node.layout.width = width;
        node.layout.height = height;

        node.dirty_layout = false;
        node.layout
    }

    // Column layout (main axis: Y)
    fn layout_column(&mut self, id: NodeId, constraints: Constraints) -> Layout {
        let (flex_direction, justify_content, align_items, padding, children) = {
            let node = self.nodes.get(&id).unwrap();
            (
                node.props.flex_direction(),
                node.props.justify_content(),
                node.props.align_items(),
                node.props.padding_val(),
                node.children.clone(),
            )
        };

        // flex_direction is Column here by caller convention, but read from props
        let _ = flex_direction;
        let inner_width = constraints.max_width - padding * 2.0;

        // 1. First pass: measure children
        let mut total_fixed_height = 0.0;
        let mut total_flex = 0.0;

        let mut child_layouts: Vec<(NodeId, Option<Layout>)> = Vec::new();

        for child_id in &children {
            let child = self.nodes.get(child_id).unwrap();

            if child.props.flex_grow_val() > 0.0 {
                total_flex += child.props.flex_grow_val();
                child_layouts.push((*child_id, None));
            } else {
                let layout = self.layout_node(
                    *child_id,
                    Constraints {
                        max_width: inner_width,
                        max_height: constraints.max_height,
                    },
                );
                total_fixed_height += layout.height;
                child_layouts.push((*child_id, Some(layout)));
            }
        }

        // 2. Distribute remaining space
        let remaining = (constraints.max_height - total_fixed_height - padding * 2.0).max(0.0);

        for (child_id, layout_opt) in &mut child_layouts {
            if layout_opt.is_none() {
                let child = self.nodes.get(child_id).unwrap();
                let flex = child.props.flex_grow_val();

                let height = if total_flex > 0.0 {
                    remaining * (flex / total_flex)
                } else {
                    0.0
                };

                let layout = self.layout_node(
                    *child_id,
                    Constraints {
                        max_width: inner_width,
                        max_height: height,
                    },
                );

                *layout_opt = Some(layout);
            }
        }

        // 3. Position children (justify_content)
        let total_height: f32 = child_layouts.iter().map(|(_, l)| l.unwrap().height).sum();

        let mut y = padding;

        let gap = match justify_content {
            JustifyContent::Start => 0.0,
            JustifyContent::End => constraints.max_height - total_height - padding * 2.0,
            JustifyContent::Center => (constraints.max_height - total_height) / 2.0,
            JustifyContent::SpaceBetween => {
                if children.len() > 1 {
                    (constraints.max_height - total_height - padding * 2.0)
                        / (children.len() - 1) as f32
                } else {
                    0.0
                }
            }
        };

        // 4. Apply positions + align_items
        for (i, (child_id, layout_opt)) in child_layouts.iter().enumerate() {
            let mut layout = layout_opt.unwrap();

            // align_items (cross axis)
            match align_items {
                AlignItems::Start => layout.x = padding,
                AlignItems::Center => layout.x = (constraints.max_width - layout.width) / 2.0,
                AlignItems::End => layout.x = constraints.max_width - layout.width - padding,
                AlignItems::Stretch => {
                    layout.x = padding;
                    layout.width = inner_width;
                }
            }

            layout.y = y;

            let child = self.nodes.get_mut(child_id).unwrap();
            child.layout = layout;
            child.dirty_layout = false;
            child.dirty_paint = true;

            y += layout.height;

            if matches!(justify_content, JustifyContent::SpaceBetween) || i == 0 {
                y += gap;
            }
        }

        // 5. Set own layout
        let node = self.nodes.get_mut(&id).unwrap();
        node.layout.width = constraints.max_width;
        node.layout.height = constraints.max_height;

        node.layout
    }

    // Row layout (main axis: X)
    fn layout_row(&mut self, id: NodeId, constraints: Constraints) -> Layout {
        let (flex_direction, justify_content, align_items, padding, children) = {
            let node = self.nodes.get(&id).unwrap();
            (
                node.props.flex_direction(),
                node.props.justify_content(),
                node.props.align_items(),
                node.props.padding_val(),
                node.children.clone(),
            )
        };

        let _ = flex_direction;
        let inner_height = constraints.max_height - padding * 2.0;

        // 1. First pass: measure children
        let mut total_fixed_width = 0.0;
        let mut total_flex = 0.0;

        let mut child_layouts: Vec<(NodeId, Option<Layout>)> = Vec::new();

        for child_id in &children {
            let child = self.nodes.get(child_id).unwrap();

            if child.props.flex_grow_val() > 0.0 {
                total_flex += child.props.flex_grow_val();
                child_layouts.push((*child_id, None));
            } else {
                let layout = self.layout_node(
                    *child_id,
                    Constraints {
                        max_width: constraints.max_width,
                        max_height: inner_height,
                    },
                );
                total_fixed_width += layout.width;
                child_layouts.push((*child_id, Some(layout)));
            }
        }

        // 2. Distribute remaining space
        let remaining = (constraints.max_width - total_fixed_width - padding * 2.0).max(0.0);

        for (child_id, layout_opt) in &mut child_layouts {
            if layout_opt.is_none() {
                let child = self.nodes.get(child_id).unwrap();
                let flex = child.props.flex_grow_val();

                let width = if total_flex > 0.0 {
                    remaining * (flex / total_flex)
                } else {
                    0.0
                };

                let layout = self.layout_node(
                    *child_id,
                    Constraints {
                        max_width: width,
                        max_height: inner_height,
                    },
                );

                *layout_opt = Some(layout);
            }
        }

        // 3. Position children (justify_content)
        let total_width: f32 = child_layouts.iter().map(|(_, l)| l.unwrap().width).sum();

        let mut x = padding;

        let gap = match justify_content {
            JustifyContent::Start => 0.0,
            JustifyContent::End => constraints.max_width - total_width - padding * 2.0,
            JustifyContent::Center => (constraints.max_width - total_width) / 2.0,
            JustifyContent::SpaceBetween => {
                if children.len() > 1 {
                    (constraints.max_width - total_width - padding * 2.0)
                        / (children.len() - 1) as f32
                } else {
                    0.0
                }
            }
        };

        // 4. Apply positions + align_items
        for (i, (child_id, layout_opt)) in child_layouts.iter().enumerate() {
            let mut layout = layout_opt.unwrap();

            // align_items (cross axis)
            match align_items {
                AlignItems::Start => layout.y = padding,
                AlignItems::Center => layout.y = (constraints.max_height - layout.height) / 2.0,
                AlignItems::End => layout.y = constraints.max_height - layout.height - padding,
                AlignItems::Stretch => {
                    layout.y = padding;
                    layout.height = inner_height;
                }
            }

            layout.x = x;

            let child = self.nodes.get_mut(child_id).unwrap();
            child.layout = layout;
            child.dirty_layout = false;
            child.dirty_paint = true;

            x += layout.width;

            if matches!(justify_content, JustifyContent::SpaceBetween) || i == 0 {
                x += gap;
            }
        }

        // 5. Set own layout
        let node = self.nodes.get_mut(&id).unwrap();
        node.layout.width = constraints.max_width;
        node.layout.height = constraints.max_height;

        node.layout
    }

    // Repaint dirty nodes
    fn repaint(&mut self) {
        let dirty_nodes: Vec<(NodeId, NodeKind, Layout)> = self
            .nodes
            .iter()
            .filter(|(_, node)| node.dirty_paint)
            .map(|(id, node)| (*id, node.kind, node.layout))
            .collect();

        for (id, kind, layout) in dirty_nodes {
            Self::draw_node_static(&kind, &layout);
            if let Some(node) = self.nodes.get_mut(&id) {
                node.dirty_paint = false;
            }
        }
    }

    // Draw a single node (static, no self borrow)
    fn draw_node_static(kind: &NodeKind, layout: &Layout) {
        match kind {
            NodeKind::Column
            | NodeKind::Row
            | NodeKind::Box
            | NodeKind::Scroll
            | NodeKind::Modal
            | NodeKind::Pressable
            | NodeKind::SafeArea
            | NodeKind::Card
            | NodeKind::Badge
            | NodeKind::BottomSheet
            | NodeKind::Tooltip => {
                // Container nodes don't draw anything themselves
            }
            _ => {
                println!("Draw {:?} at ({}, {})", kind, layout.x, layout.y);
            }
        }
    }
}

// Helper to convert Elixir-style ID to NodeId (u64)
#[allow(dead_code)]
pub fn hash_id(id: &str) -> NodeId {
    let mut hasher = std::collections::hash_map::DefaultHasher::new();
    id.hash(&mut hasher);
    hasher.finish()
}
