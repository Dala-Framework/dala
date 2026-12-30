# ml-developer-api Specification

## Purpose

Provide a high-level Dala ML workflow that takes raw labeled data through training, raw input through prediction and evaluation, and persists complete models as portable artifacts without requiring callers to assemble preprocessing, model, and metadata manually.

## Requirements

### Requirement: One-call training from raw data
The system SHALL provide high-level training operations for tabular records, text data, and image datasets that apply defaults for splitting, preprocessing, model preset selection, and training, returning `{:ok, model}` on success or `{:error, reason}` on failure.

#### Scenario: Train tabular classifier from records
- **WHEN** a caller passes non-empty map records and a target column to the high-level tabular training API
- **THEN** the system returns `{:ok, model}` whose info identifies the tabular modality, inferred task, classes or target shape, and training metrics

#### Scenario: Train tabular model from a tagged file source
- **WHEN** a caller passes a tagged CSV, JSON, or JSONL source and a target column to the high-level tabular training API
- **THEN** the system ingests records from that source, prepares features, trains a model, and returns `{:ok, model}`

#### Scenario: Train text classifier from pairs
- **WHEN** a caller passes labeled `{text, label}` pairs to the high-level text training API
- **THEN** the system builds a vocabulary, encodes sequences, trains a classifier, and returns `{:ok, model}` with the text modality and stored tokenization settings

#### Scenario: Train vision classifier from class directories
- **WHEN** a caller passes an image directory whose immediate subdirectories are class names to the high-level vision training API
- **THEN** the system loads and preprocesses the images, trains a classifier, and returns `{:ok, model}` with class names and image preprocessing settings

#### Scenario: Train through the unified fit entry point
- **WHEN** a caller invokes the unified fit operation with data and enough modality information to select tabular, text, or vision processing
- **THEN** the system routes to the matching training workflow and returns the same `{:ok, model}` result shape

### Requirement: Training configuration overrides
The high-level training operations SHALL honor caller overrides for common training and model options while providing usable defaults when options are omitted.

#### Scenario: Overrides are applied
- **WHEN** a caller supplies options such as epochs, batch size, random seed, train/validation split, task, metrics, progress callback, or model options
- **THEN** training uses those values and reports them or their effects in the returned history, metrics, metadata, or callback invocations

#### Scenario: Defaults work without tuning
- **WHEN** a caller trains from valid labeled data without specifying training hyperparameters or model options
- **THEN** the system chooses a supported model preset and completes training with default options

### Requirement: High-level training errors do not crash the caller
The high-level training operations SHALL validate inputs, data shape, required target fields, and dependency availability, returning descriptive error tuples instead of raising exceptions.

#### Scenario: Missing target column
- **WHEN** a caller requests training with a target column that does not exist in the tabular data
- **THEN** the system returns `{:error, reason}` identifying the missing target and does not raise

#### Scenario: Empty or malformed dataset
- **WHEN** a caller passes empty records, empty text pairs, malformed pairs, or an empty/missing image directory
- **THEN** the system returns `{:error, reason}` describing the invalid input and does not raise

#### Scenario: Missing optional ML dependency
- **WHEN** a caller uses a workflow whose required optional dependency is not loaded, such as Nx or Axon
- **THEN** the system returns `{:error, reason}` identifying the unavailable dependency and does not raise

### Requirement: Portable model bundle and model information
The system SHALL return a self-contained model handle from high-level training that carries the modality, task, backend, preprocessing state, class labels where applicable, backend model state, and training summary, and SHALL expose a summary through a model info operation.

#### Scenario: Tabular model info
- **WHEN** a caller inspects a trained tabular model
- **THEN** the info identifies the modality, task, backend, feature columns, class labels for classification, and training metrics or history summary

#### Scenario: Text model info
- **WHEN** a caller inspects a trained text model
- **THEN** the info identifies the modality, task, backend, vocabulary size or encoding settings, sequence length, and class labels

#### Scenario: Vision model info
- **WHEN** a caller inspects a trained vision model
- **THEN** the info identifies the modality, task, backend, class labels, input dimensions, channel layout, and normalization setting

