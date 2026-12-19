# Catatan Pengembangan & Perbaikan Bug — WebAppRuntime (iOS)

Dokumen ini mencatat riwayat implementasi, keputusan teknis, serta perbaikan bug selama pengembangan **WebAppRuntime** (target iOS 17.0+, Apple ID Gratis via SideStore/AltStore, pengembangan dari Linux + GitHub Actions).

---

## Ringkasan Progres Fase 1

| Tahap | Commit | Ringkasan |
|---|---|---|
| **Milestone 1.1 — Bootstrap & CI/CD** | `c0c9c7f` | Struktur repositori, `project.yml` (XcodeGen), paket `RuntimeCore`, aplikasi SwiftUI minimal, workflow `test-core.yml` & `build-ios.yml`. |
| **Perbaikan CI/CD Linux** | `58f7bcc`, `82f466a` | Pin runner `test-core.yml` ke `ubuntu-24.04` dengan Swift `6.0` (mengatasi `ubuntu-latest` 26.04 tidak didukung `setup-swift@v2` dan 404 untuk Swift 5.9 di Ubuntu 24.04). |
| **Milestone 1.2 — RuntimeCore & Unit Test** | `92957aa` | Implementasi `WebAppManifest` (validasi & scope matcher), `LRUPool`, `DeepLinkParser`, `WappPackageParser`, `LogBuffer`, beserta unit test (`swift test` di Linux). |
| **Milestone 1.3 — Core Container & Isolasi** | `92957aa`, `ac98879` | `InstalledWebApp`, `RegistryStore` (`registry.json`), `WebAppSession` (`WKWebsiteDataStore(forIdentifier:)`), `LauncherView`, `AddWebAppSheet`, `WebAppContainerScreen`. |
| **Milestone 1.4 — LRU Pool, Switcher, Download, Deep Link** | `e7f8896` | `WebAppSessionPool` (LRU + snapshot + memory warning handler), `AppSwitcherView`, dukungan `WKDownloadDelegate`, dan deep link `myruntime://`. |
| **Milestone 1.5 — Debug Console, Settings, Signing Reminder** | `563eb4c` | `DebugConsoleView`, `SettingsView`, `SigningReminderService` (notifikasi lokal hari ke-5 & ke-6). |
| **Fitur Tambahan — Grup Profil Sesi (Google/SSO)** | `291d6fb` | Menambahkan `profileGroup` opsional agar beberapa web app dapat berbagi 1 `dataStoreUUID` untuk 1 akun Google/SSO yang sama, sementara aplikasi lain tetap terisolasi penuh. |
| **Evaluasi, Perbaikan Bug & Kelengkapan Fase 1** | `07a656b` | Perbaikan seluruh bug kritis/sedang hasil audit kode serta melengkapi impor `.wapp`, edit konfigurasi, banner unduhan, mode fullscreen, dan ekspor/impor cadangan `registry.json`. |

---

## Catatan Perbaikan Bug

### 1. CI/CD & Kompilasi
- **`setup-swift@v2` gagal di `ubuntu-latest` (`Version "26.04" of Ubuntu is not supported`)**
  - **Solusi:** Pin `runs-on` di `.github/workflows/test-core.yml` ke `ubuntu-24.04`.
- **`setup-swift@v2` mengembalikan HTTP 404 untuk Swift `5.9` di `ubuntu-24.04`**
  - **Solusi:** Ubah `swift-version` ke `"6.0"` (tetap mendukung `swift-tools-version: 5.9`).
- **Error kompilasi `WKWebsiteDataStore.remove(forIdentifier:)` tidak memakai `try`**
  - **Solusi:** Tambahkan `try? await WKWebsiteDataStore.remove(forIdentifier:)` di `App/Services/RegistryStore.swift`.
- **Peringatan concurrency Swift 6 pada delegate `WKNavigationDelegate` / `WKUIDelegate`**
  - **Solusi:** Hapus `nonisolated` yang tidak perlu pada method delegate `WebAppSession` karena WebKit memanggil delegate di `@MainActor`.

### 2. Runtime & Container (`App/`)
- **Pindah web app bisa tetap menampilkan `WKWebView` sebelumnya**
  - **Penyebab:** `WebViewRepresentable.updateUIView` kosong sehingga SwiftUI memakai ulang view lama.
  - **Solusi:** Tambahkan `.id(session.app.id)` pada `WebViewRepresentable` di `WebAppContainerScreen.swift`.
