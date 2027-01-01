# Spec Delta

## MODIFIED Requirements

### Requirement: Dala-produced Android native artifacts are 16 KB page-size compatible
The Android native build for a Dala project SHALL produce native shared libraries whose ELF LOAD segments are aligned to at least 16 KB (16384 bytes) for each configured Android ABI, so the packaged app satisfies Android 16 KB page-size compatibility requirements. All in-repo Android native build entry points that build or link Dala-produced Android native shared libraries (including generated-project templates, in-repo example Android projects, and legacy/reference build files kept in this repo) SHALL apply both 16 KB ELF alignment link arguments (`max-page-size=16384` and `common-page-size=16384`). When a Rust target is cross-compiled as part of such a build, the Rust link configuration SHALL also include both 16 KB page-size link arguments.

#### Scenario: Built JNI library is 16 KB aligned
- **WHEN** a user builds a generated Dala Android project for a configured ABI
- **THEN** each Dala-produced native shared library for that ABI has ELF LOAD segment alignment of at least 16 KB

#### Scenario: Alignment is enforced by the build configuration
- **WHEN** a Dala Android native build is run with supported toolchain prerequisites
- **THEN** the build configuration applies 16 KB ELF alignment without relying on ambient environment variables being set by the user

#### Scenario: In-repo example Android native build is 16 KB aligned
- **WHEN** a developer builds an in-repo Dala Android example project for a configured ABI
- **THEN** each Dala-produced native shared library produced by that example build has ELF LOAD segment alignment of at least 16 KB

#### Scenario: Legacy reference build entry point enforces 16 KB alignment
- **WHEN** a developer uses an in-repo legacy/reference Android native build entry point that links a Dala-produced shared library
- **THEN** that build entry point applies both required 16 KB ELF alignment link arguments to the linked shared library