#### Scenario: Info rejects a non-model value
- **WHEN** a caller passes a value that is not a model handle to the model info operation
- **THEN** the system returns `{:error, reason}` instead of raising

### Requirement: Raw-input prediction with fitted preprocessing
The system SHALL provide single-item and batch prediction operations that accept a trained model handle and raw modality-native inputs, apply the exact preprocessing fitted during training, and return decoded predictions.

#### Scenario: Tabular classification prediction
- **WHEN** a caller predicts with a trained tabular classification model and a map containing feature values without the target column
- **THEN** the system returns `{:ok, %{label: label, confidence: float, scores: %{label => probability}}}` using the training encoder settings

#### Scenario: Tabular regression prediction
- **WHEN** a caller predicts with a trained tabular regression model and a feature map
- **THEN** the system returns `{:ok, %{value: number}}` with the predicted numeric target

#### Scenario: Text prediction
- **WHEN** a caller predicts with a trained text model and a raw text string
- **THEN** the system tokenizes and pads the text using the stored vocabulary and sequence settings and returns a decoded classification prediction

#### Scenario: Vision prediction
- **WHEN** a caller predicts with a trained vision model and an image source or pre-decoded image tensor
- **THEN** the system decodes and preprocesses the image using the stored size, normalization, and channel layout without training augmentations and returns a decoded classification prediction

#### Scenario: Training preprocessing is reused
- **WHEN** prediction encounters categories, missing values, text lengths, or image dimensions different from the training samples
- **THEN** the system applies the stored category vocabularies, imputation statistics, truncation/padding, or resizing rules rather than recomputing preprocessing from the new input

#### Scenario: Batch prediction preserves order
- **WHEN** a caller predicts a list of raw inputs with a trained model
- **THEN** the system returns `{:ok, predictions}` with one decoded prediction per input in the same order

#### Scenario: Invalid prediction input
- **WHEN** a caller passes an input that is not valid for the model modality or lacks required feature columns
- **THEN** the system returns `{:error, reason}` identifying the invalid input and does not raise

### Requirement: Raw-data evaluation
The system SHALL provide an evaluation operation that accepts a trained model handle and labeled raw data in the same format used for training, applies the fitted preprocessing to the inputs, and returns requested metrics.

#### Scenario: Evaluate classification accuracy
- **WHEN** a caller evaluates a trained classification model with labeled raw data and no metric options
- **THEN** the system returns `{:ok, metrics}` containing an accuracy value

#### Scenario: Evaluate regression error
- **WHEN** a caller evaluates a trained regression model with labeled raw data and no metric options
- **THEN** the system returns `{:ok, metrics}` containing a mean squared error value

#### Scenario: Evaluate with requested metrics
- **WHEN** a caller supplies a list of metric names to the evaluation operation
- **THEN** the returned metrics map contains the requested metrics and reports errors for unsupported metrics

#### Scenario: Evaluation data error
- **WHEN** a caller evaluates with empty data, missing labels or target values, or malformed inputs
- **THEN** the system returns `{:error, reason}` and does not raise

### Requirement: Portable model persistence
The system SHALL save models produced by high-level training into a self-contained artifact containing all preprocessing, labels, model state, and metadata needed to restore predictions, and SHALL load such artifacts back into an equivalent model handle.

#### Scenario: Save and load round-trip
- **WHEN** a caller saves a trained model to a path and loads it back
- **THEN** the loaded model returns predictions equivalent to the original model and preserves its modality, task, backend, classes, preprocessing settings, and training metadata

#### Scenario: Round-trip across modalities
- **WHEN** a caller saves and loads trained tabular, text, and vision models
- **THEN** each restored model accepts the modality-native raw inputs and produces the same predictions as before saving

#### Scenario: Missing artifact
- **WHEN** a caller attempts to load a model from a path that does not exist
- **THEN** the system returns `{:error, reason}` without raising

#### Scenario: Corrupt or unsupported artifact
- **WHEN** a caller attempts to load a file that is not a valid model artifact or has an unsupported format version
- **THEN** the system returns `{:error, reason}` without raising and does not return a partial model
