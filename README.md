# Resonance iOS — Native Deep Dive Podcast & Clinical Trials App

A **100% native Swift / SwiftUI + `AVQueuePlayer` iOS application** (`iOS 17+`) built specifically for hands-free driving, CarPlay/Bluetooth audio, AirPods ear detection, and zero-wait locked-screen playback across all **15 Deep Dive Subject Hubs (1,880+ episodes)**.

---

## Why Native iOS Solves Every PWA Car / Lock-Screen Limitation

| Capability | iOS Safari / Home-Screen PWA | Native Resonance iOS (`UIBackgroundModes: audio`) |
| :--- | :--- | :--- |
| **CarPlay / Siri Incoming Text Dictation** | Freezes JS process during Siri speech; drops audio session until phone is unlocked | Native `AVAudioSession.interruptionNotification` automatically rewinds `1.5s` and resumes playback the instant Siri finishes |
| **Podcast Ends While Screen Is Locked** | Suspends new cross-origin stream fetch; forces unlocking phone + ~10s buffer wait | Native `AVQueuePlayer` + background flash pre-buffer (`ResonanceNextBuffer`) transitions in **0.00 seconds** |
| **Maps Turn-by-Turn Voice Prompts** | Talks over speech or drops audio | `.spokenAudio` + `.longFormAudio` policy pauses cleanly for 2s during turn prompts and resumes automatically |
| **Steering Wheel & AirPods Controls** | Limited WebKit MediaSession bridge | Full native `MPRemoteCommandCenter` (`Next`, `Prev`, `-15s`, `+30s`, variable speed `0.75×–2.0×`) |
| **Long Episode Descriptions** | Can push web buttons off-screen | Headline clamped to 2 lines; scrollable overview opens *below* transport buttons so controls never move |
| **Clinical Trials Atlas & Study Kit** | Web-only | Native **Trials** tab, Phase 3 / Gems / 6 Domain filters, **4-Tab Protocol Dossier**, synced Transcripts, Vocab & Quiz |

---

## Zero-Mac Setup Guide (Once Apple Activates Your Developer Account)

You do **not** need a Mac. Everything below is done in a normal web browser on Windows, and **GitHub Actions' macOS + Xcode cloud runner** compiles, signs, and pushes the app straight to **TestFlight** on your iPhone.

### Step 1: Register the Bundle ID & App Record (One-Time, 2 Minutes)
1. Sign in to **[developer.apple.com/account](https://developer.apple.com/account)**:
   - Copy your 10-character **Team ID** (top-right under your name, e.g. `A1B2C3D4E5`).
   - Go to **Certificates, Identifiers & Profiles → Identifiers → `+` → App IDs → App**:
     - **Description**: `Deep Dive Resonance Player`
     - **Bundle ID** (*Explicit*): `io.github.yorekms.resonance`
     - Click **Continue → Register**.
2. Sign in to **[appstoreconnect.apple.com](https://appstoreconnect.apple.com)** → **Apps → `+` → New App**:
   - **Platforms**: iOS
   - **Name**: `Deep Dive Resonance` (or any unique display name)
   - **Primary Language**: English (U.S.)
   - **Bundle ID**: select `io.github.yorekms.resonance`
   - **SKU**: `resonance-ios-001`

### Step 2: Create an App Store Connect API Key (One-Time, 1 Minute)
1. In **App Store Connect**, go to **Users and Access → Integrations → App Store Connect API → Team Keys → `+`**.
2. Name it `GitHub Actions CI` and choose role **Admin** (or **App Manager** / **Developer** — required so Xcode Cloud Signing can auto-manage provisioning profiles).
3. Copy the **Issuer ID** and **Key ID**, and click **Download API Key** to save `AuthKey_XXXXXXXXXX.p8` (open it in Notepad to copy its text).

### Step 3: Push This Repo to GitHub & Add 4 Secrets
Create a private (or public) GitHub repository (e.g. `yorekms/resonance-ios`), push this folder, and go to **Settings → Secrets and variables → Actions → New repository secret**:

| Secret Name | Value |
| :--- | :--- |
| `APPLE_TEAM_ID` | Your 10-character Team ID from `developer.apple.com/account` |
| `APP_STORE_CONNECT_KEY_ID` | 10-character Key ID (e.g. `2X9R4H8K3L`) |
| `APP_STORE_CONNECT_ISSUER_ID` | UUID Issuer ID (e.g. `69a6de7e-...`) |
| `APP_STORE_CONNECT_PRIVATE_KEY` | Full text contents of `AuthKey_*.p8` (including `-----BEGIN PRIVATE KEY-----` and `-----END PRIVATE KEY-----`) |

### Step 4: Install on Your iPhone via TestFlight
1. Trigger **Actions → Build & Deploy Resonance iOS (TestFlight) → Run workflow** on GitHub.
2. In ~4–5 minutes, the signed build lands in **App Store Connect → TestFlight** (`ITSAppUsesNonExemptEncryption = false` is already set in `Info.plist`, so Apple skips the export-compliance prompt automatically!).
3. Add your Apple ID under **Internal Testing** in App Store Connect, open Apple's free **TestFlight** app on your iPhone, and tap **Install**.
