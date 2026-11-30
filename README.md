# PineNoAds-iOS

Standalone Theos tweak removing feed ads, short-drama blocking/countdown ads, mid-roll ads, and TopView/splash ads in **PineDrama** (`com.ss.iphone.ttmd.video`).

## 1. Build `PineNoAds.dylib` via GitHub Actions

Move `PineNoAds-iOS/` into its own repository root and push to `main`:

```bash
cd PineNoAds-iOS
git init
git branch -M main
git add .
git commit -m "Initial PineNoAds-iOS tweak"
git remote add origin <your-github-repo-url>
git push -u origin main
```

GitHub Actions (`.github/workflows/build-dylib.yml`) runs on `macos-latest`, compiles `PineNoAds.dylib` with Theos, verifies the `arm64` Mach-O binary, and publishes the **`PineNoAds-dylib`** workflow artifact (`dist/PineNoAds.dylib`).

## 2. Install onto iOS

### Method A — TrollStore + TrollFools (Recommended)

1. Install PineDrama from the App Store (or decrypted IPA via TrollStore).
2. Download `PineNoAds.dylib` from the GitHub Actions run artifact.
3. Open **TrollFools**, select **PineDrama**, tap **Inject**, and choose `PineNoAds.dylib`.
4. No resigning or 7-day re-signing required.

### Method B — Sideloading Fallback (`cyan` / Sideloadly)

Inject `PineNoAds.dylib` into a decrypted PineDrama `.ipa` before signing:

```bash
pip install pyzule-rw
cyan -i PineDrama.ipa -o PineDrama_PineNoAds.ipa -f PineNoAds.dylib
```

Or add `PineNoAds.dylib` in **Sideloadly** under *Advanced Options → Inject dylibs/frameworks* and sideload.

## 3. Live Syslog Verification

Connect your iPhone via USB and filter device logs for `[PineNoAds]`:

```bash
pip install pymobiledevice3
pymobiledevice3 syslog live --match PineNoAds
```

Expected on launch:
```text
[PineNoAds] Loaded into com.ss.iphone.ttmd.video
```
When ads are stripped from feed or drama batches, lines like the following appear:
```text
[PineNoAds] TTKFeedShortDramaPbResponseSerializer.ttk_normalizedAwemeList:: removed X ads (N -> M)
```
