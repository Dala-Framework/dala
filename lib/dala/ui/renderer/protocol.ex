defmodule Dala.Ui.Renderer.Protocol do
  @moduledoc """
  Generated protocol constants for Dala UI binary protocol v4.

  Source: `priv/protocol/v4.json`.
  Regenerate with `mix dala.protocol.gen`. Do not edit by hand.
  """

  # credo:disable-for-this-file Credo.Check.Readability.Specs

  @version 4
  @magic_byte_0 218
  @magic_byte_1 161
  @header_size 12
  @msg_types %{:full_tree => 1, :patch_frame => 2}
  @opcodes %{
    :create_node => 1,
    :event => 8,
    :patch_node => 4,
    :register_string => 5,
    :remove => 2,
    :replace_node => 9,
    :set_style => 7,
    :set_text => 6,
    :update => 3
  }
  @reserved_opcodes %{:frame_begin => 0, :frame_end => 255}
  @kind_order [
    :activity_indicator,
    :app_bar,
    :avatar,
    :badge,
    :bottom_sheet,
    :box,
    :button,
    :camera_preview,
    :card,
    :carousel,
    :checkbox,
    :chip,
    :column,
    :date_picker,
    :divider,
    :empty_state,
    :fab,
    :grid,
    :icon,
    :icon_button,
    :image,
    :list,
    :list_item,
    :menu,
    :modal,
    :native_view,
    :nav_bar,
    :nav_drawer,
    :nav_rail,
    :pressable,
    :progress_bar,
    :radio,
    :refresh_control,
    :row,
    :safe_area,
    :scroll,
    :search_bar,
    :segmented_button,
    :skeleton,
    :slider,
    :snackbar,
    :spacer,
    :status_bar,
    :stepper,
    :switch,
    :tab_bar,
    :text,
    :text_field,
    :time_picker,
    :toggle,
    :tooltip,
    :video,
    :webview,
    :dropdown_select,
    :link,
    :pager,
    :rich_text,
    :swipe_actions
  ]
  @kind_to_byte %{
    :activity_indicator => 0,
    :app_bar => 1,
    :avatar => 2,
    :badge => 3,
    :bottom_sheet => 4,
    :box => 5,
    :button => 6,
    :camera_preview => 7,
    :card => 8,
    :carousel => 9,
    :checkbox => 10,
    :chip => 11,
    :column => 12,
    :date_picker => 13,
    :divider => 14,
    :dropdown_select => 53,
    :empty_state => 15,
    :fab => 16,
    :grid => 17,
    :icon => 18,
    :icon_button => 19,
    :image => 20,
    :link => 54,
    :list => 21,
    :list_item => 22,
    :menu => 23,
    :modal => 24,
    :native_view => 25,
    :nav_bar => 26,
    :nav_drawer => 27,
    :nav_rail => 28,
    :pager => 55,
    :pressable => 29,
    :progress_bar => 30,
    :radio => 31,
    :refresh_control => 32,
    :rich_text => 56,
    :row => 33,
    :safe_area => 34,
    :scroll => 35,
    :search_bar => 36,
    :segmented_button => 37,
    :skeleton => 38,
    :slider => 39,
    :snackbar => 40,
    :spacer => 41,
    :status_bar => 42,
    :stepper => 43,
    :swipe_actions => 57,
    :switch => 44,
    :tab_bar => 45,
    :text => 46,
    :text_field => 47,
    :time_picker => 48,
    :toggle => 49,
    :tooltip => 50,
    :video => 51,
    :webview => 52
  }
  @byte_to_kind %{
    0 => :activity_indicator,
    1 => :app_bar,
    10 => :checkbox,
    11 => :chip,
    12 => :column,
    13 => :date_picker,
    14 => :divider,
    15 => :empty_state,
    16 => :fab,
    17 => :grid,
    18 => :icon,
    19 => :icon_button,
    2 => :avatar,
    20 => :image,
    21 => :list,
    22 => :list_item,
    23 => :menu,
    24 => :modal,
    25 => :native_view,
    26 => :nav_bar,
    27 => :nav_drawer,
    28 => :nav_rail,
    29 => :pressable,
    3 => :badge,
    30 => :progress_bar,
    31 => :radio,
    32 => :refresh_control,
    33 => :row,
    34 => :safe_area,
    35 => :scroll,
    36 => :search_bar,
    37 => :segmented_button,
    38 => :skeleton,
    39 => :slider,
    4 => :bottom_sheet,
    40 => :snackbar,
    41 => :spacer,
    42 => :status_bar,
    43 => :stepper,
    44 => :switch,
    45 => :tab_bar,
    46 => :text,
    47 => :text_field,
    48 => :time_picker,
    49 => :toggle,
    5 => :box,
    50 => :tooltip,
    51 => :video,
    52 => :webview,
    53 => :dropdown_select,
    54 => :link,
    55 => :pager,
    56 => :rich_text,
    57 => :swipe_actions,
    6 => :button,
    7 => :camera_preview,
    8 => :card,
    9 => :carousel
  }
  @property_to_tag %{
    :align_items => 12,
    :background => 4,
    :background_interned => 131,
    :color => 3,
    :color_interned => 130,
    :disabled => 21,
    :fixed_size => 14,
    :flex_direction => 10,
    :flex_grow => 9,
    :height => 7,
    :index => 24,
    :justify_content => 11,
    :label => 18,
    :leading_actions => 28,
    :on_action => 16,
    :on_change => 15,
    :on_dismiss => 17,
    :on_tap => 5,
    :options => 26,
    :padding => 8,
    :placeholder => 20,
    :selected_page => 24,
    :selected_value => 25,
    :show_indicator => 23,
    :spans => 27,
    :text => 1,
    :text_interned => 128,
    :thickness => 13,
    :title => 2,
    :title_interned => 129,
    :trailing_actions => 29,
    :underline => 22,
    :url => 19,
    :value => 25,
    :width => 6
  }
  @tag_to_property %{
    1 => :text,
    10 => :flex_direction,
    11 => :justify_content,
    12 => :align_items,
    128 => :text_interned,
    129 => :title_interned,
    13 => :thickness,
    130 => :color_interned,
    131 => :background_interned,
    14 => :fixed_size,
    15 => :on_change,
    16 => :on_action,
    17 => :on_dismiss,
    18 => :label,
    19 => :url,
    2 => :title,
    20 => :placeholder,
    21 => :disabled,
    22 => :underline,
    23 => :show_indicator,
    24 => :index,
    25 => :value,
    26 => :options,
    27 => :spans,
    28 => :leading_actions,
    29 => :trailing_actions,
    3 => :color,
    4 => :background,
    5 => :on_tap,
    6 => :width,
    7 => :height,
    8 => :padding,
    9 => :flex_grow
  }
  @property_types %{
    1 => "string",
    10 => "enum8",
    11 => "enum8",
    12 => "enum8",
    128 => "u16",
    129 => "u16",
    13 => "f32",
    130 => "u16",
    131 => "u16",
    14 => "f32",
    15 => "u64",
    16 => "u64",
    17 => "u64",
    18 => "string",
    19 => "string",
    2 => "string",
    20 => "string",
    21 => "bool",
    22 => "bool",
    23 => "bool",
    24 => "i32",
    25 => "string",
    26 => "json",
    27 => "json",
    28 => "json",
    29 => "json",
    3 => "string",
    4 => "string",
    5 => "u64",
    6 => "f32",
    7 => "f32",
    8 => "f32",
    9 => "f32"
  }
  @field_mask_bits %{
    :align_items => 2048,
    :background => 8,
    :color => 4,
    :disabled => 1_048_576,
    :fixed_size => 8192,
    :flex_direction => 512,
    :flex_grow => 256,
    :height => 64,
    :index => 8_388_608,
    :justify_content => 1024,
    :label => 131_072,
    :leading_actions => 134_217_728,
    :on_action => 32768,
    :on_change => 16384,
    :on_dismiss => 65536,
    :on_tap => 16,
    :options => 33_554_432,
    :padding => 128,
    :placeholder => 524_288,
    :selected_page => 8_388_608,
    :selected_value => 16_777_216,
    :show_indicator => 4_194_304,
    :spans => 67_108_864,
    :text => 1,
    :thickness => 4096,
    :title => 2,
    :trailing_actions => 268_435_456,
    :underline => 2_097_152,
    :url => 262_144,
    :value => 16_777_216,
    :width => 32
  }
  @property_aliases %{:selected_page => 24, :selected_value => 25}
  @enum_values %{
    10 => %{:column => 0, :row => 1},
    11 => %{:center => 1, :end => 2, :space_between => 3, :start => 0},
    12 => %{:center => 1, :end => 2, :start => 0, :stretch => 3}
  }
  @limits %{
    :max_children_per_node => 100_000,
    :max_events_payload => 65535,
    :max_node_count => 1_000_000,
    :max_op_count => 1_000_000,
    :max_props_per_node => 1024,
    :max_string_length => 65535,
    :max_tree_depth => 256
  }
  @layout_hash_options %{
    :algorithm => "fnv1a-64",
    :enum_defaults => %{:align_items => 0, :flex_direction => 0, :justify_content => 0},
    :fields => [
      :kind_byte,
      :width,
      :height,
      :padding,
      :flex_grow,
      :flex_direction,
      :justify_content,
      :align_items,
      :child_count
    ],
    :offset_basis => 14_695_981_039_346_656_037,
    :prime => 1_099_511_628_211
  }

  @spec version() :: pos_integer()
  def version, do: @version

  @spec magic_byte_0() :: non_neg_integer()
  def magic_byte_0, do: @magic_byte_0

  @spec magic_byte_1() :: non_neg_integer()
  def magic_byte_1, do: @magic_byte_1

  @spec magic_bin() :: binary()
  def magic_bin, do: <<@magic_byte_0::8, @magic_byte_1::8>>

  @spec header_size() :: pos_integer()
  def header_size, do: @header_size

  @spec msg_type(atom()) :: non_neg_integer()
  def msg_type(type), do: Map.fetch!(@msg_types, type)

  @spec msg_types() :: %{atom() => non_neg_integer()}
  def msg_types, do: @msg_types

  @spec opcode(atom()) :: non_neg_integer()
  def opcode(name), do: Map.fetch!(@opcodes, name)

  @spec opcodes() :: %{atom() => non_neg_integer()}
  def opcodes, do: @opcodes

  @spec reserved_opcodes() :: %{atom() => non_neg_integer()}
  def reserved_opcodes, do: @reserved_opcodes

  @spec kind_order() :: [atom()]
  def kind_order, do: @kind_order

  @spec kind_to_byte(atom()) :: non_neg_integer()
  def kind_to_byte(kind), do: Map.fetch!(@kind_to_byte, kind)

  @spec byte_to_kind(non_neg_integer()) :: atom() | nil
  def byte_to_kind(byte), do: Map.get(@byte_to_kind, byte)

  @spec kind_to_byte_map() :: %{atom() => non_neg_integer()}
  def kind_to_byte_map, do: @kind_to_byte

  @spec byte_to_kind_map() :: %{non_neg_integer() => atom()}
  def byte_to_kind_map, do: @byte_to_kind

  @spec property_to_tag(atom()) :: non_neg_integer() | nil
  def property_to_tag(prop), do: Map.get(@property_to_tag, prop)

  @spec tag_to_property(non_neg_integer()) :: atom() | nil
  def tag_to_property(tag), do: Map.get(@tag_to_property, tag)

  @spec property_to_tag_map() :: %{atom() => non_neg_integer()}
  def property_to_tag_map, do: @property_to_tag

  @spec tag_to_property_map() :: %{non_neg_integer() => atom()}
  def tag_to_property_map, do: @tag_to_property

  @spec property_type(non_neg_integer()) :: String.t() | nil
  def property_type(tag), do: Map.get(@property_types, tag)

  @spec property_types() :: %{non_neg_integer() => String.t()}
  def property_types, do: @property_types

  @spec property_aliases() :: %{atom() => non_neg_integer()}
  def property_aliases, do: @property_aliases

  @spec field_mask_bit(atom()) :: non_neg_integer()
  def field_mask_bit(prop), do: Map.get(@field_mask_bits, prop, 0)

  @spec field_mask_bits() :: %{atom() => non_neg_integer()}
  def field_mask_bits, do: @field_mask_bits

  @spec enum_values(non_neg_integer()) :: %{atom() => non_neg_integer()}
  def enum_values(tag), do: Map.get(@enum_values, tag, %{})

  @spec limits() :: %{atom() => non_neg_integer()}
  def limits, do: @limits

  @spec layout_hash_options() :: %{atom() => term()}
  def layout_hash_options, do: @layout_hash_options
end
