# Changelog — BSS Parking TimeMark

Semua pembaruan, perbaikan bug, dan penambahan fitur aplikasi **BSS Parking TimeMark** dicatat secara kronologis di dokumen ini.

## [2.0.147+2160] - 2026-12-01

### 🎯 Fitur
- Fitur Laporan Error (tombol SPV, tab Catat Kerjaan, section Detail Lokasi, polling alarm latar belakang, dan catatan Apa yang Baru) kini khusus aktif di cabang KC Manado dan disembunyikan untuk KC Bali serta HO Makassar.

### 🚀 Rilis
- Wajib update untuk semua cabang (arm64 dan arm32) lewat in-app updater.

---

## [2.0.146+2159] - 2026-12-01

### 🎯 Fitur
- SPV bisa langsung mengambil dan menyelesaikan tiket laporan error (dari banner alarm, detail lokasi Map, maupun layar Daily Task SPV) jika tidak ada teknisi yang tersedia.
- Daftar pekerjaan belum selesai yang tersinkron dari Daily Task pada form Handover & Laporan Pulang kini terkunci (switch dan daftar tugas tidak bisa diubah/dihapus; teknisi wajib mengisi alasan per tugas).

### 🐛 Perbaikan
- Peralihan tugas oleh SPV sekarang mencatat nama teknisi pemilik sebelumnya (bukan nama SPV) sebagai asal peralihan.
- Label peralihan tugas di semua laporan WA (Absen Pulang, laporan selesai per tugas, Briefing Pagi, Rekap SPV) serta kartu Daily Task diganti menjadi "pekerjaan belum selesai dari <nama teknisi sebelumnya>".

### 🚀 Rilis
- Wajib update untuk semua cabang (arm64 dan arm32).

---

## [2.0.145+2158] - 2026-11-28

### 🎯 Fitur
- SPV bisa membuat tugas Backup Server (Manado: Rutin, Maintenance, Tugas Khusus, Backup Server; HO dan Bali: Maintenance, Tugas Khusus, Backup Server). Lokasi diisi SPV, pekerjaan otomatis "Backup server, hapus foto, upload cloud & HDD".

### 🐛 Perbaikan
- Laporan tugas tidak lagi terkirim berkali-kali ke grup WhatsApp atau Telegram saat tombol ditekan lebih dari sekali.

### 🚀 Rilis
- Wajib update untuk semua cabang (arm64 dan arm32).

---

## [2.0.144+2157] - 2026-11-22

### 🎯 Fitur
- Status pemasangan update yang jelas: membuka pemasang Android, pemasangan belum selesai (Pasang lagi), file hilang (Unduh ulang).
- Admin bisa menghapus permanen rilis yang sudah ditarik atau diarsip.

### 🚀 Rilis
- Rilis bertahap: wajib update untuk cabang Manado dulu. Bali dan HO menyusul setelah testing.

---

## [2.0.143+2156] - 2026-11-22

### 🎯 Fitur
- APK update sekarang disimpan di Cloudflare R2, unduhan dari dalam aplikasi lebih cepat dan tidak memakan kuota Supabase.

### 🚀 Rilis
- Rilis bertahap: wajib update untuk cabang Manado dulu. Bali dan HO menyusul setelah testing.

---

## [2.0.142+2155] - 2026-11-22

### 🎯 Fitur
- Update otomatis di dalam aplikasi: cek versi baru, unduh, verifikasi SHA-256, lalu pasang. SPV publisher bisa unggah dan terbitkan rilis dari menu Rilis aplikasi, termasuk rilis bertahap per cabang.

### 🐛 Perbaikan
- Jam pulang di laporan WA dan data absensi tidak lagi terbawa dari shift sebelumnya (Shift 1 pulang 11:00, bukan 22:00).

---

## [2.0.141+2154] - 2026-11-13

### 🎯 Fitur
- Alarm tiket error tidak bisa dimatikan per HP lagi: bunyi ulang tiap 2 menit sampai ada teknisi yang menekan Kerjakan.
- Tap banner merah atau notifikasi error menampilkan pilihan Kerjakan atau Nanti sebelum tiket diambil.
- Web Lapor: panduan memasang Lapor Error di layar utama HP setelah login, dan status tiket kini "Dikerjakan oleh <teknisi>".

---

## [2.0.140+2153] - 2026-11-13

### 🛠️ Perbaikan Bug
- Banner merah dan notifikasi tiket error sekarang langsung membuka tiketnya (sebelumnya membuka peta / tidak ke mana-mana).
- Tombol Kerjakan pada tiket error di Daily sekarang mengambil tiket atas nama teknisi dulu, jadi tiket yang selesai tetap muncul di Daily teknisi dan web Lapor menampilkan "Selesai oleh <teknisi>".
- Tiket error tidak lagi tampil dobel di bagian Shift sebelumnya.

---

## [2.0.139+2152] - 2026-11-12

### 🛠️ Perbaikan Bug
- Maintenance: setelah "Simpan & Selesaikan Laporan" muncul lagi pilihan bagikan ke WhatsApp atau Telegram (hilang sejak redesign 2.0.135).
- Daily Task: tugas biasa bisa dibagikan ke WhatsApp atau Telegram; tiket error tetap langsung ke Telegram (2.0.138 sempat mengarahkan semua tugas ke Telegram).

### 🎯 Fitur
- Web `/lapor/`: admin bisa rekam atau pilih video sebagai lampiran laporan.

---

## [2.0.138+2151] - 2026-11-12

### 🎯 Highlight Utama
1. **Kirim Foto dan Video Sekaligus ke Telegram**:
   - Laporan selesai error sekarang kirim foto dan video sekaligus ke Telegram.
2. **Web Lapor Error & Riwayat Admin Lokasi**:
   - Admin lokasi bisa lapor error langsung dari web, tiketnya masuk ke daftar teknisi.
   - Riwayat di web `/lapor/` menampilkan status 'Selesai oleh <teknisi>'.
   - Tambah akun admin menampilkan kolom mana yang bermasalah secara spesifik (bukan sekadar 'Server bermasalah').

### 🛠️ Perbaikan Bug
- Jam ambil tiket error sekarang sesuai WITA.
- Teks laporan otomatis disalin, tinggal tempel kalau keterangan Telegram kosong.

---

## [2.0.137+2150] - 2026-11-11

### 🎯 Highlight Utama
1. **Alarm Lokasi Error & Push Notifikasi FCM**:
   - Ada lokasi error, layar langsung merah dan alarm bunyi sampai ditekan, walau aplikasi lagi ditutup.
2. **Detail Error di Map Maintenance**:
   - Detail error kelihatan langsung dari Map Maintenance.
3. **Pilihan Penugasan Tiket Error untuk SPV**:
   - SPV bisa pilih siapa yang selesaikan tiket error: semua teknisi, tunjuk langsung, atau ditangani sendiri.
4. **Perapihan Tampilan Map & Detail Lokasi**:
   - Tampilan Map dan detail lokasi lebih rapi.

### 💡 Catatan
- Alarm bunyi lewat notifikasi; izinkan notifikasi dan atur baterai PMApp ke Tanpa batasan.

### 🛠️ Perbaikan Bug
- Tiket error buatan SPV sekarang muncul di akun teknisi; ukuran dan posisi tombol dirapikan.

---

## [2.0.136+2149] - 2026-11-10

### 🎯 Highlight Utama (Tiket Error & Tipografi Figtree)
1. **Laporan Error dari Grup Telegram**:
   - Salin pesan admin langsung dari Telegram, tempel di Catat Kerjaan, dan sistem secara otomatis membedah Tanggal, Waktu, Lokasi, Kendala, Penyebab, dan Solusi Sementara.
2. **Radar Error Merah di Map Maintenance & Notifikasi Tim**:
   - Lokasi yang sedang mengalami kendala/error tampil dengan animasi radar merah menyala pada Map Maintenance. Notifikasi otomatis memberi tahu tim cabang adanya tiket baru.
3. **Laporan Balasan Otomatis Format Grup**:
   - Setelah perbaikan selesai, laporan balasan siap kirim ke grup Telegram/WhatsApp langsung dibuatkan otomatis sesuai standar format grup.
4. **Dukungan Penuh SPV**:
   - SPV dapat mencatat laporan error dan mengirimkan laporan selesai langsung dari antarmuka penugasan.
