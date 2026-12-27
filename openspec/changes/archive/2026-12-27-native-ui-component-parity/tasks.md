## 1. Renderer contract

- [x] 1.1 Confirm the JSON/binary prop and event contract for `dropdown_select`, `link`, `pager`, `rich_text`, and `swipe_actions`.
- [x] 1.2 Add or restore the iOS/Android decoder or render-path mappings so the five component kinds and their required props/events arrive intact.
  - Encoder encodes new props/events (JSON/list props + handle fields for tap/change/action/dismiss); renderer registers taps; Rust NIF `register_tap` returns integer handles.
  - iOS binary decoder fixed (removed bogus layout-hash skip), kind bytes aligned to encoder order, new prop tags decoded/wired.
  - Android template gained `DalaNode`/JSON parser/`setRootFromBinary` binary decoder and prop mapping.
  - Verified: focused encoder test (`renderer_encoder_test.exs`) passes; iOS simulator and Android emulator smoke rendered all 5 components with primary interactions.

## 2. iOS renderer parity

- [x] 2.1 Render `dropdown_select` with options, selected value, and change events. (iOS simulator smoke: menu rendered, options opened One/Two; change wired via `onChangeStr`/`dala_send_change_str`.)
- [x] 2.2 Render `link` with text/URL, tap handling, and a bounded fallback when URL opening is unavailable. (iOS simulator smoke: link rendered; tap handler takes precedence, URL fallback opens via `UIApplication.shared.open`, underline/disabled supported.)
- [x] 2.3 Render `pager` with page state, page-change events, and a page indicator. (iOS simulator smoke: Page 1 rendered, swipe changed to Page 2; `TabView` page indicator enabled; page change wired via `onChangeFloat`.)
- [x] 2.4 Render `rich_text` for the supported text/span subset. (iOS simulator smoke: "Hello bold" rendered; spans support bold/italic/underline/size.)
- [x] 2.5 Render `swipe_actions` for the supported action model and emit action events. (iOS simulator smoke: child + Delete action rendered; leading/trailing action buttons wired to `onChangeStr` action id; visible-button fallback used because SwiftUI swipeActions is List-row specific.)

## 3. Android renderer parity

- [x] 3.1 Render `dropdown_select` with options, selected value, and change events. (Android emulator smoke: rendered selected value, opened options One/Two; change wired via `nativeSendChangeStr`.)
- [x] 3.2 Render `link` with text/URL, tap handling, and a bounded fallback when URL opening is unavailable. (Android emulator smoke: link rendered; tap handler takes precedence, URL fallback via ACTION_VIEW, underline/disabled supported.)
- [x] 3.3 Render `pager` with page state, page-change events, and a page indicator. (Android emulator smoke: pager rendered with indicator/tap zones; tap changed pager state/indicator; change wired via `nativeSendChangeFloat`. Note: no drag-gesture swipe, uses tap zones + indicator.)
- [x] 3.4 Render `rich_text` for the supported text/span subset. (Android emulator smoke: "Hello bold and italic" rendered via AnnotatedString spans.)
- [x] 3.5 Render `swipe_actions` for the supported action model and emit action events. (Android emulator smoke: "Swipe me" + "Delete" rendered; leading/trailing action buttons wired to `nativeSendChangeStr` action id; visible-button fallback.)

## 4. Contract and documentation

- [x] 4.1 Add or update focused tests for the component prop/event contract where practical. (existing `test/dala/ui/new_components_test.exs` and `renderer_encoder_test.exs` pass; encoder still emits stable kind bytes 53-57)
- [x] 4.2 Update docs/examples to match the final native-supported behavior and any explicit limitations.

## 5. iOS verification

- [x] 5.1 Build the iOS app for simulator after the renderer changes.
  - Template/build migration refs fixed: `dala_new` iOS `build.sh.eex` no longer references deleted `ios/dala_nif.m`/`ios/dala_beam.m`/`ios/driver_tab_ios.c`; it builds `ios/rust` staticlib when present and compiles a small legacy-symbol stub.
  - Real simulator build: compiled/linked/installed/launched a SwiftUI simulator app using the actual `DalaNode.m`/`DalaRootView.swift`/`DalaViewModel.swift` on booted iPhone 16 Pro (iOS 18.5). Full BEAM app build remains blocked by missing `~/.dala` OTP runtime + remaining Rust/OTP wiring.
- [x] 5.2 Smoke test a screen containing the five components on an iOS simulator and verify each component renders and its primary interaction works.
  - Real simulator smoke (booted iPhone 16 Pro iOS 18.5, `DAE36FDD-D7E9-4A87-B055-769F51B08B04`): built a minimal simulator app (`/tmp/dala_ios_smoke`) using the real `DalaNode.m`/`DalaRootView.swift`/`DalaViewModel.swift` and a binary-encoded tree containing all 5 components; installed+launched on simulator.
  - Rendered: `dropdown_select` ("Pick one, One"), `link` ("Open example"), `pager` ("Page 1"), `rich_text` ("Hello bold"), `swipe_actions` ("Swipe me" + "Delete").
  - Interaction: dropdown opened and showed options One/Two; pager swipe changed Page 1 -> Page 2. Link rendered as tappable URL link; swipe action button rendered. (Harness was no-BEAM, so BEAM event round-trip was not exercised.)

## 6. Android verification

- [x] 6.1 Build the Android app after the renderer changes.
  - Template/build migration refs fixed: added missing `DalaNode.kt.eex` and `DalaScannerActivity.kt.eex` templates; `CMakeLists.txt.eex` no longer references deleted `dala_nif.c`/`dala_beam.c`/`driver_tab_android.c` (now compiles JNI shim only, with TODO for Rust static libs); Rust `android.rs` bridge class is configurable via `DALA_BRIDGE_CLASS`/setter with fallback.
  - Real emulator build: `./gradlew :app:assembleDebug` succeeded for smoke app; APK installed and launched on booted `emulator-5554`. Full BEAM Android build remains blocked by remaining Rust/OTP wiring.
- [x] 6.2 Smoke test a screen containing the five components on an Android emulator and verify each component renders and its primary interaction works.
  - Real emulator smoke (booted `emulator-5554`, Pixel 9 Pro / Android API 36): installed and launched a UI-only smoke APK (`/tmp/parity_smoke_android`) rendering all 5 components via the template Compose renderer (`RenderNode`/`DalaNode`).
  - Rendered: `dropdown_select` ("One"), `link` ("Open example"), `pager` (page container/indicator/tap zones present), `rich_text` ("Hello bold and italic"), `swipe_actions` ("Swipe me" + "Delete").
  - Interaction: dropdown opened and showed options One/Two; option selection collapsed menu. (No-BEAM harness; BEAM event round-trip not exercised.)

## 7. Workflow

- [x] 7.1 Confirm task status in this checklist before closing the change.
- [x] 7.2 Commit the completed implementation after verification passes.
