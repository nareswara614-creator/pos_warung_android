# POS Warung Android - Build APK

## Perbaikan untuk kegagalan HTTP 429 Maven Central

Jika Gradle gagal mengunduh dependensi dari `repo.maven.apache.org` dengan HTTP 429, itu adalah pembatasan permintaan dari repositori, bukan error Dart/Flutter pada kode aplikasi.

Konfigurasi Android sekarang menambahkan mirror Google untuk Maven Central sebelum `mavenCentral()` pada `android/settings.gradle` (plugin resolution) dan `android/build.gradle` (project dependencies). Maven Central tetap dipertahankan sebagai fallback.

## Build melalui GitHub Actions

1. Unggah seluruh isi folder proyek ke root repository GitHub (termasuk `.github`).
2. Commit ke branch `main` atau `master`.
3. Buka tab Actions dan jalankan workflow **Build Flutter APK**.
4. Unduh artifact `pos-warung-release-apk` jika workflow berhasil.

Jika masih gagal, periksa apakah log menyebut HTTP 429 dari mirror atau error lain. Error baru perlu ditangani berdasarkan log lengkapnya.
