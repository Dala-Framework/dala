defmodule Mix.Tasks.Dala.SetupBluetoothWifi do
  @shortdoc "One-command setup for Bluetooth and WiFi on iOS and Android"

  @moduledoc """
  One-command setup for Bluetooth and WiFi platform requirements in Dala apps.

  Delegates all checks and fixes to `Dala.Setup.check/2` and
  `Dala.Setup.apply/2`, targeting the current project directory by default.

  ## Usage

      # Set up everything (recommended)
      mix dala.setup_bluetooth_wifi

      # Set up specific platform
      mix dala.setup_bluetooth_wifi --platform ios
      mix dala.setup_bluetooth_wifi --platform android

      # Check current setup without making changes
      mix dala.setup_bluetooth_wifi --check

      # Verbose output
      mix dala.setup_bluetooth_wifi --verbose

  ## Options

      --platform PLATFORM   Target platform: ios, android, or all (default: all)
      --feature FEATURE     Feature(s): bluetooth, wifi, storage, or all
                           (default: bluetooth,wifi)
      --project-root PATH   Target project directory (default: current directory)
      --check               Verify setup without making changes
      --dry-run             Alias for --check
      --verbose             Show detailed output
      --no-color            Disable colored output

  ## Idempotent

  Safe to run multiple times - will not duplicate entries or cause conflicts.
  """

  use Mix.Task

  @switches [
    platform: :string,
    feature: :string,
    project_root: :string,
    check: :boolean,
    dry_run: :boolean,
    verbose: :boolean,
    no_color: :boolean
  ]

  @platforms [:ios, :android]
  @default_features [:bluetooth, :wifi]

  @impl Mix.Task
  def run(argv) do
    {opts, _rest, _invalid} = OptionParser.parse(argv, strict: @switches)

    platforms = parse_platforms(opts)
    features = parse_features(opts)
    check_only? = Keyword.get(opts, :check, false) or Keyword.get(opts, :dry_run, false)
    verbose? = Keyword.get(opts, :verbose, false)
    color? = not Keyword.get(opts, :no_color, false)
    project_root = Path.expand(Keyword.get(opts, :project_root, File.cwd!()))
    platform_filter = if platforms == [:ios, :android], do: :all, else: hd(platforms)

    banner(color?)

    results =
      Enum.map(features, fn feature ->
        result =
          if check_only? do
            Dala.Setup.check(feature,
              project_root: project_root,
              platform: platform_filter,
              scope: :project
            )
          else
            Dala.Setup.apply(feature,
              project_root: project_root,
              platform: platform_filter,
              scope: :project
            )
          end

        {feature, result}
      end)

    render_results(results, color?, verbose?)

    failures =
      Enum.flat_map(results, fn {feature, result} ->
        case result do
          {:ok, %{status: status, requirements: requirements}}
          when status in [:ok, :unsupported] ->
            _ = requirements
            []

          {:ok, %{requirements: requirements, status: status}} ->
            failed =
              requirements
              |> Enum.filter(&(&1.status in [:missing, :error]))
              |> Enum.map(fn req -> {feature, req.platform, req.id, req.status} end)

            if failed == [], do: [{feature, nil, status, status}], else: failed

          {:error, reason} ->
            [{feature, nil, reason, :error}]
        end
      end)

    if failures == [] do
      success(color?, if(check_only?, do: "✓ All checks passed!", else: "✓ Setup complete!"))
      :ok
    else
      error(color?, "✗ Some checks failed. Run without --check to apply fixes.")
      {:error, failures}
    end
  end

  defp render_results(results, color?, verbose?) do
    Enum.each(results, fn {feature, result} ->
      case result do
        {:ok, %{status: status, requirements: requirements} = result} ->
          info(color?, "#{feature}: #{format_status(status, color?)}")
          applied = Map.get(result, :applied, [])

          if applied != [] do
            info(color?, "  Applied: #{Enum.join(applied, ", ")}")
          end

          Enum.each(requirements, fn req ->
            if verbose? or req.status in [:missing, :error] or req.status == :ok do
              icon =
                case req.status do
                  :ok -> "✓"
                  :missing -> "✗"
                  :unsupported -> "-"
                  :error -> "✗"
                end

              line = "  #{icon} [#{req.platform}] #{req.id}: #{req.detail || req.status}"

              line =
                if req.status in [:missing, :error] and req.fix do
                  line <> " — #{req.fix}"
                else
                  line
                end

              info(color?, line)
            end
          end)

        {:error, reason} ->
          error(color?, "#{feature}: failed (#{inspect(reason)})")
      end
    end)
  end

  defp format_status(:ok, color?), do: color(color?, :green, "ok", color?)
  defp format_status(:missing, color?), do: color(color?, :red, "missing", color?)
  defp format_status(:unsupported, color?), do: color(color?, :yellow, "unsupported", color?)
  defp format_status(:error, color?), do: color(color?, :red, "error", color?)
  defp format_status(other, _color?), do: to_string(other)

  defp parse_platforms(opts) do
    case Keyword.get(opts, :platform, "all") do
      "all" -> @platforms
      "ios" -> [:ios]
      "android" -> [:android]
      other -> Mix.raise("Unknown platform: #{other}. Use ios, android, or all.")
    end
  end

  defp parse_features(opts) do
    case Keyword.get(opts, :feature) do
      nil ->
        @default_features

      "all" ->
        [:bluetooth, :wifi, :storage]

      value when is_binary(value) ->
        parts = String.split(value, [",", " "], trim: true)
        unknown = Enum.reject(parts, &(&1 in ["bluetooth", "wifi", "storage"]))

        if unknown != [] do
          Mix.raise(
            "Unknown feature: #{Enum.join(unknown, ", ")}. Use bluetooth, wifi, storage, or all."
          )
        end

        Enum.map(parts, fn
          "bluetooth" -> :bluetooth
          "wifi" -> :wifi
          "storage" -> :storage
        end)
    end
  end

  defp banner(color?) do
    info(color?, """
    ╔══════════════════════════════════════════════════════╗
    ║     Dala Bluetooth/WiFi Setup                       ║
    ╚══════════════════════════════════════════════════════╝
    """)
  end

  defp info(color?, msg), do: Mix.shell().info(color(color?, :default, msg, color?))
  defp success(color?, msg), do: Mix.shell().info(color(color?, :green, msg, color?))
  defp error(color?, msg), do: Mix.shell().error(color(color?, :red, msg, color?))

  defp color(true, :green, text, _), do: IO.ANSI.green() <> text <> IO.ANSI.reset()
  defp color(true, :yellow, text, _), do: IO.ANSI.yellow() <> text <> IO.ANSI.reset()
  defp color(true, :red, text, _), do: IO.ANSI.red() <> text <> IO.ANSI.reset()
  defp color(true, :default, text, _), do: text
  defp color(false, _, text, _), do: text
end

# Alias for easier discovery
defmodule Mix.Tasks.Dala.BtSetup do
  @shortdoc "Alias for dala.setup_bluetooth_wifi"
  @moduledoc "Alias for `mix dala.setup_bluetooth_wifi`"

  use Mix.Task

  @impl Mix.Task
  def run(argv) do
    Mix.Tasks.Dala.SetupBluetoothWifi.run(argv)
  end
end
