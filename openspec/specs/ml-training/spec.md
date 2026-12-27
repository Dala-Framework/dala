# ml-training Specification

## Purpose

Provide a consistent, backend-agnostic training workflow and dataset abstraction for Dala ML so apps can prepare data, train or fine-tune Axon and ExBurn models, report progress, evaluate with chosen metrics, and checkpoint results the same way.

## Requirements

### Requirement: Unified training entry point
The system SHALL provide a single training entry point that accepts an Axon model or an ExBurn model together with a dataset object or a `{inputs, targets}` tensor tuple and returns `{:ok, result}` or `{:error, reason}`.

#### Scenario: Train Axon model
- **WHEN** a caller trains an Axon model with a supported dataset and options
- **THEN** the system returns `{:ok, result}` containing the trained model, per-epoch history, and final metrics

#### Scenario: Train ExBurn model
- **WHEN** a caller trains an ExBurn model with a supported dataset and options
- **THEN** the system dispatches to the ExBurn training path and returns the same result shape as the Axon path

#### Scenario: Unsupported model
- **WHEN** a caller passes a model that is neither Axon nor ExBurn
- **THEN** the system returns `{:error, reason}` describing the unsupported model

#### Scenario: Training failure
- **WHEN** training raises an error such as a shape mismatch
- **THEN** the system returns `{:error, reason}` rather than crashing the caller

### Requirement: Dataset abstraction
The system SHALL provide a dataset value that can be constructed from tensors, lists, or streams and can operate with or be converted to the `{inputs, targets}` tuple expected by existing training backends.

#### Scenario: Construct from tensors
- **WHEN** a caller builds a dataset from input and target tensors
- **THEN** the dataset reports its sample count, input shape, target shape, and element types

#### Scenario: Convert to tuple
- **WHEN** a caller converts a dataset to the legacy tuple form
- **THEN** the result is a `{inputs, targets}` tuple containing the dataset tensors

#### Scenario: Construct from list of samples
- **WHEN** a caller builds a dataset from a list of `{input, target}` samples
- **THEN** the system stacks samples into batched tensors with a leading sample dimension

### Requirement: Deterministic dataset splitting and shuffling
The system SHALL split datasets into train/validation/test subsets and shuffle them, producing identical results for identical seeds.

#### Scenario: Split proportions
- **WHEN** a caller splits a dataset with validation and test fractions
- **THEN** the resulting subsets have the requested proportions with no dropped or duplicated samples

#### Scenario: Reproducible split
- **WHEN** a caller splits the same dataset twice with the same seed
- **THEN** both calls produce identical subset ordering

#### Scenario: Reproducible shuffle
- **WHEN** a caller shuffles a dataset with a seed
- **THEN** repeating the shuffle with the same seed yields identical ordering

### Requirement: Batch iteration
The system SHALL produce mini-batches from a dataset with configurable batch size, shuffling, and last-batch handling.

#### Scenario: Batch sizes
- **WHEN** a dataset of 10 samples is batched with batch size 4 without dropping the last batch
- **THEN** it yields batches of sizes 4, 4, and 2

#### Scenario: Drop last batch
- **WHEN** the same dataset is batched with batch size 4 and last-batch dropping enabled
- **THEN** it yields only the two full batches of size 4

### Requirement: Dataset normalization and label encoding
The system SHALL normalize input tensors using standard, min-max, or L2 methods and encode integer class labels as one-hot targets, persisting fit statistics for reuse on validation or test data.

#### Scenario: Fit and reuse normalization
- **WHEN** a caller fits normalization on training inputs and applies it to validation inputs
- **THEN** the validation inputs are normalized with the training statistics, not statistics computed from validation data

#### Scenario: One-hot labels
- **WHEN** integer labels `[0, 2, 1]` are encoded with three classes
- **THEN** the result is a three-column tensor with a single `1.0` in the corresponding class column per row

### Requirement: Epoch progress callbacks
The system SHALL invoke a caller-supplied progress callback once per completed epoch with the epoch number and a metrics map containing at least the epoch loss.

#### Scenario: Progress callback invoked
- **WHEN** a caller trains with a progress callback for two epochs
- **THEN** the callback is invoked twice with epoch numbers 1 and 2 and each call includes a numeric loss

#### Scenario: Validation metrics in callback
- **WHEN** validation data is supplied and training completes an epoch
- **THEN** the progress metrics include validation loss

### Requirement: Evaluation with selectable metrics
The system SHALL evaluate a trained model and return only the metrics requested by the caller, defaulting to accuracy when no metrics are specified.

#### Scenario: Requested metrics returned
- **WHEN** a caller evaluates a model with a specified metric list
- **THEN** the returned metrics map contains the requested metrics

#### Scenario: Default metric
- **WHEN** a caller evaluates a model without specifying metrics
- **THEN** accuracy is computed and returned

### Requirement: Backward-compatible training helpers
The system SHALL preserve the existing fine-tuning, evaluation, and parameter save/load operations while accepting both raw tensor tuples and dataset values.

#### Scenario: Fine-tune with tensor tuple
- **WHEN** a caller fine-tunes a model with a `{inputs, targets}` tuple and epochs option
- **THEN** the call succeeds using the legacy call shape

#### Scenario: Save and load parameters
- **WHEN** a caller saves model parameters to a path and loads them back
- **THEN** the loaded parameters match the saved parameters and missing files return an error

### Requirement: Checkpointing with metadata
The system SHALL save and load training checkpoints containing model parameters plus metadata such as epoch, metrics, and backend.

#### Scenario: Checkpoint round-trip
- **WHEN** a caller saves a checkpoint with metadata and loads it from the same path
- **THEN** the restored checkpoint contains equal parameters and metadata

#### Scenario: Missing checkpoint
- **WHEN** a caller attempts to load a checkpoint from a non-existent path
- **THEN** the system returns an error without raising

### Requirement: ExBurn compilation accepts Axon graphs
The system SHALL allow ExBurn model compilation to accept either an `Axon.ModelState` or an Axon model graph.

#### Scenario: Compile from graph
- **WHEN** a caller compiles an Axon model graph with the ExBurn wrapper
- **THEN** compilation succeeds and returns a compiled ExBurn model