5. **Pencatatan Otomatis Google Sheet Cabang Manado**:
   - Tiket error cabang Manado tercatat otomatis dan tersinkronisasi ke tab sheet "Error" melalui Apps Script.
6. **Tipografi Baru (Figtree)**:
   - Seluruh aplikasi diperbarui menggunakan font keluarga Figtree (Regular, Medium, SemiBold, Bold, ExtraBold) untuk keterbacaan yang lebih bersih dan modern.

### 🛠️ Perbaikan Bug
- **Pencatatan Mandiri Teknisi**:
  - Teknisi kini dapat mencatat pekerjaan sendiri kembali tanpa gangguan error sinyal/izin pada edge function daily-tasks.

---

## [2.0.135+2148] - 2026-11-10

### 🎯 Highlight Utama (Redesign Tiket)
1. **Desain Baru Tiket di Seluruh Layar**:
   - Header band biru BSS khas tiket dengan aksen perforasi, tipografi tajam Plus Jakarta Sans, dan dark mode terkalibrasi token `TiketColors`.
2. **Identitas Aplikasi & Login Baru**:
   - Nama aplikasi resmi menjadi PMApp dengan tampilan login dan drawer yang telah distandardisasi ke arsitektur Tiket.
3. **Filter Dropdown Terpadu**:
   - Filter teknisi dan status tugas kini menggunakan pilihan modal dropdown terpadu (`TiketDropdownField` + dialog), menggantikan scroll horizontal lama.
4. **Kamera Lebih Lega & Ergonomis**:
   - Tata letak kamera lebih bersih dengan rasio foto terpusat pada kontrol kanan atas.
5. **Responsivitas & Aksesibilitas**:
   - Tampilan rapi tanpa overflow pada layar kecil 360 dp maupun pembesaran font `textScaler: 1.3`.

---

## [2.0.134+2147] - 2026-11-08

### 🎯 Highlight Utama
1. **Format Absen Pulang Lebih Rapi**:
   - Format absen pulang rapi, pekerjaan belum selesai bernomor dan wajib ada alasan pada baris terpisah. Tag pos lokasi tidak lagi tertukar dengan alasan.
2. **Tandai Temuan Sudah Diperbaiki dari Map**:
   - Tandai temuan sudah diperbaiki langsung dari Map Maintenance lengkap dengan foto bukti, catatan tindakan, dan tombol kirim ringkasan perbaikan ke WhatsApp.
3. **Tampilan Detail Lokasi Baru**:
   - Tampilan Detail Lokasi baru dengan bar Progres Maintenance, ringkasan Total/Sesuai/Temuan, dan kartu temuan yang jelas.
4. **Hasil Verifikasi AI Lebih Andal**:
   - Hasil AI tidak lagi menampilkan teks mentah atau JSON terpotong, otomatis coba model cadangan dengan alokasi token lebih lega.
5. **Foto Bukti Hemat Kuota & Tanpa Duplikasi**:
   - Foto bukti dikompres otomatis (maksimal 1280px) dan tidak lagi ter-upload dobel saat sinkronisasi ulang.

### 🔒 Keamanan & Server
- Proxy AI server kembali memaksa format JSON (`response_format: json_object`) dan menyalurkan opsi `reasoning_effort`.
- Retensi storage otomatis harian: foto tugas/maintenance disimpan 7 hari, perbaikan temuan 30 hari, dan foto sementara tak terpakai 2 hari.

---

## [2.0.133+2146] - 2026-11-07

### 🎯 Highlight Utama
1. **AI Cek Foto Lebih Akurat**:
   - Temuan palsu pada foto maintenance dan absensi dikurangi secara signifikan.
2. **Login Server dan Akun Offline Aman**:
   - Login sekarang dicek langsung oleh server. Akun offline hanya untuk yang pernah login online di HP ini.
   - *Catatan:* Setelah update, login online sekali dulu supaya login offline bisa dipakai.
3. **Absen Anti Lokasi Palsu dan GPS Lock**:
   - Absen dikunci jika GPS belum mengunci lokasi akurat atau terdeteksi lokasi palsu.
4. **Foto Absen Tidak Masuk Galeri**:
   - Foto bukti absensi tidak lagi tersimpan ke galeri perangkat.
5. **Perbaikan Waktu dan Label Shift Malam**:
   - Pulang telat lintas tengah malam dan label telat shift malam sudah dihitung dengan benar.
6. **Optimasi Tampilan dan Tema Gelap**:
   - Tampilan lebih rapi di HP layar kecil dan peta maintenance ikut tema gelap HP.

### 🔒 Keamanan
- Token sesi HMAC-SHA256 (`x-app-session`) dengan hashing password server PBKDF2-SHA256.
- Endpoint proxy AI dilindungi limit ukuran payload 8MB dan model allowlist.
- Mutasi daily task SPV dikelola server Edge Function dengan validasi role SPV.

---

## [2.0.132+2145] - 2026-11-05

### 🎯 Highlight Utama
1. **Map Maintenance Semua Cabang**:
   - Lihat lokasi mana yang bermasalah, sekarang untuk Manado, Bali, dan HO.
   - SPV bisa isi alamat lokasi, titik di peta otomatis mengikuti alamat.
2. **Analisa Ulang Foto dengan AI**:
   - Foto bisa dianalisa ulang saat koneksi gagal, tanpa perlu foto ulang.
3. **Ganti Shift Saat Absen**:
   - Teknisi bisa ganti shift kalau salah pilih saat absen.
4. **Halaman Daily Task SPV Lebih Ringkas**:
   - Tombol "Buat Tugas" kini berada di kanan bawah.

### 🔒 Keamanan
- Bypass QA SPV dan password hardcoded akun SPV dihapus dari APK dan web. SPV login lewat server seperti akun lain.

### ⚡ Performa
- Polling tugas teknisi dibatasi di sisi server.
- Upload foto bukti berjalan paralel.

---

## [2.0.131+2144] - 2026-11-04

### 🎯 Highlight Utama
1. **Perbaikan Shift Kustom Teknisi**:
   - Pilihan shift kustom (seperti `Jaga Pagi (14:00 - 18:00)`) tidak lagi tertimpa shift otomatis saat menekan shutter Masuk atau Pulang.
   - Jam kepulangan shift kustom dihitung otomatis dari jam akhir shift, dan dialog konfirmasi shift kini lebih jelas.
2. **Penyempurnaan Halaman Daily Task SPV**:
   - Kartu tugas SPV tampil lebih ringkas dan padat. Tombol "Buat Tugas" kini berada di header atas menggantikan Floating Action Button (FAB).
3. **Filter Map Maintenance Dropdown Wilayah & Status**:
   - Pemilihan wilayah pada peta maintenance kini memakai dropdown ringkas di bar atas.
   - Filter status cepat untuk menampilkan titik lokasi POS yang belum dikerjakan.

---

## [2.0.130+2143] - 2026-11-04

### 🎯 Highlight Utama
1. **Redesign Halaman Daily Task Team PMA**:
   - Tampilan utama bebas tab: header ringkas dengan progres ring tim, filter status (Semua, Belum, Selesai), dan filter teknisi langsung di layar utama.
   - Form pembuatan tugas berpindah ke lembar bawah (modal bottom sheet) yang dibuka lewat tombol Buat Tugas, lengkap dengan pilihan kategori Rutin, Maintenance, dan Tugas Khusus dalam satu baris rapi.
   - Kartu tugas dilengkapi aksen status di sisi kiri, posisi pill status rata dengan menu tiga titik (kebab), serta warna dan kontras yang disesuaikan untuk tema gelap.
2. **Layar Apa yang Baru dengan Bagian Map Maintenance**:
   - Menambahkan ringkasan Map Maintenance pada layar Apa yang Baru untuk memudahkan teknisi KC Manado memantau lokasi POS yang sudah dan belum maintenance.
3. **Verifikasi & Build**:
   - `flutter analyze`: 0 issues found.
   - `flutter test`: 546 test LULUS, 3 skipped.
   - APK rilis split-per-abi ARM64 dan ARM32 serta deploy web produksi ke Vercel.

---

## [2.0.129+2142] — 2026-11-04

