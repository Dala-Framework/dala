# Guide audit checklist

Total: 40 markdown files in `guides/` (all covered below).

| Guide | Topic | Primary refs to verify | Overlap / notes | Action |
|---|---|---|---|---|
| README.md | Index | all guide filenames/links | canonical index; currently stale | rebuild index, remove dead links, add missing guides |
| CATALOG.md | Catalog | guide list | overlaps README | align with README or point to README |
| getting_started.md | Orientation/setup | mix tasks, Dala.App, deploy commands | overlaps device_setup/ios_physical_device | clarify, add examples/prereqs |
| agentic_coding.md | Orientation/workflow | Dala.Test, mix dala.* tasks | refs MCP tools | update commands/examples |
| device_setup.md | Setup | mix dala.doctor/install | overlaps getting_started | clarify scope |
| troubleshooting.md | Ops | common errors, mix tasks | overlaps AGENTS/common fixes | add concrete examples |
| testing.md | Testing | Dala.Test, Dala.Screen test mode | — | verify API/examples |
| spark_dsl.md | UI DSL | Dala.Spark.Dsl, Dala.Ui.Widgets | overlaps components/ui_design | clarify syntax, examples |
| components.md | UI DSL | Dala.Ui.Widgets components/props | overlaps spark_dsl | update props/examples |
| ui_design.md | UI patterns | Spark DSL patterns | overlaps spark_dsl/components | scope + examples |
| theming.md | UI styling | Dala.Theme | overlaps styling | examples/cross-links |
| styling.md | UI styling | Dala.Style | overlaps theming | examples/cross-links |
| navigation.md | UI nav | Dala.App.stack/tab_bar/drawer/screens | — | examples/cross-links |
| screen_lifecycle.md | UI lifecycle | Dala.Screen callbacks | — | clarify/examples |
| architecture.md | Architecture | runtime/native modules | overlaps render/build guides | scope/links |
| build_and_beam_loading.md | Architecture/build | BEAM loading/runtime | overlaps architecture | clarify |
| render_engine.md | Render | Dala.Ui.Renderer, NIFs | overlaps binary_protocol/ui_render_pipeline | define role |
| binary_protocol.md | Render spec | priv/protocol/v4.json, protocol modules | source of truth | define role |
| ui_render_pipeline.md | Render deep dive | renderer/NIF/native bridge | overlaps render_engine | define role |
| events.md | Events | Dala.Event | overlaps event_model/audit | scope/examples |
| event_model.md | Events | Dala.Event envelope/target | conceptual | scope/examples |
| event_audit.md | Events | event props support | audit/status | scope |
| screen_manager_pubsub.md | Runtime/pubsub | Dala.PubSub/screen manager | overlaps navigation/data | scope/links |
| data.md | Data | persistence APIs | — | verify/examples |
| storage.md | Storage | Dala.Storage/Blob/Files | — | verify/examples |
| device_capabilities.md | Platform | permissions/capabilities APIs | — | verify/examples |
| security.md | Security | platform/security constraints | — | clarify/examples |
| plugin_architecture.md | Plugins | Dala.Plugin* | — | verify/examples |
| message_bus.md | Messaging | message bus modules | — | verify/examples |
| rustler_complete.md | Native | Dala NIF/Rustler | README referenced missing rustler guides | clarify scope |
| liveview.md | LiveView | Phoenix LV wrapper | — | verify/examples |
| ios_ml_support.md | ML | Dala.ML, EMLX/CoreML/ONNX | overlaps emlx summary | verify/setup |
| emlx_ios_summary.md | ML | Dala.ML.EMLX | summary | align with setup/0 |
| ml_training.md | ML | training APIs | — | verify/examples |
| ex_burn.md | ML | Dala.ML.Burn | — | verify/examples |
| media_runtime.md | Media | Dala.Media/Gpu | — | verify/examples |
| gpu_compute.md | GPU | Dala.Gpu.Compute | overlaps gpu_render_pipeline | scope/examples |
| gpu_render_pipeline.md | GPU/render | GPU pipeline | overlaps gpu_compute/render_engine | scope/examples |
| ios_physical_device.md | iOS device | provisioning/deploy | overlaps getting_started/publishing | verify commands |
| publishing.md | Release | release tasks | cross-repo dala_dev | verify/links |

Verification baseline commands: `ls guides/*.md`, `rg -n "defmodule Mix.Tasks.Dala" lib/mix/tasks`, `rg -n "defmodule Dala\.(Test|App|Spark\.Dsl|Ui\.Renderer|ML)" lib`, `rg -n "\]\(([^)]+)\)" guides/README.md`.

## Deferred runtime checks (environment/hardware dependent)
- Did not execute `mix dala.deploy/connect/push/provision/doctor` against real simulators/devices in this session (no device runtime validation).
- Did not run iOS/Android app builds or on-device ML/GPU/media flows.
- Verified guide references via source/command surface inspection (`rg`, module/file existence, link checks) instead of full runtime execution.
