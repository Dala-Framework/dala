# Event System Audit

Use this guide as a status/audit snapshot of event prop support and native mappings.

**Scope:** audit/status reference. For usage see [events.md](events.md); for routing contract see [event_model.md](event_model.md).

Protocol v5 status: event handlers are encoded as per-node event bindings (`[u8 event_kind][u64 reg_id]`), registered through `Dala.Ui.EventRegistry`, and delivered as canonical `{:dala_event, %Address{}, event, payload}` to `handle_event/4`. Legacy `handle_event/3` shapes require `use Dala.Screen, event_delivery: :legacy`.

## Event props recognised by the renderer

`lib/dala/renderer.ex` translates these node prop keys into native handle
registrations. Each is opt-in per widget; absence means no event delivery.

### Tap-family (existing)

| Prop | Form accepted | Native message | Notes |
|------|---------------|----------------|-------|
| `on_tap` | `pid \| {pid, tag}` | `{:tap, tag}` | `tag` defaults to `:ok` for bare pid; when atom, also emits `accessibility_id` for test tooling |
| `on_change` | `{pid, tag}` | `{:change, tag, value}` | text_field (binary), toggle (boolean atom), slider (float) |
| `on_focus` | `{pid, tag}` | `{:focus, tag}` | text_field |
| `on_blur` | `{pid, tag}` | `{:blur, tag}` | text_field |
| `on_submit` | `{pid, tag}` | `{:submit, tag}` | text_field return key |
| `on_end_reached` | `{pid, tag}` | `{:end_reached, tag}` | scroll position pagination trigger |
| `on_tab_select` | `{pid, tag}` | `{:tab_select, tag, tab_id}` | tab bars |

### New (Batch 3 / Batch 4 added in this pass)

| Prop | Form accepted | Native message | Status |
|------|---------------|----------------|--------|
| `on_select` | `{pid, tag}` | `{:select, tag}` | Renderer + iOS NIF wired; Android wired |
| `on_long_press` | `{pid, tag}` | `{:long_press, tag}` | Renderer + iOS NIF + native gesture; Android wired |
| `on_double_tap` | `{pid, tag}` | `{:double_tap, tag}` | Same |
| `on_swipe` | `{pid, tag}` | `{:swipe, tag, direction}` | Direction is `:left \| :right \| :up \| :down` |
| `on_swipe_left` | `{pid, tag}` | `{:swipe_left, tag}` | Specific direction only |
| `on_swipe_right` | `{pid, tag}` | `{:swipe_right, tag}` | |
| `on_swipe_up` | `{pid, tag}` | `{:swipe_up, tag}` | |
| `on_swipe_down` | `{pid, tag}` | `{:swipe_down, tag}` | |

## Existing native event paths

### iOS (`dala_nif.m` → `DalaRootView.swift`)

- Tap-family: SwiftUI `.onTapGesture { closure() }` calls `dala_send_*` from
  the closure stored on `DalaNode`. Closure was wired by the JSON deserialiser
  using the integer handle from `register_tap`.
- Audio session and lifecycle observers: `[NSNotificationCenter defaultCenter]`
  with blocks that `enif_send` to a registered dispatcher pid.
- Gestures (new in this pass): `extension View { func dalaGestures(_:) }` adds
  `.onLongPressGesture`, `.onTapGesture(count: 2)`, and a `DragGesture`
  (only when at least one swipe handler is set, to avoid interfering with
  ScrollView).

### Android (`android/jni/dala_nif.c` + `dalaBridge.kt`)

- Tap-family: same handle-lookup pattern via `dala_send_*` C functions called
  from JNI stubs (`Java_..._dalaBridge_nativeSendTap`).
- Gestures (new in this pass): C senders declared and exported via
  `dala_beam.h`. JNI stubs in `beam_jni.c` and Compose `Modifier` setup in the
  generated app's `dalaBridge` are still pending — see "Pending native work."

## Bridge to canonical envelope

Native emitters now send `{:dala_native_event, reg_id, event_kind, payload}` to the screen through typed FFI senders (`dala_ui_event_*`). The screen resolves `reg_id` against its current `Dala.Ui.EventRegistry` and dispatches the canonical `{:dala_event, %Address{}, event, payload}` envelope (dropping stale/missing ids). Screens use `handle_event/4` by default; legacy `handle_event/3` shapes are opt-in via `use Dala.Screen, event_delivery: :legacy` and are translated by `Dala.Event.Legacy` with single delivery. `Dala.Event.Bridge` remains for synthetic legacy tuples in tests/tools.

## Native wiring (v5)

### iOS

- ✅ Typed FFI senders (`dala_ui_event_void/string/bool/double/json`)
- ✅ `DalaNode` decodes per-node `events` bindings and wires SwiftUI/UIKit callbacks
- ✅ `DalaViewModel` applies full trees/patches with generation checks and lossless main-thread coalescing
- ✅ Gesture/scroll/composition bindings encoded in protocol v5

### Android

- ✅ `DalaBinaryProtocol.java` decodes v5 trees and applies v5 patches (incl. `update_events`)
- ✅ Compose renderer under `android/src/main/java/com/example/dala/` renders retained trees and coalesces updates
- ✅ JNI/typed sender wiring for tap/change/focus/submit/select/compose/gesture/scroll events
- ⏳ Verify on emulator/device (see device verification checklist)

## Migration path for `Dala.List`

Currently `Dala.List` is a render helper, not a stateful component. Each row
gets `on_tap: {screen_pid, {:list, list_id, :select, index}}`. `Dala.Screen`
has hardcoded knowledge of this shape and re-emits as `{:select, list_id, index}`.

Under the new event model, this becomes a stateful component (planned, not in
this pass):

1. `Dala.List` becomes a `Dala.Event.StatefulComponent` (see future module)
2. Row taps target the list's pid, not the screen's
3. List handles row events internally (selection state, scroll position,
   etc.) and emits semantic events upward to its parent

Until that lands, the bridge module handles the existing list-tap shape:
`{:tap, {:list, id, :select, index}}` →
`{:dala_event, addr(:list, id, instance: index), :select, nil}`.

## Tests

| Module | Coverage |
|--------|----------|
| `Dala.Event.Address` | 47 tests + 10 doctests (struct, validation, formatting, pattern matching) |
| `Dala.Event.Target` | 17 tests + 3 doctests (every target form + classification) |
| `Dala.Event` | 20 tests + 4 doctests (dispatch, emit, matchers, test helpers) |
| `Dala.Event.Bridge` | 19 tests + 4 doctests (each legacy shape + passthrough) |
| `Dala.Ui.Renderer` | 9 new tests (Batch 3 + Batch 4 prop registration) |

Total Dala.Event-related tests added in this pass: **125 + doctests**.


## Related guides

- [events.md](events.md)
- [event_model.md](event_model.md)
- [components.md](components.md)
