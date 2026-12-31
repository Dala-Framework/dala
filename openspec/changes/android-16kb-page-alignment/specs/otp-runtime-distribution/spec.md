# Spec Delta

## ADDED Requirements

### Requirement: Published Android OTP runtime binaries are 16 KB page-size compatible
The Android OTP runtime tarballs published for a pinned OTP hash SHALL contain native shared libraries with ELF LOAD segments aligned to at least 16 KB (16384 bytes) for each supported Android target, so consuming Android apps can satisfy 16 KB page-size compatibility.

#### Scenario: Android arm64 runtime binaries are 16 KB aligned
- **WHEN** the pinned OTP runtime release for Android arm64 is published
- **THEN** every native shared library packaged in that Android arm64 tarball has ELF LOAD segment alignment of at least 16 KB

#### Scenario: Android arm32 runtime binaries are 16 KB aligned
- **WHEN** the pinned OTP runtime release for Android arm32 is published
- **THEN** every native shared library packaged in that Android arm32 tarball has ELF LOAD segment alignment of at least 16 KB
