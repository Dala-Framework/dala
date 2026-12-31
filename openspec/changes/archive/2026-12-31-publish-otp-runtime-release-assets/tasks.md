# Tasks

## 1. Restore the missing canonical release assets

- [x] 1.1 Collect the four pinned OTP runtime tarballs for hash `73ba6e0f` (`otp-android-73ba6e0f.tar.gz`, `otp-android-arm32-73ba6e0f.tar.gz`, `otp-ios-sim-73ba6e0f.tar.gz`, `otp-ios-device-73ba6e0f.tar.gz`) from the existing published release for the same hash or rebuild via `dala_dev/scripts/release/*`, and verify file names/sizes/checksums are recorded before upload. (Downloaded existing published assets to `/tmp/dala-otp-73ba6e0f/`; SHA256 recorded in `verification.md`.)
- [ ] 1.2 Create or update GitHub release `otp-73ba6e0f` in `Dala-Framework/dala` and upload all four assets, then verify each canonical URL returns a downloadable response (`curl -I` shows HTTP 200/302) for the four expected asset URLs.

## 2. Align release tooling and docs with the canonical location

- [x] 2.1 Update `dala_dev/scripts/release/publish.sh` to default to (or require) the canonical repo `Dala-Framework/dala` and keep asset naming aligned with `DalaDev.OtpDownloader`; verified with `bash -n` and grep showing default `REPO:=Dala-Framework/dala` and no non-canonical repo default remaining (edited in `dala_dev/scripts/release/publish.sh`).
- [x] 2.2 Update OTP release docs (`dala_dev/scripts/release/README.md` and/or `dala_dev/build_release.md`) with the canonical publish target and a post-publish URL verification checklist/command; verified by reading updated docs and running the documented verification loop (currently returns 404 for all four canonical URLs, confirming assets remain unpublished until task 1.2).

## 3. End-to-end confirmation

- [ ] 3.1 Confirm the originally reported iOS device download path is fixed by running the same download URL (`curl -I https://github.com/Dala-Framework/dala/releases/download/otp-73ba6e0f/otp-ios-device-73ba6e0f.tar.gz`) and verifying it resolves successfully; record the result in the change notes or PR description.