### 🎯 Highlight Utama
1. **Kartu Tugas SPV Dirapikan (Redesign Concept A)**:
   - `SpvTaskCard`: kode lokasi pos jadi jangkar di depan judul, avatar inisial dihapus, ukuran huruf minimum 12sp, dan aksen oranye hanya dipakai untuk tombol Alihkan.
   - Tombol hapus tugas (ikon tempat sampah) tetap ada dengan area sentuh minimum 44x44.
   - Screenshot bukti: `docs/screenshots/spv_task_card_redesign_light.png` & `..._dark.png`.
2. **Verifikasi & Build**:
   - `flutter analyze`: 0 issues found.
   - `flutter test`: 537 test LULUS, 3 skipped.
   - APK rilis split-per-abi: `app-arm64-v8a-release.apk` (24,7 MB, versionCode 4142) dan `app-armeabi-v7a-release.apk` (22,8 MB, versionCode 3142), build 165 detik.
   - Web produksi di-deploy ke Vercel (`https://bssparking-pma.vercel.app`).

---

## [2.0.128+2141] — 2026-11-04

### 🎯 Highlight Utama
1. **Share Tugas Pagi SPV Menampilkan Lokasi**:
   - `DailyTaskService.formatMorningDispatchReport`: tiap baris tugas sekarang ditulis `<judul> - <lokasi>` (posTag, fallback posName), contoh `1. Pemasangan lampu pos - PKM`.
   - Lokasi tidak dobel kalau judulnya sudah menyebut pos yang sama; tag `(bersama ...)` / `(lanjutan ...)` tetap di belakang lokasi.
   - Tugas tanpa lokasi tampil seperti biasa. `formatSpvTeamRecap` dan `formatFinalDailyReport` tidak berubah.
2. **Verifikasi & Build**:
   - `flutter analyze`: 0 issues found.
   - `flutter test`: 527 test LULUS, 3 skipped.
   - APK rilis ARM64-only: `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` (24,7 MB, versionCode 4141, build 161 detik).

---

## [2.0.127+2140] — 2026-11-04

### 🎯 Highlight Utama
1. **Shift Absensi Tidak Lagi Basi (Anti Terlambat Palsu)**:
   - `AbsensiSetupService.shouldResetShift` / `resetStaleShift`: shift tersimpan otomatis balik ke deteksi jam sekarang kalau tidak ada sesi Masuk aktif 16 jam terakhir dan teknisi tidak memilih shift manual 4 jam terakhir.
   - Sesi Masuk yang masih berjalan tidak disentuh, jadi alur Pulang tetap memakai shift yang sama seperti saat Masuk.
2. **Konfirmasi 'Cek Shift Dulu' Sebelum Foto Masuk**:
   - `isLikelyWrongShift` (jendela `lateMin > 120 && < 1080`) memunculkan dialog kalau jam mulai shift terpilih sudah lewat lebih dari 2 jam.
   - Teknisi bisa pilih Batal, Ganti ke shift hasil deteksi jam sekarang, atau Tetap pakai shift lama. Datang lebih awal tidak pernah kena dialog, dan mode QA / Demo bypass dilewati.
3. **Verifikasi & Build**:
   - `flutter analyze`: 0 issues found.
   - `flutter test`: 526 test LULUS, 3 skipped.
   - APK rilis ARM64-only: `build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` (24,7 MB, versionCode 4140, build 175 detik).

---

## [2.0.77+85] — 2026-10-09

### 🎯 Highlight Utama
1. **Pemisahan Total Lokasi Multi-Cabang (KC Manado vs KC Bali - Zero Leaks)**:
   - `LocationService`: `availablePosList` kini menyaring lokasi secara ketat berdasarkan `BranchService.currentBranch`. Lokasi KC Manado (PBM, PKM, dll.) tidak lagi bercampur atau bertumpuk dengan lokasi KC Bali (PBKD, PCD, PKRD, dll.).
   - Persistensi POS aktif terisolasi per cabang (`active_pos_id_bali` vs `active_pos_id_manado`).
   - Modal pemilih lokasi (`LocationPickerModal`), manajemen lokasi (`LocationManagementScreen`), SPV Task Dispatcher, dan pencarian otomatis berbasis GPS/nama kini 100% memprioritaskan cabang aktif.
2. **Perbaikan Validasi AI Vision di PWA / Web Browser / iPhone**:
   - `ImageWatermarkProcessor.generateAiVisionBase64`: Menggunakan pure-Dart decoding & resizing via `package:image` di Web/PWA untuk menghindari keterbatasan `dart:ui` `Image.toByteData` dan web worker `compute()`.
   - Menghasilkan payload JPEG Base64 ultra-ringan (~25KB) dengan pemotongan aspek rasio 3:4 yang presisi dan cepat.
   - Menyediakan fallback aman ke raw image bytes jika ada format tidak standar sehingga `imageBase64` tidak pernah bernilai null.
3. **Perbaikan Viewfinder Kamera di PWA / Web (Anti-Zoom & Rasio 3:4 Standar)**:
   - Menghilangkan nesting ganda `FittedBox.cover` dan kalkulasi terbalik aspect ratio pada `CameraPreview` di Web.
   - Di Web, viewfinder kamera kini menggunakan `_cameraController!.buildPreview()` langsung yang mengisi container 3:4 dengan CSS `object-fit: cover` terpusat tanpa distorsi atau efek zoom berlebihan.
4. **Verifikasi & Deployment**:
   - `flutter analyze`: 0 issues found.
   - `flutter test`: 242 dari 242 test LULUS (100% green).
   - Flutter Web Release dideploy ke server PocketBase Proxmox (`pb_public`) di `https://bssparking.trakingduit.my.id`.
   - APK v2.0.77+85 (ARM64 & ARM32) telah dikirimkan ke Telegram bot.

---

## [2.0.76+84] — 2026-10-09

### 🎯 Highlight Utama
1. **Universal Web & PWA Cross-Platform Engine (iOS Safari & Android)**:
   - **Cross-Platform Visual Rendering (`AppFileImage`)**: Menghilangkan dependensi hardcoded `Image.file(File(...))` di seluruh layar (kamera HUD, modal verifikasi SOP, galeri, arsip absensi, checklist pemeliharaan, template). Web browser otomatis merender via memory/blob/network image, sementara Android tetap native `Image.file`.
   - **Pencegahan Crash Runtime Browser (`kIsWeb` Guards)**: Memagari seluruh modul native (`NotificationService`, `PhotoCleanupService`, `SecureTimeService`, `StorageService`, `WhatsAppReportService`, `ImageWatermarkProcessor`, `DailyTaskService`) dari pemanggilan `dart:io` dan plugin non-web.
   - **RFC-1123 HTTP Date Parser**: Menyediakan parser tanggal fallback untuk sinkronisasi waktu anti-manipulasi di web tanpa dependensi `dart:io` `HttpDate`.
   - **Kamera Web Fallback**: Penanganan toleran hardware flash browser agar inisialisasi viewfinder kamera di Safari/Chrome Web tidak crash.
2. **Kualitas & Distribusi**:
   - `flutter analyze`: 0 issues found (bersih total).
   - `flutter test`: 232 dari 232 test LULUS (100% green).
   - `flutter build web --release`: Sukses terkompilasi ke `build/web/`.
   - Split APK v2.0.76+84 (32-bit & 64-bit) terkirim ke Telegram bot.

---

## [2.0.75+83] — 2026-10-09

### 🎯 Highlight Utama
1. **Multi-Branch Universal Architecture (Single APK KC Manado & KC Bali)**:
   - **Centralized `BranchService`**: Mengatur cabang aktif (`AppBranch.manado`, `AppBranch.bali`), sinkronisasi lokal via `StorageService`, serta data isolasi per cabang untuk teknisi, jadwal shift, dan pos lokasi.
   - **Pill Selector Cabang di `LoginScreen`**: Tambahan pill interaktif `[ 📍 KC Manado ]` dan `[ 📍 KC Bali ]` yang langsung merespons dan mengganti konfigurasi cabang saat dipilih.
   - **Auto-Lock Branch on Login**: Kredensial akun Bali maupun Manado (online via PocketBase atau offline fallback) secara otomatis mendeteksi dan mengunci cabang aktif ke profil pengguna yang login.
