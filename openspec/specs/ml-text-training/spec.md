# ml-text-training Specification

## Purpose

Enable on-device training of text models in Dala by tokenizing text with a reusable vocabulary, encoding sequences with padding and truncation, loading labeled text datasets, and building text-classification models.

## Requirements

### Requirement: Vocabulary construction
The system SHALL build a vocabulary from a text corpus in word or character mode with configurable maximum size, optional lowercasing, optional punctuation handling, and configurable special tokens.

#### Scenario: Word vocabulary from corpus
- **WHEN** a vocabulary is built in word mode from a corpus of sentences
- **THEN** the vocabulary contains tokens observed in the corpus and reserves special tokens for padding and unknown values

#### Scenario: Character vocabulary
- **WHEN** a vocabulary is built in character mode from text
- **THEN** every distinct character in the corpus can be encoded and decoded back to the original text

#### Scenario: Vocabulary size limit
- **WHEN** a maximum vocabulary size is specified smaller than the observed token count
- **THEN** the vocabulary keeps at most that many non-special tokens, preferring the most frequent tokens

### Requirement: Tokenization and detokenization
The system SHALL encode text into integer token identifiers and decode identifiers back into text using the vocabulary's special-token handling.

#### Scenario: Encode sentence
- **WHEN** a sentence is encoded with a built vocabulary
- **THEN** the result is a list or tensor of integer identifiers matching the vocabulary

#### Scenario: Unknown token handling
- **WHEN** encoding text containing a token absent from the vocabulary
- **THEN** the unknown token identifier is used in its place

#### Scenario: Decode round-trip
- **WHEN** encoded tokens are decoded with word-mode settings
- **THEN** the decoded text reconstructs the original normalized words

### Requirement: Vocabulary persistence
The system SHALL save a trained vocabulary to disk and load it back with identical token mappings and settings.

#### Scenario: Save and load vocabulary
- **WHEN** a caller saves a vocabulary and loads it from the same path
- **THEN** encoding with the loaded vocabulary produces identical token identifiers to the original

#### Scenario: Invalid vocabulary file
- **WHEN** a caller loads a vocabulary from a missing or invalid path
- **THEN** the system returns an error without raising

### Requirement: Sequence encoding with padding and truncation
The system SHALL encode batches of texts into fixed-length integer tensors using configured maximum length, padding side, padding token, and truncation side, and optionally produce attention masks and original length information.

#### Scenario: Padding short sequence
- **WHEN** a short text is encoded with a maximum length larger than its token count
- **THEN** its sequence is padded to the maximum length on the configured side

#### Scenario: Truncating long sequence
- **WHEN** a long text is encoded with a maximum length smaller than its token count
- **THEN** its sequence is truncated to the maximum length from the configured side

#### Scenario: Attention mask
- **WHEN** sequences are encoded with attention mask generation enabled
- **THEN** mask entries are `1` for real tokens and `0` for padding tokens

#### Scenario: Batch encoding shape
- **WHEN** a list of texts is encoded with maximum length 32
- **THEN** the result is an integer tensor of shape `{N, 32}` where `N` is the number of texts

### Requirement: Labeled text dataset ingestion
The system SHALL build a text classification dataset from explicit labeled text pairs, CSV files, or JSONL files with configurable text and label fields.

#### Scenario: Labeled pairs
- **WHEN** a caller supplies a list of `{text, label}` pairs
- **THEN** the dataset encodes texts to sequences and maps string labels to integer classes

#### Scenario: CSV ingestion
- **WHEN** a caller loads a CSV file with specified text and label columns
- **THEN** each row becomes a sample with the configured text and label values

#### Scenario: JSONL ingestion
- **WHEN** a caller loads a JSONL file containing text and label fields
- **THEN** each valid line becomes a sample and blank lines are ignored

#### Scenario: Missing columns or invalid rows
- **WHEN** input rows do not contain the configured text or label fields
- **THEN** the system returns an error identifying the malformed row or missing field

### Requirement: Text classification model preset
The system SHALL build a text-classification model graph from options for vocabulary size, embedding dimension, maximum sequence length, number of classes, and pooling strategy.

#### Scenario: Model built for classification
- **WHEN** a caller builds a text classifier for a vocabulary of 1000 tokens and 3 classes with sequence length 32
- **THEN** the resulting Axon graph accepts `{batch, 32}` integer token inputs and produces 3 class logits per sequence

### Requirement: End-to-end text training workflow
The system SHALL allow training a text-classification model from a labeled text dataset using the unified training workflow.

#### Scenario: Train text classifier
- **WHEN** a caller trains a text model on a small labeled text dataset for one epoch
- **THEN** training completes and returns a trained model plus epoch history and loss metrics
