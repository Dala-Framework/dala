# ml-inference Specification

## Purpose

Provide uniform model handles and inference behavior for Dala's inference backends so Axon, ExBurn, CoreML, and ONNX models can be loaded, inspected, predicted, and released through one API with consistent errors.

## Requirements

### Requirement: Backend model handles
The system SHALL create model handles for Axon, ExBurn, CoreML, and ONNX models, recording the backend and any caller-supplied metadata, and SHALL return an error tuple instead of raising when a backend or platform is unavailable.

#### Scenario: Axon model handle
- **WHEN** a caller wraps an Axon graph with parameters or model state
- **THEN** the system returns `{:ok, model}` identifying the Axon backend and retaining everything needed for inference

#### Scenario: ExBurn model handle
- **WHEN** a caller wraps a compiled ExBurn model
- **THEN** the system returns `{:ok, model}` identifying the ExBurn backend and retaining the model for inference

#### Scenario: CoreML model handle
- **WHEN** a caller loads a CoreML model from a file path on a platform where CoreML is available
- **THEN** the system loads the model under a unique identifier and returns `{:ok, model}` identifying the CoreML backend

#### Scenario: ONNX model handle
- **WHEN** a caller loads an ONNX model from a file path or binary on a platform where ONNX Runtime is available
- **THEN** the system creates an inference session and returns `{:ok, model}` identifying the ONNX backend and session

#### Scenario: Backend unavailable
- **WHEN** a caller creates a handle for a backend that is not available on the current platform or whose dependency is not loaded
- **THEN** the system returns `{:error, reason}` identifying the unavailable backend or platform and does not raise

#### Scenario: Invalid handle input
- **WHEN** a caller passes an unsupported model value, missing file, or malformed options to a handle constructor
- **THEN** the system returns `{:error, reason}` and does not raise

### Requirement: Uniform prediction across backend handles
The system SHALL allow model handles for every supported backend to be used with the unified prediction operation, converting inputs to the backend's expected representation and normalizing outputs and errors.

#### Scenario: Predict with Axon handle
- **WHEN** a caller predicts with an Axon model handle and an Nx tensor or nested numeric list
- **THEN** the system returns `{:ok, output_tensor}` with the model output

#### Scenario: Predict with ExBurn handle
- **WHEN** a caller predicts with an ExBurn model handle and an Nx tensor or nested numeric list
- **THEN** the system returns `{:ok, output_tensor}` with the model output

#### Scenario: Predict with CoreML handle
- **WHEN** a caller predicts with a CoreML model handle and an input map of feature names to values
- **THEN** the system returns `{:ok, decoded_result}` where the backend JSON result has been decoded into an Elixir map

#### Scenario: Predict with ONNX handle
- **WHEN** a caller predicts with an ONNX model handle and an Nx tensor, nested numeric list, or raw f32 binary
- **THEN** the system converts numeric inputs to the backend binary representation, runs the session, and returns the output as an Nx tensor when Nx is available or as raw f32 binary otherwise

#### Scenario: Backend prediction fails
- **WHEN** a backend call fails or the input is invalid for the backend
- **THEN** the system returns `{:error, reason}` without raising and does not leak a raw backend-specific success-only value

### Requirement: Uniform batch prediction
The system SHALL provide a batch prediction operation that accepts a model handle and a list of single-item inputs for any supported backend and returns predictions in input order.

#### Scenario: Batch succeeds
- **WHEN** a caller predicts a list of valid inputs with any supported model handle
- **THEN** the system returns `{:ok, predictions}` with the same number of entries as inputs in the original order

#### Scenario: Batch item fails
- **WHEN** any input in a batch cannot be processed or predicted
- **THEN** the system returns `{:error, reason}` identifying the failing input or index without raising

#### Scenario: Empty batch
- **WHEN** a caller passes an empty list to batch prediction
- **THEN** the system returns `{:ok, []}`

### Requirement: Model handle information
The system SHALL expose model handle information including the backend, any modality or task metadata supplied when the handle was created, and whether the handle has a live native resource.

#### Scenario: Inspect backend handle
- **WHEN** a caller inspects an Axon, ExBurn, CoreML, or ONNX model handle
- **THEN** the info includes the backend identifier and the metadata supplied at creation

#### Scenario: Inspect invalid value
- **WHEN** a caller passes a non-model value to the model info operation
- **THEN** the system returns `{:error, reason}` and does not raise

### Requirement: Backend resource release
The system SHALL provide a release operation that frees native resources held by CoreML and ONNX model handles and is a safe no-op for pure BEAM model handles.

#### Scenario: Release CoreML handle
- **WHEN** a caller releases a CoreML model handle
- **THEN** the system unloads the CoreML model and returns `:ok` or an error tuple

#### Scenario: Release ONNX handle
- **WHEN** a caller releases an ONNX model handle
- **THEN** the system destroys the ONNX session and returns `:ok` or an error tuple

#### Scenario: Release pure BEAM handle
- **WHEN** a caller releases an Axon, ExBurn, or trained model handle
- **THEN** the system returns `:ok` without attempting a native backend call

#### Scenario: Release invalid value
- **WHEN** a caller passes a non-model value to the release operation
- **THEN** the system returns `{:error, reason}` and does not raise

### Requirement: Legacy prediction compatibility
The system SHALL preserve the existing prediction dispatch behavior for callers that pass legacy model values directly to the unified prediction operation while adding support for model handles.

#### Scenario: Legacy CoreML identifier
- **WHEN** a caller passes a binary model identifier and an input map to prediction on iOS
- **THEN** the existing CoreML prediction path is used

#### Scenario: Legacy ONNX session
- **WHEN** a caller passes an integer session identifier and input binary to prediction
- **THEN** the existing ONNX run path is used

#### Scenario: Legacy Axon tuple and ExBurn struct
- **WHEN** a caller passes an `{axon_graph, params}` tuple or an ExBurn model struct directly to prediction
- **THEN** the existing Axon or ExBurn inference path is used

#### Scenario: Legacy unsupported model
- **WHEN** a caller passes an unsupported model value to prediction
- **THEN** the system returns the existing unsupported-model error shape without raising