2. **Data Operasional KC Bali**:
   - **Akun SPV**: I Putu Indra Yohana (`indra@pma.com` / `spvbali`).
   - **5 Akun Teknisi Bali** (default pass: `teknisi123`):
     - Putu Hyan Parta Wijaya (`parta@pma.com`)
     - Alif Candra Triantoro (`toro@pma.com`)
     - I Putu Gede Suardana Putra (`suardana@pma.com`)
     - Aditya Caesar Bagaskara (`dika@pma.com`)
     - Anak Agung Gede Agung Yustikawangsa (`cokagung@pma.com`)
   - **15 Pos Pengelolaan Bali**: `PBKD, PCD, PKRD, PAS, PSD, PGA, TBB, TBG, KIH, BMS, BMK, SPD, GYS, PBB, RSPM` di-seed otomatis ke `LocationService`.
   - **6 Jadwal Shift Bali**: `Shift 1 (06.00-14.00)`, `Shift 2 (14.00-22.00)`, `Shift 3 (22.00-06.00)`, `Shift 4 (08.30-16.30)`, `Shift 2.2 (18.00-22.00)`, `Shift 4.1 (08.00-12.00)`.
   - **Header Rekap Tim SPV Dinamis**:
     - KC Bali: `REKAP DAILY TEAM PMA KC BALI\nSPV : Indra Yohana`.
     - KC Manado: `REKAP DAILY TEAM PMA KC BSG\nSPV : FARHAN LAKORO`.
   - **Watermark Kamera**: Tetap konsisten berlabel **"Absensi"** sesuai standar operasional.
3. **Kualitas & Verifikasi**:
   - `flutter analyze`: 0 issues found (clean).
   - `flutter test`: Seluruh test suite (228+ unit & widget tests) passed (100% green).

---

## [2.0.74+82] — 2026-10-09

### 🎯 Highlight Utama
1. **Fix Tuntas WhatsApp Direct Media Sharing (Zero-Drop Media)**:
   - **Eliminasi Gangguan ClipData**: Menghapus `ClipData` manual dari `MainActivity.kt` yang sebelumnya meracuni Intent `ACTION_SEND` WhatsApp sehingga dianggap sebagai paste teks dan membuang attachment media di `EXTRA_STREAM`.
   - **Hapus Prefix Flags Rawan Exception**: Menghilangkan `FLAG_GRANT_PREFIX_URI_PERMISSION` yang memicu `SecurityException` pada `FileProvider` di sejumlah versi Android.
   - **Native Permission Grant**: Menggunakan `grantUriPermission` murni untuk `com.whatsapp` dan `com.whatsapp.w4b` dengan `FLAG_GRANT_READ_URI_PERMISSION`.
   - **MIME Type Spesifik & Tepat**:
     - Foto: `image/*` untuk 1 maupun multiple foto.
     - Video: `video/mp4` (atau `video/*`) untuk video dokumentasi.
2. **Pencegahan Fallback Teks-Only di `ShareHelper`**:
   - Jika berkas media foto/video valid ada, dilarang keras melakukan fallback ke URI `whatsapp://send?text=...` (karena skema URL selalu melucuti lampiran media). Fallback dialihkan ke `SharePlus` dengan file attachments.
3. **Pembersihan Total Teks Catatan**:
   - Menghapus penambahan teks `[X Video tersimpan di perangkat lokal]` pada `DailyTaskService.completeTask` sehingga catatan teknisi murni dan bersih.
4. **Build & Distribusi**:
   - Kompilasi Split APK: 32-bit (`armeabi-v7a`) dan 64-bit (`arm64-v8a`).

---

## [2.0.73+81] — 2026-10-09

### 🎯 Highlight Utama
1. **Fix WhatsApp Media Sharing (Foto & Video Terlampir Sempurna)**:
   - Memperbaiki `MainActivity.kt` dengan `ClipData.newUri(contentResolver, ...)` yang membawa MIME type autentik dari `FileProvider` (`image/jpeg`, `image/*`, `video/mp4`, `video/*`).
   - Mendaftarkan izin baca berkas secara otomatis ke seluruh target varian WhatsApp (`com.whatsapp` dan `com.whatsapp.w4b`) menggunakan `grantUriPermission` dan flag `FLAG_GRANT_PREFIX_URI_PERMISSION`.
   - Mengatasi batasan arsitektur Android WhatsApp di mana intent gallery tidak dapat menerima berkas gabungan foto dan video sekaligus:
     - Menyediakan dialog aksi terpisah di `CustomTaskExecutionScreen` jika tugas memiliki foto dan video: **"Kirim Foto (X)"** dan **"Kirim Video (Y)"**.
     - Dialog tetap terbuka saat teknisi membagikan media pertama, sehingga teknisi dapat kembali dan langsung mengirim media kedua ke grup WhatsApp yang sama tanpa kendala.
2. **Pembersihan Teks Laporan & Catatan**:
   - Teks laporan yang dikirim ke WhatsApp murni 100% catatan teknisi tanpa injeksi `[1 video tersimpan di perangkat lokal]`.
3. **Kualitas & Verifikasi**:
   - `flutter analyze`: 0 issues found (clean).
   - `flutter test`: 222 / 222 tests passed (100% green).
   - Split APK arm64-v8a dikompilasi dan dikirim ke Telegram user.

---

## [2.0.72+80] — 2026-10-09

### 🎯 Highlight Utama
1. **Multi-Media Simultaneous Sharing (Foto + Video ke WhatsApp)**:
   - Memperbaiki `MainActivity.kt` agar seluruh berkas bukti (gabungan foto dan video) dikirim secara simultan dalam `ACTION_SEND_MULTIPLE` dengan MIME type `*/*` (atau `image/*`/`video/*` jika homogen), lengkap dengan `grantUriPermission` dan `ClipData` untuk seluruh URI.
   - Video kini tidak lagi terabaikan saat ada foto dokumentasi.
2. **Pembersihan Teks Laporan WhatsApp**:
   - Menghapus auto-injeksi teks `[X Video tersimpan di perangkat lokal]` pada dialog pelaporan WhatsApp di `CustomTaskExecutionScreen` agar pesan yang dikirimkan murni sesuai catatan asli teknisi.
3. **Kualitas & Verifikasi**:
   - `flutter analyze`: 0 issues found (clean).
   - `flutter test`: 222 / 222 tests passed (100% green).

---

## [2.0.71+79] — 2026-10-09

### 🎯 Highlight Utama
1. **Fix Lampiran Foto Dokumentasi & Video ke WhatsApp (`MainActivity.kt`)**:
   - Memperbaiki bug di mana saat teknisi membagikan laporan tugas daily ke WhatsApp, hanya teks yang muncul dan foto/video tidak terlampir.
   - Menambahkan izin baca URI secara eksplisit via `grantUriPermission(packageName, uri, ...)` dan mendaftarkan berkas ke `ClipData` Android agar WhatsApp tidak menolak izin akses (`SecurityException`).
   - Memisahkan MIME type media secara spesifik (`image/*` untuk foto dan `video/mp4` untuk video) guna mencegah penolakan intent (`ActivityNotFoundException`) saat sharing ke WhatsApp.
2. **Kualitas & Verifikasi**:
   - `flutter analyze`: 0 issues found (clean).
   - `flutter test`: 222 / 222 tests passed (100% green).
   - Android Kotlin native build verified.

---

## [2.0.70+78] — 2026-10-07

### 🎯 Highlight Utama
1. **Adaptive Light & Dark Mode `SpvTaskDispatcherScreen`**:
   - Seluruh elemen antarmuka Penugasan & Pantau Status Tim (Scaffold, AppBar, Form Tugaskan Teknisi, Quick Status Segment, Active Filter Banner, Task Cards, dan Bottom Sheet Kontrol Tim) kini sepenuhnya adaptif dan menghormati tema aktif sistem/user (`ThemeService.isDarkMode(context)`).
   - Memperbaiki bug di mana tampilan tetap gelap gulita (hardcoded `#0B1120` & `#111827`) saat aplikasi berada dalam Light Mode.
2. **Kualitas & Verifikasi**:
   - `flutter analyze`: 0 issues found (clean).
   - `flutter test`: 100% test suite passing.

---

## [2.0.69+77] — 2026-10-06

