# Spec Delta

## MODIFIED Requirements

### Requirement: DSL errors are actionable compile errors
DSL authoring errors SHALL raise `CompileError` with source file and line, the offending construct, and a suggestion when a close component or prop exists; internal parser/formatter crashes and spurious `@_spark_dsl_opts` warnings MUST NOT occur. Build-time verification diagnostics (compile hook and `mix dala.verify --dsl`) SHALL report the same issues with consistent severity, identify the affected module/screen and source location when known, include a component path/breadcrumb for nested component issues, and state a concrete fix hint when one can be determined.

#### Scenario: Unknown prop error includes suggestion
- **WHEN** a screen passes `weight: "bold"` to `text`
- **THEN** compilation fails at that line and suggests `:font_weight`

#### Scenario: Clean DSL screen compiles without internal warnings
- **WHEN** a valid screen module using `use Dala.Spark.Dsl` compiles
- **THEN** compilation emits no warning about `@_spark_dsl_opts`

#### Scenario: Invalid condition reports source line
- **WHEN** a screen contains an unsupported condition expression
- **THEN** the compile error points at the condition's source line rather than raising an internal formatter error

#### Scenario: Nested component error includes a component path
- **WHEN** a nested component inside a screen fails DSL verification (for example an unknown prop on a `text` inside `column > row`)
- **THEN** the diagnostic identifies the screen/module and includes a component path breadcrumb that locates the failing component

#### Scenario: Compile hook reports severity consistently
- **WHEN** compile-time DSL verification finds an error-level issue
- **THEN** the compiler output labels it as an error (not a warning) and the build still fails with a compile error for that issue

#### Scenario: Missing handler diagnostic is actionable
- **WHEN** a screen references an event handler that has no matching `handle_event` clause
- **THEN** the diagnostic names the handler, identifies where it was referenced, and tells the developer what handler clause is missing

#### Scenario: mix dala.verify reports actionable locations
- **WHEN** a developer runs `mix dala.verify --dsl` on a project with DSL issues
- **THEN** each reported issue includes module/screen context, file and line when available, and the same fix hint shown by build-time diagnostics
