[![Hex.pm](https://img.shields.io/hexpm/v/dala.svg)](https://hex.pm/packages/dala)
[![Docs](https://img.shields.io/badge/docs-hexdocs-blue.svg)](https://hexdocs.pm/dala)

> **Status:** In active development. Not yet ready for production use.

# Dala

Dala is a native mobile framework for Elixir powered by the BEAM VM. Build iOS and Android apps with OTP, lightweight processes, and fault-tolerant actors — rendered through a Rust-powered native runtime instead of a WebView.

## Why

- **BEAM on device** — real Erlang node on iOS/Android: OTP supervision, processes, distribution, hot code reload.
- **Native UI** — declarative Elixir UI rendered to SwiftUI/Jetpack Compose via a binary protocol bridge.
- **Built for hard mobile problems** — on-device AI/ML, realtime sync, local-first data, and concurrent background work.

## Architecture

```text
Elixir/Erlang
      ↓
   BEAM VM
      ↓
Rust Native Runtime
      ↓
iOS / Android
```

## Install

```elixir
def deps do
  [{:dala, "~> 0.16"}]
end
```

Project generator (separate archive): `mix archive.install hex dala_new`

## Quick start

### A screen (Spark DSL)

```elixir
defmodule MyApp.CounterScreen do
  use Dala.Spark.Dsl

  attributes do
    attribute :count, :integer, default: 0
  end

  screen name: :counter do
    column gap: :space_sm, padding: :space_md do
      text "Count: @count", text_size: :xl
      button "Increment", on_tap: :increment
    end
  end

  def handle_event(:increment, _params, socket) do
    {:noreply, Dala.Socket.assign(socket, :count, socket.assigns.count + 1)}
  end
end
```

### App entry point

```elixir
defmodule MyApp do
  use Dala.App, theme: Dala.Theme.Obsidian

  def navigation(_platform) do
    screens([MyApp.CounterScreen])
    stack(:home, root: MyApp.CounterScreen)
  end

  def on_start do
    {:ok, _pid} = Dala.Screen.start_root(MyApp.CounterScreen)
    cookie = Dala.Connectivity.Dist.cookie_from_env("MY_APP_DIST_COOKIE", "my_app")
    Dala.Connectivity.Dist.ensure_started(node: :"my_app@127.0.0.1", cookie: cookie)
  end
end
```

## More

- **Navigation:** `Dala.Socket.push_screen/3`, `pop_screen/1`, or a `tab_bar/1` layout in `navigation/1`.
- **Theming:** `use Dala.App, theme: Dala.Theme.Obsidian` (built-ins: Obsidian, Citrus, Birch) or pass custom tokens.
- **Device APIs:** `Dala.Hardware.*`, `Dala.Media.*`, `Dala.Platform.*`, `Dala.Connectivity.*`, `Dala.Storage.*` — async calls, results arrive in `handle_info/2`.
- **Live dev:** `mix dala.connect` then inspect/drive with `Dala.Test.screen/1`, `Dala.Test.assigns/1`, `Dala.Test.tap/2`.
- **Testing:** start a screen with `Dala.Screen.start_link/2`, dispatch events, assert on socket assigns.

See the guides for details: [Getting Started](https://hexdocs.pm/dala/getting_started.html) · [Screen Lifecycle](https://hexdocs.pm/dala/screen_lifecycle.html) · [Components](https://hexdocs.pm/dala/components.html) · [Navigation](https://hexdocs.pm/dala/navigation.html) · [Theming](https://hexdocs.pm/dala/theming.html) · [Device Capabilities](https://hexdocs.pm/dala/device_capabilities.html) · [Testing](https://hexdocs.pm/dala/testing.html)

## Related packages

| Package | Purpose |
|---------|---------|
| [`dala_dev`](https://hex.pm/packages/dala_dev) | Dev tooling: deploy, connect, live dashboard |
| [`dala_new`](https://hex.pm/packages/dala_new) | Project generator (`mix dala.new`) |

## Documentation

Full docs: [hexdocs.pm/dala](https://hexdocs.pm/dala).

## License

Licensed under either of:

- Apache License, Version 2.0 ([LICENSE-APACHE-2.0](LICENSE-APACHE-2.0))
- MIT License ([LICENSE](LICENSE))

at your option.