### 🎯 Highlight Utama
1. **Redesign Status Tim (Konsep B Mobile-First & Task-Focused)**:
   - Header atas dibuat ultra-compact (< 50px) dengan tanggal aktif (`📅 Hari Ini`), mini progress pill (`⚡ X/Y Selesai`), dan tombol akses cepat **🎛️ Kontrol Tim**.
   - Layar utama fokus pada feed pekerjaan dengan Quick Status Filter 3-segment: `Selesai (X)`, `Belum Mulai (Y)`, dan `Semua (Z)`.
   - Filter nama teknisi dipindahkan ke dalam bottom sheet **"Kontrol & Rekap Tim"** bersama statistik lengkap, progress bar, pemilihan tanggal, dan tombol salin WhatsApp.
   - Desain task card dibuat ringkas (*compact high-scan grid*) dengan avatar inisial teknisi (`RL`, `AS`, `RS`, `JM`), badge status (`✓ Selesai · WITA` / `◷ Belum Mulai`), judul tugas coret (*strikethrough*), tag lokasi 📍, dan expandable catatan teknisi.
2. **Root QA Bypass Mode (Khusus Testing SPV Farhan Lakoro)**:
   - Fitur rahasia (Opsi B) untuk SPV Farhan agar leluasa menguji semua fitur aplikasi:
     - **AI Absensi Auto-Ijo**: Hasil verifikasi AI langsung lolos (status SESUAI SOP) tanpa perlu seragam lengkap saat testing.
     - **Bypass Shift 8 Jam**: Bebas berganti antara status Masuk dan Pulang kapan saja tanpa dibatasi durasi kerja minimum 8 jam / 4 jam.
   - **Cara Aktivasi (Secret Gesture)**:
     - Tap 5x cepat di area atas kosong layar kamera, **ATAU**
     - Tahan (Long Press) 2 detik pada badge status absensi di layar kamera.
   - Gating keamanan ketat: Hanya aktif jika login sebagai SPV / Farhan Lakoro. Teknisi lain tetap 100% mengikuti aturan SOP normal.
3. **Kualitas & Verifikasi**:
   - `flutter analyze`: 0 issues found (clean).
   - `flutter test`: 222 / 222 tests passed (100% green).
   - APK release build ARM64 terkirim langsung ke bot Telegram.

---

## [2.0.65+73] — 2026-10-05

### 🎯 Highlight Utama
1. **Gating Bagikan Laporan Maintenance**: Modal & kartu tombol bagikan WA/Telegram hanya muncul jika seluruh foto checkpoint telah lengkap 100%.
2. **Pure Caption Pelaporan Tugas Daily**: Format pesan tugas selesai diperbarui menjadi pure caption (tanpa prefiks 'Dokumentasi:' & tanpa 'Notes:').
3. **Perbaikan Bug Strikethrough Tugas Selesai**: Tugas yang telah selesai kini langsung tercoret (*line-through*) dengan kontras jelas di semua layar (Teknisi Daily Tasks, Daily Task Card, dan SPV Task Dispatcher) serta auto-sync seketika ke cache storage lokal.
4. **Pembaruan Branding Footer**: Memperbarui teks info login menjadi `PMA app made by ❤️ annnpii`.
5. **Sinkronisasi Callback Maintenance Setup**: Menyambungkan callback `onChecklistFinished` dari dialog setup maintenance ke layar tugas harian agar status tugas dan tampilan auto-reload saat kembali.

---

## [2.0.64+72] — 2026-10-05

### 🎯 Highlight Utama
Perbaikan bug hilangnya/resetnya progress pengerjaan maintenance saat teknisi keluar dan kembali melanjutkan pengerjaan via tombol **"Kerjakan"** di Daily Tasks. Kini aplikasi otomatis mendeteksi progress berjalan dan langsung melanjutkan (*seamless auto-resume*) ke checklist tanpa mereset foto yang sudah terverifikasi sebelumnya.

---

### 🚀 Fitur & Perbaikan Detail
1. **Intelligent Auto-Resume Pengerjaan Maintenance (`DailyTaskService` & `TeknisiDailyTasksScreen`)**:
   - Menambahkan deteksi cerdas `DailyTaskService.getOngoingMaintenance(task)` yang memetakan tugas aktif teknisi ke draft pengerjaan yang belum selesai.
   - Tombol **"Kerjakan"** di kartu tugas otomatis beralih menjadi **"Lanjutkan"** jika ada foto yang sudah diverifikasi, lengkap dengan indikator progress bar dan badge *"Proses (X/Y)"*.
   - Saat ditekan, sistem langsung mengarahkan teknisi ke `MaintenanceChecklistScreen` dengan seluruh foto terverifikasi tetap utuh tanpa membuka setup dialog ulang.
2. **Keterhubungan Data Task & Submission (`MaintenanceSubmission`)**:
   - Penambahan field `taskId` dan metode `copyWith` pada `MaintenanceSubmission` untuk menyimpan asosiasi ID tugas PocketBase.
   - Saat checklist selesai 100%, sistem otomatis memanggil `DailyTaskService.completeTask(...)` di background untuk menandai status tugas selesai lengkap dengan foto bukti dan jam selesai.
3. **Kualitas & Verifikasi**:
   - 194/194 unit & widget tests lulus (100% green).
   - `flutter analyze`: 0 issues (clean).

---

## [2.0.63+71] — 2026-10-05

### 🎯 Highlight Utama
Perbaikan kontras status manless pada Dark Mode agar terbaca jelas (high-contrast amber badge & white text) serta pemulihan Google AI Studio API Key (`gemini-3.1-flash-lite`) untuk verifikasi checklist SOP visual otomatis di lapangan.

---

### 🚀 Fitur & Perbaikan Detail
1. **Dark Mode Status & Checklist Point Contrast (`MaintenanceChecklistScreen` & `TemplateListScreen`)**:
   - Status badge kuning (amber) menggunakan kontras tinggi `#FDE68A` dengan container transparan gelap `#78350F` (alpha 0.35) dan border `#D97706`.
   - Catatan temuan teknisi (`alasan`) kini berwarna putih terang `#F1F5F9` di dark mode (tidak lagi hitam pekat).
   - Seluruh background modal sheet, checklist checkpoint panduan, filter chip unit/status, dan kartu template SOP tersinkronisasi penuh dengan dark surface.
2. **Restorasi Google AI Studio Key (`AiVisionConfig`)**:
   - Menghubungkan kembali token resmi Google AI Studio Free Tier yang teruji aktif dengan model `gemini-3.1-flash-lite` via endpoint Google Cloud AI.
   - Mengatasi kendala gagal koneksi server AI pada perangkat Android di lapangan.
3. **Kualitas & Verifikasi**:
   - 189/189 unit & widget tests lulus (100% green).
   - `flutter analyze`: 0 issues (clean).

---

## [2.0.62+70] — 2026-10-05

### 🎯 Highlight Utama
Perbaikan kritis bug spam notifikasi pada modul Daily Task saat keluar-masuk aplikasi atau men-skrol status bar Android. Mengimplementasikan deduplikasi signature tugas pending, flag `onlyAlertOnce: true`, channel notifikasi Android mandiri (`bss_daily_tasks_channel`), serta throttling lifecycle kamera.

---

### 🚀 Fitur & Perbaikan Detail
1. **Deduplikasi Signature Pending Task (`NotificationService`)**:
   - Menghitung hash signature dari jumlah dan ID tugas pending. Jika daftar tugas tidak berubah, notifikasi diabaikan secara otomatis.
2. **Flag `onlyAlertOnce: true`**:
   - Mencegah Android memutar suara/getar ulang saat notifikasi di-refresh di background.
3. **Channel Notifikasi Android Terpisah (`bss_daily_tasks_channel`)**:
   - Memisahkan notifikasi tugas harian dari alarm shift (`Importance.max`), menggunakan prioritas standar tanpa getaran yang mengganggu.
4. **Lifecycle Resumed Throttle (`CameraCaptureScreen`)**:
   - Cooldown 4 detik pada pembaruan badge daily task untuk mencegah spam saat gestur buka-tutup notification shade.
5. **Kualitas & Verifikasi**:
   - 189/189 unit & widget test lulus (100% green).
   - `flutter analyze` 0 issues.

---

## [2.0.61+69] — 2026-10-04

### 🎯 Highlight Utama
Integrasi otomatis seluruh daftar pekerjaan Daily Task yang telah selesai maupun pending langsung ke dalam Laporan Pulang (`DailyPulangBottomSheet`). Mengeliminasi tombol sticky bar makro terpisah untuk mencegah pengiriman pesan ganda (spam) ke grup WhatsApp operasional. Teknisi cukup mengirim 1 kali Laporan Pulang lengkap beserta foto kepulangan.

