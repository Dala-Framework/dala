# Spec Delta

## ADDED Requirements

### Requirement: Dala-produced Android native artifacts are 16 KB page-size compatible
The Android native build for a Dala project SHALL produce native shared libraries whose ELF LOAD segments are aligned to at least 16 KB (16384 bytes) for each configured Android ABI, so the packaged app satisfies Android 16 KB page-size compatibility requirements.

#### Scenario: Built JNI library is 16 KB aligned
- **WHEN** a user builds a generated Dala Android project for a configured ABI
- **THEN** each Dala-produced native shared library for that ABI has ELF LOAD segment alignment of at least 16 KB

#### Scenario: Alignment is enforced by the build configuration
- **WHEN** a Dala Android native build is run with supported toolchain prerequisites
- **THEN** the build configuration applies 16 KB ELF alignment without relying on ambient environment variables being set by the user
