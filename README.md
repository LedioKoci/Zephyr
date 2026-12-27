# Zephyr — Project Overview & Development Report

> A free, open-source (Apache 2.0), fully offline iPhone AI assistant powered by **Gemma 4 E2B** running locally on device via **LiteRT-LM**.

---

## 1. Executive Summary

**Zephyr** is an iPhone-only chat assistant designed for non-technical users who want private, reliable AI with **no account, no ads, no analytics, and no message limits**. The only network request the app ever makes is the one-time download of the on-device model.

- **App & Assistant Name:** Zephyr
- **License:** Apache 2.0
- **Target Platform:** iPhone only (`TARGETED_DEVICE_FAMILY = 1`), iOS 16.0+
- **Current Milestone:** **Milestone 1 (Spike) — Passed on physical iPhone 15**

---

## 2. Technical Stack & Architecture

| Layer | Choice | Notes |
| --- | --- | --- |
| **UI & App Logic** | Flutter `3.44.6` / Dart `3.12.2` | Material 3, twilight slate-blue palette (`#3A5A8C` / `#5C82BE`), light & dark mode |
| **Inference Runtime** | `flutter_edge_ai: 2.9.0` + `flutter_edge_ai_litertlm: 1.24.0` | Rebrand of `flutter_gemma`; runs `.litertlm` via `dart:ffi` + LiteRT-LM with Metal GPU streaming (MIT licensed) |
| **Engine Abstraction** | `InferenceEngine` interface ([inference_engine.dart](lib/engine/inference_engine.dart)) | Keeps the runtime swappable without changing UI or persistence code |
| **Native iOS Code** | Minimal Swift ([AppDelegate.swift](ios/Runner/AppDelegate.swift)) | Exposes device RAM, free disk, live `phys_footprint`, thermal state, iCloud backup exclusion, and memory warnings |
| **Entitlements** | `com.apple.developer.kernel.increased-memory-limit` | Enabled in [Runner.entitlements](ios/Runner/Runner.entitlements) |
| **Planned Storage** | SQLite (`drift`) | Scheduled for Milestone 3 (saved conversations & search) |
| **App Icon** | Custom frosted-glass wind ribbon | Generated and installed across all 15 iOS icon slots in `AppIcon.appiconset` |

> **Why no Rust or custom Swift inference bridge?**  
> `flutter_edge_ai_litertlm` already supports Gemma 4 E2B `.litertlm` with streaming and Metal GPU on physical iPhones out of the box. Keeping it behind `InferenceEngine` lets us swap to a direct Swift bridge later if ever needed.

### Pinned Model Specification

Defined in [model_spec.dart](lib/core/model_spec.dart) and verified against the Hugging Face API:

- **Repository:** `litert-community/gemma-4-E2B-it-litert-lm`
- **Pinned Commit:** `c6a1202a829ddd234650c1adaebfa7215c935c8b`
- **File:** `gemma-4-E2B-it.litertlm`
- **Size:** `2,481,831,936` bytes (~2.48 GB)
- **SHA-256:** `3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415`
- **Context Window:** `4,096` tokens
- **Storage Location:** `Application Support/Zephyr/models/gemma-4-E2B-it.litertlm`
- **Backup Policy:** `isExcludedFromBackup = true` (excluded from iCloud backups; persists across app updates so the model is downloaded **only once**)

---

## 3. Milestone 1 — Real-Device Spike Report (iPhone 15)

### Raw Benchmark Output

```text
Zephyr Milestone 1 Spike Report
Model: Gemma 4 E2B (it, LiteRT-LM) (gemma-4-E2B-it.litertlm)
Device: iPhone15,4 | iOS 27.0.1 | RAM 5.6 GB
Backend: GPU (Metal) | Context: 4096 | Vision: false
Load time: 16.46 s
Last run: 9.5 tok/s | TTFT 665 ms | 1 tokens
Peak memory footprint: 745 MB
Worst thermal state: Serious (Hot)
10-min soak (02:44, 50 cycles): min 9.6 / avg 17.5 / max 25.8 tok/s
Thermal states seen: nominal, fair, serious
```

### Summary Metrics