- **Skema `about:`, `blob:`, `data:`, `javascript:` dilempar ke `UIApplication.open`**
  - **Penyebab:** Filter skema sebelumnya hanya mengizinkan `http` dan `https`, sehingga iframe `about:blank` dan unduhan `blob:` gagal.
  - **Solusi:** Izinkan daftar `internalSchemes` (`http`, `https`, `about`, `blob`, `data`, `javascript`) tetap berjalan di dalam `WKWebView`.
- **URL terakhir (`lastVisitedURL`) sering tidak tersimpan pada SPA dan saat LRU eviction**
  - **Penyebab:** `didFinish` tidak terpanggil pada navigasi SPA (`pushState`), debounce awal membuang URL terakhir, dan `hibernate()` belum menyimpan URL aktif.
  - **Solusi:** Gunakan trailing debounce 1,5 detik pada KVO `webView.url`, serta panggil `persistCurrentURL()` sebelum *hibernation*, saat pindah aplikasi, dan saat masuk *background*.
- **Penolakan login Google (`disallowed_useragent`) & popup `target="_blank"` biasa**
  - **Solusi:** Set `applicationNameForUserAgent` dengan token Safari standar (`Version/17.0 Mobile/15E148 Safari/604.1` / desktop), dan bedakan popup OAuth (`WebAppManifest.isKnownAuthHost`) dari tautan `target="_blank"` biasa di luar scope (yang diarahkan ke `SFSafariViewController`).
- **Sesi & snapshot tertinggal saat web app dihapus**
  - **Solusi:** Panggil `pool.removeApp(app.id)` saat menghapus aplikasi dari `LauncherView` agar sesi aktif ditutup dan file snapshot ikut dihapus; `WKWebsiteDataStore` hanya dihapus bila tidak dipakai aplikasi lain dalam `profileGroup` yang sama.
- **Pengingat signing 7 hari tidak akurat setelah aplikasi dibuka ulang**
  - **Solusi:** Hitung jadwal notifikasi hari ke-5 dan ke-6 relatif terhadap `lastResetDate` (beserta deteksi otomatis tanggal instal ulang bundle SideStore).
- **Deep link `?path=` dengan query string ter-encode salah**
  - **Solusi:** Tambahkan `WebAppManifest.resolveURL(path:)` (teruji di `ManifestHelpersTests.swift`) untuk memisahkan `path`, `query`, dan `fragment` secara benar.

---

## Catatan Fitur Fase 1 yang Dilengkapi
- **Impor Paket `.wapp` / `.zip`:** Implementasi `ZipExtractor.swift` (menggunakan Apple `Compression` framework tanpa dependensi eksternal), `RegistryStore.importPackage(from:)`, `UTImportedTypeDeclarations` di `project.yml`, serta dukungan ikon `icon.png`.
- **Edit Konfigurasi & Mode Fullscreen:** `AddWebAppSheet` mendukung mode edit konfigurasi (nama, URL, scope, User-Agent, tampilan Standalone/Fullscreen); mode Fullscreen menyembunyikan toolbar dengan tombol mengambang.
- **Unduhan & Share Sheet:** Banner konfirmasi "Unduhan Selesai" dengan tombol **Bagikan** (`UIActivityViewController`) di `WebAppContainerScreen.swift`.
- **Cadangan Konfigurasi & Pengaturan Persisten:** Ekspor/impor `registry.json` (tanpa cookie), persistensi kapasitas LRU Pool (3–5) di `UserDefaults`, cache snapshot di memori, dan ekspor log `.txt` dari `DebugConsoleView`.

---

## Catatan Lingkungan Pengembangan Lokal (Linux)
- Toolchain **Swift 6.4.4** terpasang di partisi `/mnt/cekstate/.swiftly` (menggunakan `SWIFTLY_HOME_DIR=/mnt/cekstate/.swiftly` dan `TMPDIR=/mnt/cekstate/.tmp` agar tidak memenuhi partisi root `/`).
- Menjalankan unit test lokal:
  ```bash
  source /mnt/cekstate/.swiftly/env.sh
  cd Packages/RuntimeCore && swift test
  ```
- Status test terakhir: **21/21 tests passed** (`DeepLinkParserTests`, `LRUPoolTests`, `ManifestHelpersTests`, `ManifestValidationTests`, `RuntimeCoreTests`, `ScopeMatcherTests`).