---

### 🚀 Fitur & Perbaikan Detail
1. **Integrasi Daily Task ke Laporan Pulang (`DailyPulangBottomSheet`)**:
   - Menghapus sticky bar terpisah di layar daily task dan mengalirkan tugas selesai/pending langsung ke Laporan Pulang saat absen kepulangan teknisi.
   - Tombol interaktif "⚡ Sinkron Daily Task" di form Laporan Pulang untuk auto-fill 1-tap.
   - Format bernomor rapi dengan catatan teknisi di bawah setiap tugas tanpa kata "Catatan:".
2. **Pembaruan WhatsApp Formatter**:
   - `formatAutoNumberedList` di `WhatsAppReportService` menjaga baris catatan penjelasan di bawah setiap tugas bernomor tanpa penomoran ekstra.
3. **Kualitas & Verifikasi**:
   - 188/188 unit & widget test lulus (100% PASS).
   - `flutter analyze` 0 issues (100% Clean).

---

## [2.0.60+68] — 2026-10-04

### 🎯 Highlight Utama
Implementasi arsitektur pelaporan dua lapis (Micro Report per-task & Macro Report harian gabungan) khusus modul Daily Task dengan pengiriman langsung ke WhatsApp tanpa duplikasi foto, hard-gate validasi wajib foto dokumentasi + catatan teknisi, realtime pending badge di Sidebar Drawer dan Top Bar, serta Android Local Notification otomatis.

---

### 🚀 Fitur & Perbaikan Detail
1. **Hard-Gate Validasi & Micro Report Per-Task Direct WhatsApp**:
   - Teknisi wajib mengambil minimal 1 foto dokumentasi dan mengisi catatan sebelum tombol "Selesaikan Tugas" aktif.
   - Micro report langsung memanggil WhatsApp dengan foto dan caption ringkas.
2. **Realtime Badge & Notifikasi Lokal Android**:
   - Pending count badge live di top bar kamera dan menu sidebar drawer (`DailyTaskService.pendingCountNotifier`).
   - Android Local Notification (`notificationIdDailyTasks`) dengan style `BigTextStyleInformation` memuat rincian tugas pending hari ini.
3. **Kualitas & Verifikasi**:
   - 187/187 unit & widget test lulus.
   - Kompilasi split APK (arm64-v8a 22.4 MB, armeabi-v7a 20.1 MB, x86_64 23.9 MB).

---

## [2.0.58+66] — 2026-10-04

### 🎯 Highlight Utama
Peningkatan keamanan anti-fraud komprehensif, resiliensi jaringan lemah (fast-bypass AI), dan optimasi kebersihan workspace. Mengintegrasikan deteksi **Fake GPS / Mock Location pada Kamera Maintenance (`PointCameraView`)**, tombol pintas **Mode Sinyal Lemah (Offline Fast Bypass)** pada floating card HUD, pembersihan 643MB APK usang, inisialisasi Git tracking repositori, serta penataan ulang modul benchmarking.

---

### 🚀 Fitur & Perbaikan Detail
1. **Self-Hosted PocketBase Backend & Cloudflare Named Tunnel (CT 105 Proxmox)**:
   - Membuat CT 105 di Proxmox host (`100.82.50.49`) dengan PocketBase v0.40+ dan Cloudflare Named Tunnel HTTPS publik permanen (`https://bssparking.trakingduit.my.id`).
   - Menyediakan database tabel `users` (Role SPV & Teknisi) dan `daily_tasks` (Checklist harian, pos, tanggal, status, bukti pengerjaan).
2. **Multi-User Auth & Role-Gating Bersih (SPV & Teknisi)**:
   - Layar login standar production (`LoginScreen`) tanpa chip shortcut testing.
   - Hak akses dipisah total: Menu "Penugasan Teknisi" hanya muncul untuk SPV. User teknisi tidak bisa melihat/membuka menu penugasan maupun memilih teknisi lain.
   - Offline authentication fallback dan session persistence di storage lokal.
3. **Penugasan Teknisi & Pemantauan Progres (SPV)**:
   - Menu drawer khusus SPV untuk membuat tugas harian per teknisi, pos, dan checklist SOP.
   - Tab pemantauan status penyelesaian tugas tim secara real-time.
4. **Card Daily Teknisi di Viewfinder Kamera & Auto-Fill Pulang**:
   - Card interaktif mengambang di layar kamera teknisi menampilkan tugas hari ini dengan tombol *Kerjakan* (1-tap buka wizard maintenance/foto).
   - Saat absensi pulang (`DailyPulangBottomSheet`), kolom pekerjaan selesai otomatis terisi dari daily tasks yang sudah tuntas tanpa perlu ketik manual.
5. **Keamanan Anti-Mock GPS di Kamera Maintenance (`PointCameraView`)**:
   - Menambahkan guard deteksi Fake GPS/Mock Location sebelum pemotretan checklist perangkat.
   - Pilihan *Lanjut Darurat* otomatis memberi stempel `[⚠️ FAKE GPS DETECTED]` dan mengunci status ke Cek Manual SPV.
2. **Resiliensi Sinyal Lemah & Fast Bypass AI (`VerificationStepCard`)**:
   - Teknisi di area basement atau blind spot dapat langsung menekan tombol *Sinyal Lemah? Lewati & Simpan Cepat* pada HUD langkah verifikasi tanpa menunggu timeout jaringan cloud 25 detik.
3. **Pembersihan & Higienitas Repositori**:
   - Memangkas lebih dari 640MB APK lawas di folder `bsstimemark/` dan menghapus direktori duplikat `lib_v2049_backup/`.
   - Mengelompokkan skrip benchmark python ke direktori `tools/benchmarks/`.
   - Menginisialisasi repositori Git dan memperbarui `.gitignore`.
4. **Kualitas & Stabilitas**:
   - 183/183 pengujian unit & widget tests lulus (100% green).
   - Analisis kode statis bersih tanpa error (`flutter analyze`: 0 issues).

---

## [2.0.50+58] — 2026-09-22

### 🎯 Highlight Utama
Redesain UI/UX komprehensif versi **v2.0.50** mengadopsi standar Apple Human Interface Guidelines (HIG) dan pedoman desain bebas slop AI (*Anti-AI Slop*). Memperkenalkan palet warna **Putih, Biru BSS Navy (`#1A428A`), Safety Orange (`#FF6500`), dan Warm Cream (`#FAF7F0`)**. Dilengkapi sistem sudut continuous squircle (14px - 28px), umpan balik haptik taktil (*haptic punctuation*), angka monospace tabular untuk tanggal/waktu, serta pencadangan penuh snapshot UI v2.0.49 dengan skrip pemulihan instan (*one-click recovery*).

---

### 🚀 Fitur & Perbaikan Detail
1. **Pencadangan & Skrip Pemulihan UI v2.0.49**:
   - Snapshot lengkap source code `lib/` dicadangkan ke `lib_v2049_backup/`.
   - Skrip pemulihan otomatis tersedia di `tools/recovery_ui_v2049.sh` untuk mengembalikan UI lama kapan saja jika dibutuhkan.
2. **Sistem Desain & Tema Putih-Biru-Orange-Cream (`AppColors` & `AppTheme`)**:
   - Menghapus semua corak gradient ungu/indigo/blur murah (*anti-slop*).
   - Menetapkan Navy `#1A428A` sebagai warna primer dan Safety Orange `#FF6500` sebagai aksen tunggal yang terkunci untuk elemen CTA dan progress.
   - Mengaktifkan `fontFeatures: [FontFeature.tabularFigures()]` untuk semua angka jam, menit, tanggal, dan koordinat.
3. **Penyegaran Layar Kamera (`CameraCaptureScreen`)**:
   - Shutter button pro dual-ring dengan cincin Safety Orange dan haptic medium impact.
   - Tombol shortcut Galeri & SOP dengan container squircle 14px dan umpan balik haptic.
   - Header Drawer dengan badge `v2.0.50 PRO • NATIVE TACTILE`.
4. **Redesain Bottom Sheet Laporan Daily Pulang (`DailyPulangBottomSheet`)**:
   - Mengubah tampilan dari dark background lama menjadi kontainer putih modern dengan sudut squircle 28px.
   - Aksen garis atas Safety Orange, avatar inisial petugas rapi, dan tombol simpan taktil berhaptic.
