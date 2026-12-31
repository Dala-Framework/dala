# Design

## Context

See `proposal.md` for motivation. The pinned OTP runtime hash is `73ba6e0f` (`DalaDev.OtpDownloader` in `dala_dev`). The downloader fetches from `https://github.com/Dala-Framework/dala/releases/download/otp-73ba6e0f/<asset>.tar.gz`, but that release/tag currently returns 404. The same four target assets exist in a non-canonical GitHub release location for `otp-73ba6e0f`. `dala_dev/scripts/release/publish.sh` previously defaulted to a non-canonical repo, while release docs/scripts live in `dala_dev/scripts/release/`.

Constraints:
- Planning only in this change; no code/release mutation is performed here.
- Canonical client download location is assumed to be `Dala-Framework/dala` because it is hardcoded in `DalaDev.OtpDownloader`.
- Asset names must match the downloader's expected names (`otp-android-73ba6e0f.tar.gz`, `otp-android-arm32-73ba6e0f.tar.gz`, `otp-ios-sim-73ba6e0f.tar.gz`, `otp-ios-device-73ba6e0f.tar.gz`).

## Goals / Non-Goals

**Goals:**
- Restore client downloads for the pinned OTP runtime hash by making the expected assets available at the canonical URL.
- Prevent recurrence by aligning publish tooling/docs with the canonical release location.
- Make publish completion verifiable via public URL checks.

**Non-Goals:**
- Changing the pinned OTP hash or rebuilding OTP runtimes for a new hash.
- Redesigning OTP downloader fallback behavior (already handled in archived `dala_dev` change).
- Adding CI automation for cross-compiling OTP runtimes.

## Decisions

### 1. Publish to the downloader's canonical location (`Dala-Framework/dala`)
- **Decision:** Treat `Dala-Framework/dala` release tag `otp-73ba6e0f` as the canonical publication target.
- **Rationale:** This is the URL clients already use; fixing the source of truth avoids client-side config drift.
- **Alternatives considered:**
  - Change `DalaDev.OtpDownloader` to the non-canonical release location: rejected because it bakes a non-framework repo into client tooling and breaks existing expectations.
  - Support multiple download mirrors in code: useful later, but unnecessary to fix the reported outage.

### 2. Reuse existing matching assets when available
- **Decision:** For hash `73ba6e0f`, prefer uploading the already-built assets from the existing published release (after verifying names/sizes/checksums) to `Dala-Framework/dala`.
- **Rationale:** Fastest low-risk restore; avoids rebuilding cross-compiled runtimes.
- **Alternatives considered:**
  - Rebuild all tarballs from OTP source: higher cost and toolchain risk; use only if existing assets are missing/invalid.

### 3. Align publish defaults/docs and add URL verification
- **Decision:** Update `dala_dev/scripts/release/publish.sh` default `REPO` (or require explicit canonical repo) and docs to name `Dala-Framework/dala`, and include a post-publish check that `curl -I` (or equivalent) resolves each expected asset URL.
- **Rationale:** The previous non-canonical default conflicted with downloader behavior and enabled drift.
- **Alternatives considered:**
  - Documentation-only fix: rejected because the script default would continue to drift.

## Risks / Trade-offs

- [Wrong canonical repo assumption] → Confirm `Dala-Framework/dala` ownership/access before publish; if different, update downloader and publish tooling in the same coordinated change.
- [Asset mismatch/corruption when mirroring] → Verify tarball names and checksums/sizes against source assets before/after upload.
- [Partial publish leaves some targets broken] → Publish/verify the full four-asset set, not only ios-device.
- [No GitHub release permissions/CLI auth] → Use documented manual `gh`/web upload path and record exact commands.

## Migration Plan

1. Obtain the four `otp-73ba6e0f` tarballs (download from the existing published release or rebuild via `dala_dev/scripts/release/*`).
2. Create or update GitHub release `otp-73ba6e0f` in `Dala-Framework/dala` and upload all four assets.
3. Verify each canonical URL returns HTTP 200/302 (downloadable).
4. Update publish script/docs to the canonical repo and include verification steps.
5. Rollback: re-upload the previous known-good asset(s) to the same release tag; no client code rollback needed if only assets were corrected.

## Open Questions

- Should `DalaDev.OtpDownloader` also support a configurable mirror/base URL for future outages, or is canonical-repo alignment sufficient for now?
