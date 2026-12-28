# Dala Guides

Start here for Dala documentation. This index covers every guide in `guides/`.

**How to use these guides**
- New to Dala: read [Getting Started](getting_started.md), then [Components](components.md) and [Navigation](navigation.md).
- Building UI: use [Spark DSL](spark_dsl.md), [UI Design](ui_design.md), [Theming](theming.md), and [Styling](styling.md).
- Debugging/runtime internals: use [Architecture](architecture.md), [Render Engine](render_engine.md), [Binary Protocol](binary_protocol.md), and [Troubleshooting](troubleshooting.md).

## Orientation

| Guide | Description |
|-------|-------------|
| [getting_started.md](getting_started.md) | First project setup, install/deploy flow, and first run on iOS/Android. |
| [agentic_coding.md](agentic_coding.md) | Agent workflow for driving Dala apps via `Dala.Test`, BEAM state, and MCP tools. |
| [device_setup.md](device_setup.md) | Device/emulator/simulator setup and common connectivity checks. |
| [testing.md](testing.md) | Unit-testing screens and live inspection/interaction with `Dala.Test`. |
| [troubleshooting.md](troubleshooting.md) | Common build/runtime/device issues and practical fixes. |

## Architecture & Runtime

| Guide | Description |
|-------|-------------|
| [architecture.md](architecture.md) | System overview: Dala runtime, native bridge, and app model. |
| [build_and_beam_loading.md](build_and_beam_loading.md) | How builds are packaged and how BEAM code is loaded on device. |
| [screen_lifecycle.md](screen_lifecycle.md) | Screen process lifecycle, callbacks, render/update flow. |
| [screen_manager_pubsub.md](screen_manager_pubsub.md) | Screen management and PubSub-related runtime behavior. |
| [message_bus.md](message_bus.md) | Message bus concepts and usage patterns. |
| [security.md](security.md) | Security considerations and platform/runtime constraints. |

## Rendering & Events

| Guide | Description |
|-------|-------------|
| [render_engine.md](render_engine.md) | Runtime render flow from Elixir UI trees to native UI updates. |
| [binary_protocol.md](binary_protocol.md) | Binary wire-format spec (v4) used by renderer/NIF/native bridges. |
| [ui_render_pipeline.md](ui_render_pipeline.md) | Deep implementation walkthrough for the end-to-end render pipeline. |
| [events.md](events.md) | Event handling basics and common usage patterns. |
| [event_model.md](event_model.md) | Event envelope/routing model and concepts. |
| [event_audit.md](event_audit.md) | Event prop/support audit and implementation status notes. |

## UI & DSL

| Guide | Description |
|-------|-------------|
| [spark_dsl.md](spark_dsl.md) | Spark DSL for declarative screens: attributes, layout, refs, handlers. |
| [components.md](components.md) | Component reference and prop patterns for DSL/map UI trees. |
| [ui_design.md](ui_design.md) | UI design patterns and best practices for Dala screens. |
| [navigation.md](navigation.md) | Stack/tab/drawer navigation patterns and examples. |
| [theming.md](theming.md) | Theme tokens (colors/spacing/radius/type) and usage. |
| [styling.md](styling.md) | Reusable style patterns with `Dala.Style`. |

## Data & Platform APIs

| Guide | Description |
|-------|-------------|
| [data.md](data.md) | Local data patterns and persistence guidance. |
| [storage.md](storage.md) | Files/blobs/photos storage APIs and platform notes. |
| [device_capabilities.md](device_capabilities.md) | Device capability/permission APIs and usage patterns. |
| [plugin_architecture.md](plugin_architecture.md) | Plugin lifecycle, capabilities, and registration model. |
| [liveview.md](liveview.md) | Phoenix LiveView wrapper/integration mode. |

## Native, ML, Media & GPU

| Guide | Description |
|-------|-------------|
| [rustler_complete.md](rustler_complete.md) | Rust NIF/Rustler integration notes for Dala native extensions. |
| [ios_ml_support.md](ios_ml_support.md) | ML support on iOS (Nx/EMLX/CoreML/ONNX paths and constraints). |
| [emlx_ios_summary.md](emlx_ios_summary.md) | EMLX-focused iOS setup/usage summary. |
| [ml_training.md](ml_training.md) | Training workflows and guidance for ML in Dala contexts. |
| [ex_burn.md](ex_burn.md) | ExBurn/Burn integration for Nx-backed ML workflows. |
| [media_runtime.md](media_runtime.md) | Media runtime: video/scene graph/clock/filter concepts and APIs. |
| [gpu_compute.md](gpu_compute.md) | GPU compute APIs (EXCubeCL) for buffers/kernels/pipelines. |
| [gpu_render_pipeline.md](gpu_render_pipeline.md) | GPU rendering pipeline notes and integration points. |

## Release & Device Operations

| Guide | Description |
|-------|-------------|
| [ios_physical_device.md](ios_physical_device.md) | iOS physical-device provisioning, signing, deploy, and gotchas. |
| [publishing.md](publishing.md) | Publishing/release guidance (App Store/TestFlight and related flow). |

## Meta

| Guide | Description |
|-------|-------------|
| [CATALOG.md](CATALOG.md) | Catalog view of available guides (see this README as canonical index). |

## Cross-Repo Docs

- **dala_dev** (build/deploy/device tooling): see `../dala_dev/CLAUDE.md` and `../dala_dev/guides/` when working in this workspace.
- **dala_new** (project generator): see `../dala_new/CLAUDE.md`.
- **Repo orientation**: see `../AGENTS.md`.