5. **Penyegaran Dialog Kategori Absensi (`AbsensiKategoriDialog`)**:
   - Kontainer dialog squircle 24px, 4 kolom tombol shift sejajar dengan active border kontras tinggi.
   - Tombol simpan kategori Safety Orange taktil.
6. **Peningkatan Layar Checklist Maintenance & Galeri**:
   - Kartu checklist bersudut squircle 16px, thumbnail 12px, progress bar Safety Orange di AppBar.
   - Galeri foto dengan tombol download Safety Orange dan seleksi album cepat.
7. **Kualitas & Stabilitas**:
   - Analisis kode statis bersih tanpa error (`flutter analyze`: 0 issues).
   - Seluruh pengujian benchmark stress test lolos (100% green).
   - Knowledge graph AST tersinkronisasi via `graphify update .`.

---

## [2.0.49+57] — 2026-09-22

### 🎯 Highlight Utama
Penyempurnaan logika absensi terlambat & kepulangan shift (Opsi 1): Teknisi yang masuk terlambat (misal Shift 1 jam 03:00 - 11:00 masuk jam 06:00) kini **dapat melakukan absensi pulang tepat waktu saat jam akhir jadwal shift selesai (jam 11:00)** agar proses serah terima (*handover*) pos parkir ke petugas shift berikutnya berjalan lancar tanpa tertahan di pos. Sistem tetap mencatat durasi riil secara transparan dan mempertahankan *Early Departure Guard* untuk memblokir kepulangan sebelum jam shift berakhir jika durasi kerja belum genap.

---

### 🚀 Fitur & Perbaikan Detail
1. **Opsi 1 Kelayakan Pulang (`isEligibleForAutoPulang`)**:
   - Menghitung waktu akhir shift otomatis via `getScheduledPulangTime`.
   - Mengizinkan absensi pulang jika **jam akhir shift telah tiba (`now >= scheduledPulang`)** ATAU **durasi kerja normal terpenuhi ($\ge$ 8 jam / $\ge$ 4 jam)**.
   - Mengatasi kasus kebuntuan (*lockout*) teknisi yang terlambat di mana aplikasi sebelumnya memaksa menunggu hingga genap 8 jam di luar jadwal shift.
2. **Proteksi Pulang Cepat (*Early Departure Guard*)**:
   - Jika teknisi mencoba pulang sebelum jam shift berakhir DAN durasi belum terpenuhi, aplikasi menampilkan dialog informatif yang mencantumkan jam akhir shift, durasi yang sudah berjalan, serta sisa jam kerja normal.
3. **Penyelarasan Notifikasi Pengingat Pulang**:
   - `NotificationService.scheduleAbsenPulangNotification` kini menjadwalkan notifikasi pada waktu yang lebih awal antara jam akhir shift atau durasi kerja penuh, sehingga teknisi langsung diingatkan saat shiftnya berakhir.
4. **Kualitas & Stabilitas**:
   - Seluruh unit & widget tests lolos (100% green).
   - Analisis kode statis 0 issue (`flutter analyze` bersih).

---

## [2.0.48+56] — 2026-09-21

### 🎯 Highlight Utama
Perbaikan tampilan layar kamera maintenance (`PointCameraView`): perbaikan header lokasi & judul agar tidak terpotong (`P...`), optimalisasi lebar bar kontrol, dan checkpoint card multi-line responsif tanpa terpotong teksnya. Pembaruan aturan validasi AI Vision dan checklist: Poin 2 mewajibkan verifikasi 3 jendela/tab (Windows Update dinonaktifkan, Antivirus Real-time OFF, dan Windows Defender Firewall OFF) serta Poin 3 pengujian keyboard & mouse yang fleksibel (KeyTest.com atau Notepad dengan karakter lengkap & kursor aktif).

---

### 🚀 Fitur & Perbaikan Detail
1. **Header & Bar Kontrol Kamera Bebas Terpotong**:
   - Location tag (seperti `PBM`) diberi kontainer badge tersendiri.
   - Judul `Maintenance` tampil utuh tanpa terpotong `P...`.
   - Tombol kontrol kanan (`AI Cloud`, Timer, Ratio, Flash) dibuat lebih kompak dan proporsional untuk semua resolusi layar HP.
2. **Kartu Checkpoint Kamera Multi-Line**:
   - Judul checkpoint (`maxLines: 2`) dan deskripsi SOP (`maxLines: 3`) dapat melipat baris secara rapi (`softWrap: true`).
   - Tidak ada lagi teks SOP yang terpotong elipsis (`...`).
3. **Validasi AI Vision Poin 2 (Update, Antivirus & Firewall)**:
   - Evaluasi wajib melihat 3 kondisi sekaligus: Windows Update nonaktif/paused, Antivirus Real-time protection OFF, dan Windows Defender Firewall OFF.
   - Penolakan tegas (`tidak_sesuai`) jika salah satu komponen keamanan masih aktif.
4. **Validasi AI Vision Poin 3 (Keyboard & Mouse)**:
   - Mendukung Opsi A: Browser `keytest.com` dengan tombol aktif berwarna / layout putih.
   - Mendukung Opsi B: Notepad dengan ketikan lengkap `1234567890qwertyuiopasdfghjklzxcvbnm` + F1-F12 + kursor mouse aktif.
5. **Kualitas & Stabilitas**:
   - 174/174 unit & widget tests lolos (100% green).
   - Analisis kode statis 0 issue (`flutter analyze` bersih).

---

## [2.0.44+52] — 2026-09-19

### 🎯 Highlight Utama
Dukungan penuh pemeliharaan **Linux Server & Windows Kasir** pada template *Maintenance: Server & Kasir*, dilengkapi **Selector OS Server (Linux vs Windows)** di dialog setup, standarisasi checkpoint & panduan terminal khusus Linux (`df -h`, `ufw status`, console input test), rubrik evaluasi AI Vision berbasis observasi faktual nyata, pelaporan WhatsApp bersih anti-embel "linux df -h" dan anti-kata "Normal", serta penyediaan binary APK Release terpisah untuk **ARM 64-bit** dan **ARM 32-bit**.

---

### 🚀 Fitur Baru & Peningkatan (Features & Enhancements)

#### 1. Pemilih OS Server di Dialog Setup (`MaintenanceSetupDialog`)
- Teknisi dapat memilih jenis OS yang berjalan di PC Server: **Linux Server** (CLI / Terminal) atau **Windows Server**.
- Penyesuaian otomatis:
  - **Server & Kasir Terpisah**: Server Utama (Unit 1) mengikuti OS yang dipilih, sementara Komputer Kasir (Unit 2..N) otomatis berorientasi Windows.
  - **Server & Kasir Gabung (All-in-One)**: Menyesuaikan seluruh 6 poin pada komputer tunggal tersebut.

#### 2. Checkpoint & Tutorial Perintah Terminal Linux di HP Teknisi
- **Poin 1 (Storage & Temp)**: Panduan pengecekan kapasitas partisi root via terminal `df -h /` (Avail > 20GB / Use% < 80%) & pembersihan `/tmp`.
- **Poin 2 (Firewall & Auto-Update)**: Panduan pengecekan `sudo ufw status` (inactive) / `systemctl status firewalld` & `unattended-upgrades`.
- **Poin 3 (Fungsi Keyboard & Input Console)**: Panduan pengetikan teks tes `TEST 1234567890 BSS OK` di prompt shell terminal atau nano.

#### 3. AI Vision Factual Observation Audit untuk Linux & Windows
- Rubrik evaluasi AI Vision di `ai_vision_service.dart` diperluas untuk mengenali layar gelap console terminal Linux dan layar desktop Windows.
- AI menghasilkan kalimat observasi faktual nyata dari apa yang diverifikasi di foto monitor, bukan sekadar kata generik "sesuai" atau "normal".

#### 4. Format Laporan WhatsApp Bersih & Faktual
- Judul poin laporan WhatsApp tetap bersih tanpa embel-embel teknis (misal `1. *Pembersihan storage & file temp* :`).
- Menghilangkan kata "Normal", langsung menampilkan hasil observasi faktual AI Vision (`p.alasan`).

---

