# ml-vision-training Specification

## Purpose

Enable on-device training of image models in Dala by loading labeled image collections, decoding and preprocessing images, applying deterministic augmentations, collating batches, and building image-classification models.

## Requirements

### Requirement: Image dataset loading from class folders
The system SHALL build a labeled image dataset from a directory whose immediate subdirectories are class names, assigning labels in deterministic sorted class-name order.

#### Scenario: Class folders discovered
- **WHEN** a caller loads an image dataset from a root directory containing class subdirectories with image files
- **THEN** the dataset contains one sample per image with the class label matching its parent directory name

#### Scenario: Class label ordering
- **WHEN** class directories exist in non-alphabetical creation order
- **THEN** class labels and class-name metadata follow sorted class-name order consistently across loads

#### Scenario: Empty or missing directory
- **WHEN** a caller loads from a missing or empty directory
- **THEN** the system returns an error describing the missing or empty dataset

### Requirement: Labeled image pair loading
The system SHALL build an image dataset from an explicit list of `{image_source, label}` pairs.

#### Scenario: Explicit pairs
- **WHEN** a caller provides labeled pairs and optional class names
- **THEN** the dataset preserves the supplied order and label values

### Requirement: Pluggable image decoding
The system SHALL convert image sources into RGB tensors using a caller-supplied decoder function, defaulting to accepting already-decoded Nx tensors and raw pixel binaries with explicit dimensions.

#### Scenario: Decoder callback used
- **WHEN** a caller supplies a decoder function with an image path or binary
- **THEN** the system calls the decoder and uses its returned tensor as the image

#### Scenario: Pre-decoded tensor accepted
- **WHEN** a dataset source is already an `{H, W, C}` Nx tensor
- **THEN** the system uses it directly without invoking a decoder

#### Scenario: Decode failure
- **WHEN** a source cannot be decoded into an image tensor
- **THEN** the system returns an error identifying the failing source rather than silently skipping it

### Requirement: Image preprocessing for training
The system SHALL resize images to a target height and width, normalize pixel values with supported schemes, and convert channel layout between NHWC and NCHW while preserving batch dimensions.

#### Scenario: Resize arbitrary image
- **WHEN** an `{H, W, 3}` image is resized to `{224, 224}`
- **THEN** the result has shape `{224, 224, 3}` with pixel values sampled from the source

#### Scenario: ImageNet normalization
- **WHEN** an RGB image is normalized with the ImageNet scheme
- **THEN** each channel is scaled to `[0, 1]` and normalized with the ImageNet mean and standard deviation

#### Scenario: Channel layout conversion
- **WHEN** a batch of NHWC images is converted to NCHW
- **THEN** the batch result has shape `{N, 3, H, W}` and values correspond to the original images

### Requirement: Deterministic image augmentations
The system SHALL provide horizontal flip, random crop, brightness, and contrast augmentations configured by options and reproducible under a fixed seed.

#### Scenario: Augmentations reproducible
- **WHEN** the same image and augmentation options are applied twice with the same seed
- **THEN** both calls return identical augmented tensors

#### Scenario: Augmentations disabled for evaluation
- **WHEN** an augmentation pipeline is created with augmentations disabled
- **THEN** applying it returns an image with only deterministic resizing and normalization applied

#### Scenario: Horizontal flip changes orientation
- **WHEN** horizontal flip is enabled with probability 1.0
- **THEN** the output image is the left-right mirror of the input

### Requirement: Batched image collation
The system SHALL collate encoded images and labels into batched input and target tensors suitable for model training.

#### Scenario: Batch shapes
- **WHEN** a caller batches eight resized RGB images with labels
- **THEN** the input batch has shape `{8, H, W, 3}` (or `{8, 3, H, W}` when configured) and targets have shape `{8}`

### Requirement: Image classification model presets
The system SHALL build a convolutional image-classification model graph from options for input dimensions, number of classes, and channel layout.

#### Scenario: Model built for classes and input shape
- **WHEN** a caller requests a CNN preset for 224x224 RGB input and 10 classes
- **THEN** the resulting Axon graph accepts batched image inputs and produces 10 class logits per sample

### Requirement: End-to-end vision training workflow
The system SHALL allow training an image-classification model directly from an image dataset using the unified training workflow.

#### Scenario: Train from image folders
- **WHEN** a caller trains a vision model on a small labeled image dataset for one epoch
- **THEN** training completes and returns a trained model plus epoch history and loss metrics
