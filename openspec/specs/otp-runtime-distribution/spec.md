# OTP Runtime Distribution Specification

## Purpose

Ensures pinned prebuilt mobile OTP runtime assets are publicly downloadable at the canonical location used by DalaDev tooling.

## Requirements

### Requirement: Pinned OTP runtime assets are downloadable at the canonical location
The release process SHALL publish every prebuilt mobile OTP runtime tarball for a pinned OTP hash to the canonical GitHub release location used by `DalaDev.OtpDownloader`, so the downloader's public URL for each supported target resolves to the matching asset.

#### Scenario: iOS device runtime is requested for the pinned hash
- **WHEN** a client downloads the iOS device OTP runtime for the pinned hash from the canonical downloader URL
- **THEN** the request succeeds and returns the `otp-ios-device-<hash>.tar.gz` asset for that hash

#### Scenario: All supported mobile targets are published for the pinned hash
- **WHEN** the pinned OTP runtime release is published
- **THEN** the release contains downloadable assets for Android arm64, Android arm32, iOS simulator, and iOS device for that same hash

### Requirement: Release tooling targets the canonical OTP runtime location
The OTP runtime publish tooling and release instructions SHALL target the same canonical GitHub repository/tag naming used by `DalaDev.OtpDownloader`, and SHALL provide a verification step that confirms public download URLs resolve after publication.

#### Scenario: Maintainer publishes OTP runtime assets
- **WHEN** a maintainer follows the documented OTP runtime publish workflow
- **THEN** the assets are uploaded to the canonical release location expected by clients

#### Scenario: Publish verification detects a missing public asset
- **WHEN** a published asset is missing or not publicly downloadable at the canonical URL
- **THEN** the verification step reports the missing target URL so the release is not treated as complete

### Requirement: Published Android OTP runtime binaries are 16 KB page-size compatible
The Android OTP runtime tarballs published for a pinned OTP hash SHALL contain native shared libraries with ELF LOAD segments aligned to at least 16 KB (16384 bytes) for each supported Android target, so consuming Android apps can satisfy 16 KB page-size compatibility.

#### Scenario: Android arm64 runtime binaries are 16 KB aligned
- **WHEN** the pinned OTP runtime release for Android arm64 is published
- **THEN** every native shared library packaged in that Android arm64 tarball has ELF LOAD segment alignment of at least 16 KB

#### Scenario: Android arm32 runtime binaries are 16 KB aligned
- **WHEN** the pinned OTP runtime release for Android arm32 is published
- **THEN** every native shared library packaged in that Android arm32 tarball has ELF LOAD segment alignment of at least 16 KB
