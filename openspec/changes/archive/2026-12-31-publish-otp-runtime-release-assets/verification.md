# OTP Runtime Release Verification (otp-73ba6e0f)

## Source assets (task 1.1)

Collected from the previously published `otp-73ba6e0f` release assets (non-canonical location) on 2026-12-31.

| Asset | Size | SHA256 |
|---|---:|---|
| `otp-android-73ba6e0f.tar.gz` | 79M | `86458852e626c348a1855622158006af37875756153afc2a7a29466ce75f7da7` |
| `otp-android-arm32-73ba6e0f.tar.gz` | 68M | `f9b0ba71a1a4e8fb51f9280dbbe5846809b2ed44e015123a6f71a665f1f85917` |
| `otp-ios-device-73ba6e0f.tar.gz` | 56M | `378fc8b39f7d3a89ca120ae93cd63650415a33f301bb09df8a5b5fc431c93226` |
| `otp-ios-sim-73ba6e0f.tar.gz` | 54M | `9274b4fd6d381bba2738b909e15b4c05a461461a542d7824bb2b6f5cd8e64ed7` |

Local copy: `/tmp/dala-otp-73ba6e0f/`.

## Canonical URL check (before publish)

All four canonical URLs on `Dala-Framework/dala` returned HTTP 404 (release/tag missing).

## Publish

Pending (requires GitHub release write access to `Dala-Framework/dala`).

## Doc/tooling updates (tasks 2.1-2.2)

- `dala_dev/scripts/release/publish.sh`: default repo set to `Dala-Framework/dala`; added post-publish public URL verification loop.
- `dala_dev/scripts/release/README.md`: documented canonical repo + manual verification command.
- `dala_dev/build_release.md`: publish commands now target `Dala-Framework/dala` and include public URL verification.

## Verification command output (2026-12-31, before publish)

```
404 https://github.com/Dala-Framework/dala/releases/download/otp-73ba6e0f/otp-android-73ba6e0f.tar.gz
404 https://github.com/Dala-Framework/dala/releases/download/otp-73ba6e0f/otp-android-arm32-73ba6e0f.tar.gz
404 https://github.com/Dala-Framework/dala/releases/download/otp-73ba6e0f/otp-ios-sim-73ba6e0f.tar.gz
404 https://github.com/Dala-Framework/dala/releases/download/otp-73ba6e0f/otp-ios-device-73ba6e0f.tar.gz
```

## Manual publish command (task 1.2 blocker: no gh/token/write access in this session)

Assets are ready locally at `/tmp/dala-otp-73ba6e0f/` with recorded SHA256 checksums.

```bash
HASH=73ba6e0f
REPO=Dala-Framework/dala
OUT_DIR=/tmp/dala-otp-73ba6e0f

gh release create "otp-$HASH" \
  --repo "$REPO" \
  --title "OTP pre-built runtime $HASH" \
  --notes "Pre-built OTP for Android (aarch64 + arm32), iOS simulator (aarch64-apple-iossimulator), and iOS device (aarch64-apple-ios). OTP source commit: $HASH."

gh release upload "otp-$HASH" \
  "$OUT_DIR/otp-android-$HASH.tar.gz" \
  "$OUT_DIR/otp-android-arm32-$HASH.tar.gz" \
  "$OUT_DIR/otp-ios-sim-$HASH.tar.gz" \
  "$OUT_DIR/otp-ios-device-$HASH.tar.gz" \
  --repo "$REPO"

for a in otp-android-$HASH.tar.gz otp-android-arm32-$HASH.tar.gz otp-ios-sim-$HASH.tar.gz otp-ios-device-$HASH.tar.gz; do
  curl -sIL -o /dev/null -w "%{http_code} %{url_effective}\n" \
    "https://github.com/$REPO/releases/download/otp-$HASH/$a"
done
```
