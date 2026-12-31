# Proposal

## Why

iOS device native builds fail because `DalaDev.OtpDownloader` cannot fetch the pinned prebuilt OTP runtime (`otp-ios-device-73ba6e0f`) from the expected GitHub release URL (`https://github.com/Dala-Framework/dala/releases/download/otp-73ba6e0f/otp-ios-device-73ba6e0f.tar.gz`, HTTP 404). The `otp-73ba6e0f` release/tag and its assets are missing from `Dala-Framework/dala`, while the same hash assets were published to a non-canonical GitHub release location, indicating publish-location drift; clients have no downloadable runtime at the URL the downloader uses.

## What Changes

- Publish the pinned prebuilt OTP runtime tarballs for hash `73ba6e0f` to the canonical client download location (`Dala-Framework/dala`, release tag `otp-73ba6e0f`) so `DalaDev.OtpDownloader` can download them.
- Ensure the full expected asset set is present for the pinned hash: `otp-android-73ba6e0f.tar.gz`, `otp-android-arm32-73ba6e0f.tar.gz`, `otp-ios-sim-73ba6e0f.tar.gz`, and `otp-ios-device-73ba6e0f.tar.gz`.
- Align release tooling/documentation (`dala_dev/scripts/release/publish.sh` default repo and release docs) with the canonical download location to prevent future asset/location drift.
- Add a publish-time verification step/checklist that confirms the public download URLs for the pinned hash resolve successfully after upload.

## Capabilities

### New Capabilities
- `otp-runtime-distribution`: Pinned prebuilt mobile OTP runtime release assets are published at the canonical download location expected by DalaDev tooling, with verification that client download URLs resolve.

### Modified Capabilities

## Impact

- Affected code/docs: `dala_dev/scripts/release/publish.sh` (default repo/target), `dala_dev/build_release.md` and/or `dala_dev/scripts/release/README.md` (release/publish instructions), and possibly `lib/dala_dev/otp_downloader.ex` only if URL configuration is needed.
- Affected release operations: GitHub release `otp-73ba6e0f` assets on `Dala-Framework/dala` (canonical downloader source) must be created/replaced with the correct tarballs.
- External dependencies/systems: GitHub Releases, OTP cross-compile artifacts produced by `dala_dev/scripts/release/*`, and client machines downloading via `curl`.
- Assumption: `Dala-Framework/dala` is the canonical public download location because it is hardcoded in `DalaDev.OtpDownloader.@base_url`; existing published assets for the same hash may be used as the source for mirroring/upload if they match the pinned hash.