### 📦 Binary Releases
- **ARM 64-bit Release (22 MB)**: `bsstimemark/BSS-TimeMark-v2.0.44-ARM64-Release.apk`
- **ARM 32-bit Release (20 MB)**: `bsstimemark/BSS-TimeMark-v2.0.44-ARM32-Release.apk`

---

## [2.0.43+51] — 2026-09-19

### 🎯 Highlight Utama
Pembaruan versi resmi ke `v2.0.43+51` dengan output build spesifik arsitektur terpisah: **ARM 64-bit (`arm64-v8a`)** dan **ARM 32-bit (`armeabi-v7a`)**. Pembaruan ini memastikan instalasi lebih ringan, cepat, dan kompatibel optimal sesuai arsitektur hardware masing-masing perangkat tanpa beban overhead multi-ABI.

---

### 📦 Binary Releases
- **ARM 64-bit Release (22 MB)**: `bsstimemark/BSS-TimeMark-v2.0.43-ARM64-Release.apk`
  - Dikhususkan untuk seluruh perangkat Android 64-bit modern.
- **ARM 32-bit Release (20 MB)**: `bsstimemark/BSS-TimeMark-v2.0.43-ARM32-Release.apk`
  - Dikhususkan untuk perangkat Android 32-bit / tipe lama.

---

### 🛠️ Rincian Perubahan
- **Pubspec & App Version**: Bump version dari `2.0.42+50` ke `2.0.43+51`.
- **Drawer Branding**: Teks versi pada drawer menu kamera diperbarui menjadi `Bssparking Timemark v2.0.43 (Universal Cloud AI)`.
- **Integritas Sistem**: 161/161 unit & widget test passing (100% green), static analysis 0 issues.

---

## [2.0.42+50] — 2026-09-19

### 🎯 Highlight Utama
Rilis stabil lapangan komprehensif yang memperbaiki masalah watermark absensi masuk/pulang, mengeliminasi duplikasi penyimpanan galeri saat foto ulang (retake), membuka akses instan riwayat maintenance tanpa ganjalan PIN, menyediakan arsip pekerjaan selesai 100%, standarisasi 9 poin baku checklist barrier gate, fitur download multi-select di galeri, serta menyediakan binary APK Universal (32-bit & 64-bit) dan ARM64.

---

### 🚀 Fitur Baru & Peningkatan (Features & Enhancements)

#### 1. Layar Riwayat Maintenance & Tab Selesai 100%
- **Tab Dual Mode**:
  - **Draft Berjalan**: Menampilkan seluruh sesi pengerjaan checklist yang belum selesai lengkap dengan persentase progress dan tombol resume.
  - **Selesai 100%**: Mengarsipkan seluruh pekerjaan maintenance yang telah rampung lengkap dengan rincian tanggal, jam, status per poin, dan tombol kirim ulang laporan.
- **Card Clickable (Tap-to-Resume)**:
  - Seluruh permukaan kartu draft dibungkus `InkWell`, memungkinkan teknisi mengetuk di area mana saja pada kartu untuk melanjutkan pengerjaan.
- **Styling TabBar Kontras Tinggi**:
  - Teks tab aktif putih tegas (`Colors.white`, font weight 800) dan teks tab tidak aktif putih 70% di atas AppBar biru primer BSS, dengan indikator garis bawah putih 3px.
- **Akses Langsung Tanpa PIN**:
  - Ganjalan dialog PIN teknisi pada drawer samping telah dicabut untuk menu *Riwayat Maintenance*, mempercepat alur kerja harian teknisi.
- **Shortcut History di Checklist**:
  - Menambahkan tombol pintas `IconButton(Icons.history_rounded)` langsung pada AppBar layar checklist maintenance.

#### 2. Standarisasi 1:1 9 Poin Baku Checklist & Laporan Barrier Gate
- **Template Standar**:
  - Template `tpl_maint_barrier` di `TemplateRepository` distandarisasi memuat persis 9 poin baku checklist teknisi lapangan.
- **Format Laporan WhatsApp & Telegram Rapi**:
  - Pemetaan poin 1:1 di `WhatsAppReportService` dengan header unit dinamis (`Gate : 1 Unit (Gate 1)` s/d `Gate : X Unit (Gate 1 - Gate X)`).
  - Penandaan status visual jelas antara item normal vs item berkendala/rusak.

#### 3. Manajemen Galeri & Unduh Massal (Multi-Select Download)
- **Unduh Foto Individual**:
  - Tombol simpan langsung (`ShareHelper.savePhotoToGallery`) pada dialog preview foto.
- **Mode Pilih Massal ("Pilih")**:
  - Mode seleksi banyak foto dengan indikator centang visual dan border highlight.
  - Tombol aksi *"Pilih Semua"* dan *"Batal Semua"*.
  - Floating bottom action bar dengan tombol *"Download (X Foto)"* yang menyimpan foto ke album penyimpanan lokal `'BSS Parking'`.

---

### 🐛 Perbaikan Bug (Bug Fixes)

#### 1. Jaminan Watermark Absensi Masuk & Pulang Terbakar Sempurna
- **Akar Masalah**:
  - Fungsi `commitRecord()` sebelumnya menyimpan `capturedPath` sebelum proses rendering watermark (`watermarkFuture`) selesai diproses. Akibatnya, foto yang dikirim ke WhatsApp/Telegram atau disimpan ke riwayat adalah foto mentah kamera (*raw camera snapshot*) tanpa banner watermark.
- **Perbaikan**:
  - Menambahkan jaminan mutlak `await watermarkFuture.timeout(const Duration(seconds: 10))` di dalam `commitRecord()`.
  - Banner tag (Absensi Masuk / Pulang), jam digital real-time, logo BSS Parking, tanggal, alamat POS, dan koordinat GPS dipastikan terbakar permanen pada file JPEG sebelum disimpan atau dibagikan.

#### 2. Eliminasi Duplikasi Penyimpanan Galeri & Dukungan Retake Bebas
- **Akar Masalah**:
  - Auto-save di background yang berjalan sebelum konfirmasi verifikasi modal AI menyebabkan foto tersimpan 2x di galeri perangkat. Selain itu, foto yang dibatalkan / difoto ulang (*retake*) terlanjur tersimpan di album foto teknisi.
- **Perbaikan**:
  - Menghapus panggilan auto-save background prematur. Foto hanya disimpan ke galeri satu kali saat teknisi menekan tombol *"Selesai verifikasi, Kirim Laporan"* atau tombol share WhatsApp / Telegram.
  - Menambahkan tombol *"Foto Ulang"* pada `SopVerificationModal` bahkan saat verifikasi AI valid 100%, sehingga teknisi bebas mengambil ulang foto tanpa mengunci status atau membalik shift.

#### 3. Proteksi Ukuran & Memory Decode
- Null-safety checks eksplisit pada hasil keluaran isolate watermark.
- Pembatasan downscaling decoding maksimal 1920px (Full HD) di `image_watermark_processor.dart` untuk mencegah error Out-of-Memory (OOM) pada sensor kamera beresolusi tinggi (48MP–108MP) dengan waktu render tetap di bawah 600ms.

---

### 📱 Kompatibilitas Perangkat & Binary Release

- **Universal Fat Binary APK (59 MB)**:
  - Konfigurasi `abiFilters` memuat arsitektur `arm64-v8a` dan `armeabi-v7a`.
  - Kompatibel penuh untuk diinstal pada seluruh smartphone Android (baik Android 32-bit HP jadul maupun Android 64-bit HP baru) tanpa error *"App not installed"*.
  - Lokasi: `build/app/outputs/flutter-apk/BSS-Timemark-v2.0.42-universal.apk` & `bsstimemark/BSS-TimeMark-v2.0.42-Universal-Release.apk`.
- **ARM64 Light Binary APK (22 MB)**:
  - Binary khusus perangkat 64-bit berukuran ramping (<25MB) yang kompatibel dengan batas unggah Telegram Bot API (50MB).
  - Lokasi: `build/app/outputs/flutter-apk/BSS-Timemark-v2.0.42-arm64.apk`.

---

### 🧪 Verifikasi & Kualitas Kode
- **Unit & Widget Testing**: 161/161 tests lulus 100% green (`flutter test`).
- **Static Analysis**: 0 issues found (`flutter analyze`).
- **Knowledge Graph**: Ter-update via `graphify update .`.
- **Telegram Notification**: Preview visual dan binary APK sukses terkirim ke Telegram bot DHS.