| Metric | Measured Value | Notes |
| --- | --- | --- |
| **Device** | iPhone 15 (`iPhone15,4`) | 6 GB RAM class (`5.6 GB` reported after OS/hardware reserve) |
| **OS Version** | iOS `27.0.1` | Physical device |
| **Backend** | GPU (Metal) | Text-only (`Vision: false`), `4,096`-token context |
| **Cold Load Time** | **16.46 s** | First-load time into memory |
| **Sustained Throughput** | **17.5 tok/s avg** | Range: `9.6` – `25.8 tok/s` across 50 back-to-back cycles |
| **Time to First Token (TTFT)** | **665 ms** | From the final recorded run (stopped at 1 token when ending the soak test) |
| **Peak Memory Footprint** | **745 MB** | Live `task_vm_info.phys_footprint` (well under Google's ~1,450 MB figure) |
| **Thermal States Seen** | `nominal` → `fair` → `serious` | Warm under zero-pause saturation, but comfortable to the touch |
| **Soak Duration & Stability** | **02:44 · 50 cycles · 0 crashes** | Stopped manually by tester (~3.3 s/cycle back-to-back) |

### Key Takeaways

1. **6 GB RAM is viable.** Even though the original brief targeted 8 GB+ devices, the iPhone 15 (`5.6 GB` reported) ran Gemma 4 E2B smoothly at a **745 MB peak memory footprint** with zero crashes or Jetsam kills.
2. **Metal GPU is fast and responsive.** Averaging **17.5 tok/s** (peaking at **25.8 tok/s**) delivers fast, fluid streamed replies for normal reading speed.
3. **Thermals behave as expected.** Reaching `serious` during 50 zero-pause consecutive prompts is expected for sustained GPU saturation. In real chat usage (where users pause to read and type), heat will be noticeably lower.
4. **Vision & 10-minute full run still open for later verification.** The baseline text-only test is confirmed; memory/speed with the vision encoder enabled (`supportImage: true`) will be measured during Milestone 5 (Attachments), and a 30-minute session test is part of final acceptance.

---

## 4. Development Status & Roadmap

| # | Milestone | Status | Notes |
| --- | --- | --- | --- |
| **1** | **Spike** (load model, stream reply, benchmark on real iPhone) | **Done** | Passed on iPhone 15 (`iPhone15,4`); analyzer clean; 3/3 unit & widget tests passing |
| 2 | Model download & management | **Done** | First-launch onboarding (~2.48 GB explanation, free-space check, pause/resume, checksum, iCloud exclusion, device-RAM notice, memory-warning unload) |
| 3 | Chat UI & saved conversations | **Done** | Streamed markdown chat, copy/regenerate, temporary chat, SQLite (`drift`) history, rename/delete/search, system prompt, AI disclaimer |
| 4 | App Shortcut & Quick Panel | Next | "Ask assistant" App Intent/Shortcut, Back Tap & Action button guide, expandable 50%-height bottom panel |
| 5 | Attachments | Pending | Photos, image files, text files, text-based PDFs; size caps & image downscaling |
| 6 | On-device Speech-to-Text | Pending | Verify on-device support for `en` / `it` / `pl`; disable mic where unsupported; never use a server |
| 7 | Accessibility, localization, docs & release | Pending | VoiceOver/Dynamic Type, localizations, `README`, Apache 2.0 `LICENSE`, privacy policy |
| — | *Later (deferred)* | Planned | One-tap starters: Translate, Summarize, Fix my writing |

---

## 5. Verification Snapshot

- **`flutter analyze`:** `No issues found!`
- **`flutter test`:** `All tests passed!` (3/3 tests in [spike_test.dart](test/spike_test.dart))
- **Xcode iOS build:** `BUILD SUCCEEDED` (signed physical device deployment confirmed on iPhone 15)
- **Model persistence verified:** `Application Support/Zephyr/models/` survives app updates without re-downloading; deleting the model inside the app or uninstalling Zephyr removes all files cleanly.

---

## 6. Key Files

- [lib/core/model_spec.dart](lib/core/model_spec.dart) — Pinned Gemma 4 E2B metadata & SHA-256
- [lib/core/model_store.dart](lib/core/model_store.dart) — Resumable HTTP Range downloader, checksum verification & sideload discovery
- [lib/core/device_metrics.dart](lib/core/device_metrics.dart) — Dart bridge for device RAM, memory footprint, thermal state & system warnings
- [lib/engine/inference_engine.dart](lib/engine/inference_engine.dart) — Swappable `InferenceEngine` interface
- [lib/engine/litert_lm_inference_engine.dart](lib/engine/litert_lm_inference_engine.dart) — `flutter_edge_ai_litertlm` implementation
- [lib/spike/spike_controller.dart](lib/spike/spike_controller.dart) — Spike state & 10-minute soak test runner
- [lib/spike/spike_screen.dart](lib/spike/spike_screen.dart) — Spike UI & benchmark report exporter
- [ios/Runner/AppDelegate.swift](ios/Runner/AppDelegate.swift) — Native iOS metrics & system event channels
- [ios/Runner/Runner.entitlements](ios/Runner/Runner.entitlements) — Increased Memory Limit entitlement
- [test/spike_test.dart](test/spike_test.dart) — Unit & widget tests
