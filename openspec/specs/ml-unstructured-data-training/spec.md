# ml-unstructured-data-training Specification

## Purpose

Enable on-device training from unstructured and mixed-schema records (maps, CSV, JSON, JSONL) in Dala by inferring a schema, encoding categorical and numeric features consistently, handling missing values, and building classification or regression models.

## Requirements

### Requirement: Record ingestion from maps
The system SHALL accept a list of map records where values may be numbers, strings, atoms, booleans, or nil, and preserve record order as sample order.

#### Scenario: Maps ingested
- **WHEN** a caller loads a dataset from a non-empty list of map records
- **THEN** the dataset reports sample count equal to the list length and infers one column per record key

#### Scenario: Empty record list
- **WHEN** a caller loads a dataset from an empty list
- **THEN** the system returns an error describing the missing records

### Requirement: CSV parsing
The system SHALL parse CSV input with a header row, supporting quoted fields, embedded commas, embedded newlines, and escaped quotes, and return an error for malformed input.

#### Scenario: Quoted fields with commas
- **WHEN** a CSV row contains a quoted field with a comma
- **THEN** the comma remains part of that field's value rather than splitting the column

#### Scenario: Escaped quotes
- **WHEN** a CSV field contains doubled quotes inside a quoted value
- **THEN** the parsed value contains single quote characters

#### Scenario: Multiline quoted field
- **WHEN** a quoted field spans multiple physical lines
- **THEN** the parser treats it as a single row value

#### Scenario: Missing header
- **WHEN** CSV input has no header row
- **THEN** the system returns an error

### Requirement: JSON and JSONL ingestion
The system SHALL parse JSON arrays of objects and newline-delimited JSON objects into record lists using the project's JSON codec and return contextual errors for invalid input.

#### Scenario: JSON array of objects
- **WHEN** a caller loads a JSON file containing an array of records
- **THEN** each object becomes a sample record

#### Scenario: JSONL blank lines
- **WHEN** a JSONL file contains blank lines between records
- **THEN** blank lines are skipped and all valid records are loaded

#### Scenario: Invalid JSONL line
- **WHEN** a JSONL file contains an unparseable line
- **THEN** the system returns an error including the failing line number

### Requirement: Schema and column type inference
The system SHALL infer each column's type as numeric, categorical, or unsupported from sample records, treating nil and empty string values as missing and ignoring them during type inference.

#### Scenario: Infer mixed columns
- **WHEN** records contain a numeric column, a string column, and a column with nil values
- **THEN** the schema classifies the numeric column as numeric, the string column as categorical, and reports missing counts per column

#### Scenario: Mixed numeric and text values
- **WHEN** a column contains both numbers and non-numeric strings
- **THEN** the schema treats it as categorical unless an explicit type override is provided

### Requirement: Explicit schema overrides
The system SHALL allow callers to override inferred column types and specify target and ignored columns.

#### Scenario: Target and ignored columns
- **WHEN** a caller marks a column as the target and another as ignored
- **THEN** the target is separated from inputs and the ignored column is excluded from encoded features

#### Scenario: Override column type
- **WHEN** a caller declares a numeric-looking column as categorical
- **THEN** the encoder treats that column as categorical

### Requirement: Feature encoding pipeline
The system SHALL fit feature encoders on training records only and apply the fitted encoders to validation and test records, supporting label encoding, one-hot encoding, numeric scaling or normalization, and configurable missing-value strategies.

#### Scenario: Fit on training only
- **WHEN** encoders are fit on the training split and applied to the validation split
- **THEN** category vocabularies and numeric statistics come exclusively from the training split

#### Scenario: Unseen category
- **WHEN** a validation or test record contains a category not present in training
- **THEN** the unseen category is mapped deterministically to a reserved unknown bucket without raising

#### Scenario: Missing value strategy
- **WHEN** a record has a missing numeric or categorical value and a missing-value strategy is configured
- **THEN** the value is imputed or the row is dropped according to the configured strategy

#### Scenario: One-hot categorical encoding
- **WHEN** a categorical column with three known categories is one-hot encoded
- **THEN** the encoded feature matrix contains three indicator columns for that feature

### Requirement: Dataset splitting and tensor output
The system SHALL split encoded datasets into train, validation, and test tensors using deterministic seeds and produce `{inputs, targets}` tensor tuples compatible with training backends.

#### Scenario: Deterministic split
- **WHEN** the same records are split with the same seed and fractions
- **THEN** the resulting train, validation, and test subsets are identical across runs

#### Scenario: Encoded tensor output
- **WHEN** an encoding pipeline transforms a dataset
- **THEN** inputs and targets are numeric Nx tensors with a leading sample dimension

### Requirement: Classification and regression model presets
The system SHALL build an Axon model graph for tabular classification or regression from options for input feature count, hidden sizes, and output classes.

#### Scenario: Classification preset
- **WHEN** a caller builds a classification preset for 12 input features and 4 classes
- **THEN** the model accepts `{batch, 12}` numeric inputs and outputs 4 class logits per sample

#### Scenario: Regression preset
- **WHEN** a caller builds a regression preset for 12 input features
- **THEN** the model accepts `{batch, 12}` numeric inputs and outputs a single numeric prediction per sample

### Requirement: End-to-end unstructured training workflow
The system SHALL allow training a classification or regression model directly from ingested records using the unified training workflow.

#### Scenario: Train tabular classifier
- **WHEN** a caller loads records from a CSV or map list, encodes them, and trains a classification model for one epoch
- **THEN** training completes and returns a trained model plus epoch history and loss metrics

#### Scenario: Train tabular regressor
- **WHEN** a caller encodes numeric records with a numeric target and trains a regression model for one epoch
- **THEN** training completes and returns a trained model plus epoch history and loss metrics
