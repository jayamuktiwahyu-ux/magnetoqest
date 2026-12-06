# Panduan Konfigurasi Supabase, Menjalankan, dan Menguji MagnetoQuest

Dokumen ini berisi panduan lengkap untuk menghubungkan `MagnetoQuest_Login_Progress.html` dengan backend Supabase, menjalankan aplikasi, serta menguji seluruh fitur akun siswa dan penyimpanan progres otomatis.

---

## 1. Persiapan Proyek Supabase

1. Masuk ke [Supabase Dashboard](https://supabase.com/dashboard) dan buat proyek baru (**New Project**).
2. Pilih region terdekat (misalnya *Singapore*), buat database password yang kuat, dan tunggu hingga proyek aktif.

---

## 2. Menjalankan Skema Database & Keamanan (SQL + RLS + Storage)

1. Di Dashboard Supabase, buka menu **SQL Editor** → **New Query**.
2. Buka file [supabase_schema.sql](supabase_schema.sql) yang ada di folder proyek ini, salin seluruh isinya, lalu tempel ke SQL Editor.
3. Klik **Run** untuk mengeksekusi query.
4. Pastikan komponen berikut berhasil dibuat:
   - Tabel `public.student_profiles` (dengan `UNIQUE(user_id)` dan relasi ke `auth.users`).
   - Tabel `public.learning_progress` (dengan `UNIQUE(user_id)` dan kolom `learning_state JSONB`).
   - Trigger `on_auth_user_created_magnetoquest` pada `auth.users` untuk membuat profil & baris progres awal otomatis saat registrasi.
   - Row Level Security (**RLS**) aktif pada `student_profiles` dan `learning_progress` dengan kebijakan `auth.uid() = user_id` (`SELECT`, `INSERT`, `UPDATE`).
   - Bucket Storage privat `student-photos` lengkap dengan kebijakan RLS folder per `user_id` (`(storage.foldername(name))[1] = auth.uid()::text`).

> **Verifikasi cepat:** Buka menu **Table Editor** → pastikan tabel `student_profiles` dan `learning_progress` muncul dengan label **RLS enabled**. Buka menu **Storage** → pastikan bucket `student-photos` berstatus **Private**.

---

## 3. Konfigurasi Authentication Supabase

1. Buka **Authentication** → **Providers** → **Email**:
   - Pastikan **Enable Email provider** dalam keadaan aktif.
   - **Confirm email**:
     - Jika **Aktif (disarankan untuk produksi)**: siswa wajib mengklik tautan konfirmasi di email setelah mendaftar sebelum login.
     - Jika **Nonaktif (praktis untuk uji coba di kelas)**: siswa langsung otomatis login setelah menekan tombol Daftar.
2. Buka **Authentication** → **URL Configuration**:
   - Atur **Site URL** ke alamat web tempat `MagnetoQuest_Login_Progress.html` dijalankan (misalnya `http://localhost:8080` atau URL hosting Vercel/Netlify/GitHub Pages Anda).
   - Tambahkan URL yang sama ke **Redirect URLs** agar fitur konfirmasi email dan **Lupa Password** dapat mengarahkan pengguna kembali ke aplikasi dengan benar.

---

## 4. Mengisi Placeholder Konfigurasi di HTML

1. Di Dashboard Supabase, buka **Project Settings** → **API** (atau **Data API** / **API Keys**).
2. Salin:
   - **Project URL** (`https://xxxxxxxxxxxx.supabase.co`)
   - **anon / public key** (atau **publishable key**)
3. Buka [MagnetoQuest_Login_Progress.html](MagnetoQuest_Login_Progress.html) menggunakan editor teks, lalu cari blok `SUPABASE_CONFIG` di bagian `<script id="mq-auth-progress">`:

```js
const SUPABASE_CONFIG = {
  SUPABASE_URL: "https://YOUR_PROJECT_REF.supabase.co",
  SUPABASE_ANON_KEY: "YOUR_SUPABASE_ANON_OR_PUBLISHABLE_KEY"
};
```

4. Ganti nilai placeholder tersebut dengan URL dan Anon/Publishable Key proyek Anda.

> **PERINGATAN KEAMANAN:**
> **JANGAN PERNAH** menaruh `service_role` key atau `secret` key di dalam file HTML atau JavaScript frontend. Kunci `service_role` melewati seluruh aturan RLS dan hanya boleh dipakai di server backend tepercaya.

---

## 5. Cara Menjalankan Aplikasi

Disarankan menjalankan aplikasi melalui web server lokal atau hosting statis (bukan sekadar `file://`), agar sesi Supabase, redirect reset password, dan kamera browser berjalan optimal:

- **Opsi A (Python / Node lokal):**
  ```powershell
  # Menggunakan npx serve (jika Node.js terpasang)
  npx serve .
  ```
  Lalu buka `http://localhost:3000/MagnetoQuest_Login_Progress.html`.
- **Opsi B (VS Code Live Server):** Klik kanan `MagnetoQuest_Login_Progress.html` → **Open with Live Server**.
- **Opsi C (Hosting Statis):** Unggah `MagnetoQuest_Login_Progress.html` (bisa di-rename ke `index.html` saat deploy) ke Netlify, Vercel, Cloudflare Pages, atau GitHub Pages.

---

## 6. Checklist Pengujian Wajib (18 Skenario)

Setelah kredensial Supabase diisi, lakukan pengujian menyeluruh berikut:

1. **Registrasi akun baru (Akun A):** Buka tab Daftar, isi Nama lengkap, Email, Kelas, Nomor absen, Password (≥ 8 karakter), Konfirmasi password → klik Daftar. Pastikan validasi menolak field kosong, email tidak valid, password < 8 karakter, dan konfirmasi tidak cocok.
2. **Login akun:** Masuk menggunakan email dan password Akun A. Pastikan muncul pesan berhasil dan langsung diarahkan ke Dashboard Siswa.
3. **Logout:** Klik **Keluar** pada Dashboard. Pastikan sesi berakhir dan kembali ke halaman Login.
4. **Login kembali:** Masuk lagi dengan Akun A. Pastikan profil dan progres tetap utuh.
5. **Tahap 1 - Identitas:** Masuk ke pembelajaran, cek/isi Nama, Kelas, Nomor absen. Pastikan indikator berubah menjadi `🔵 Menyimpan...` lalu `🟢 Tersimpan`.
6. **Tahap 2 - Materi:** Buka keempat tab (*Pengantar*, *Rumus*, *Cara kerja*, *Tujuan*) dan pastikan status Tahap 2 selesai dan tersimpan.
7. **Tahap 3 - Simulasi:** Jawab tebakan, kerjakan latihan arah medan (jika terbuka), dan selesaikan ke-4 tantangan simulasi.
8. **Tahap 4 - Eksperimen (parsial & penuh):** Simpan 3 dari 5 data pada Percobaan 1, perhatikan indikator `🟢 Tersimpan`.
9. **Tahap 5 - Analisis:** Selesaikan eksperimen (1, 2, 3), lalu jawab tebakan pola dan amati status penyelesaian Analisis.
10. **Tahap 6 - Uji Logam:** Uji semua 6 logam, nyalakan/matikan elektromagnet, selesaikan tantangan & pertanyaan refleksi.
11. **Tahap 7 - Misi:** Jawab ke-10 soal misi, periksa nilai akhir dan pembahasan.
12. **Tahap 8 - Kesimpulan & Foto:** Tulis kesimpulan, unggah foto dokumentasi (opsional), cek pratinjau laporan & unduh PDF.
13. **Tutup browser di tengah jalan:** Misalnya berhenti saat Tahap 4 baru menyimpan 3/5 data, lalu tutup tab/browser tanpa menekan Logout.
14. **Buka kembali website:** Pastikan sesi login otomatis dipulihkan ke Dashboard.
15. **Verifikasi pemulihan progres:** Pastikan Tahap 1–3 tetap berstatus **Selesai (hijau)**, Tahap 4 berstatus **Sedang dikerjakan (biru)** dengan `3/5 data`, dan tombol **LANJUTKAN BELAJAR** membuka Tahap 4 langsung beserta 3 data percobaan sebelumnya.
16. **Uji multi-akun (Akun B):** Logout dari Akun A, daftar/login sebagai Akun B di browser yang sama. Pastikan progres Akun B mulai dari 0% dan tidak tercampur data Akun A.
17. **Uji koneksi internet terputus (Offline):** Saat belajar sebagai Akun A, putuskan koneksi (atau aktifkan *Offline* di DevTools Network). Tambahkan 1 data eksperimen: indikator berubah menjadi `🟡 Belum tersinkronisasi`. Hubungkan kembali internet: aplikasi otomatis menyinkronkan dan berubah menjadi `🟢 Tersimpan`.
18. **Uji RLS antar-akun:** Menggunakan DevTools Console pada sesi Akun B, coba query `learning_progress` milik `user_id` Akun A; pastikan Supabase mengembalikan 0 baris dan menolak `UPDATE`/`INSERT` dengan `user_id` milik Akun A.
