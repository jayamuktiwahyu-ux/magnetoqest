-- ============================================================================
-- MagnetoQuest: Skema Database Supabase (PostgreSQL + RLS + Storage)
-- ============================================================================
-- Cara menjalankan:
-- 1. Buka Dashboard Supabase proyek Anda -> SQL Editor -> New Query
-- 2. Tempel seluruh isi file ini, lalu klik "Run"
-- ============================================================================

-- Aktifkan ekstensi UUID jika belum aktif
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ----------------------------------------------------------------------------
-- 1. TABEL PROFIL SISWA (student_profiles)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.student_profiles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL UNIQUE REFERENCES auth.users(id) ON DELETE CASCADE,
  full_name TEXT NOT NULL DEFAULT '',
  email TEXT NOT NULL DEFAULT '',
  class_name TEXT NOT NULL DEFAULT '',
  student_number TEXT NOT NULL DEFAULT '',
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_student_profiles_user_id
  ON public.student_profiles(user_id);

-- ----------------------------------------------------------------------------
-- 2. TABEL PROGRES PEMBELAJARAN (learning_progress)
-- ----------------------------------------------------------------------------
-- Setiap siswa hanya memiliki SATU record progres aktif (UNIQUE pada user_id)
CREATE TABLE IF NOT EXISTS public.learning_progress (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL UNIQUE REFERENCES auth.users(id) ON DELETE CASCADE,
  current_stage INTEGER NOT NULL DEFAULT 1 CHECK (current_stage BETWEEN 1 AND 8),
  max_open_stage INTEGER NOT NULL DEFAULT 1 CHECK (max_open_stage BETWEEN 1 AND 8),
  completed_stages INTEGER[] NOT NULL DEFAULT '{}',
  progress_percentage INTEGER NOT NULL DEFAULT 0 CHECK (progress_percentage BETWEEN 0 AND 100),
  learning_state JSONB NOT NULL DEFAULT '{}'::jsonb,
  last_activity_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_learning_progress_user_id
  ON public.learning_progress(user_id);

-- ----------------------------------------------------------------------------
-- 3. FUNGSI & TRIGGER OTOMATIS updated_at
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_student_profiles_updated_at ON public.student_profiles;
CREATE TRIGGER trg_student_profiles_updated_at
  BEFORE UPDATE ON public.student_profiles
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

DROP TRIGGER IF EXISTS trg_learning_progress_updated_at ON public.learning_progress;
CREATE TRIGGER trg_learning_progress_updated_at
  BEFORE UPDATE ON public.learning_progress
  FOR EACH ROW
  EXECUTE FUNCTION public.set_updated_at();

-- ----------------------------------------------------------------------------
-- 4. TRIGGER OTOMATIS SAAT REGISTRASI (auth.users -> student_profiles & learning_progress)
-- ----------------------------------------------------------------------------
-- Menjamin profil & baris progres awal terbuat aman di database meskipun
-- fitur Konfirmasi Email Supabase aktif (saat sesi belum langsung terbentuk).
CREATE OR REPLACE FUNCTION public.handle_new_student_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.student_profiles (
    user_id,
    full_name,
    email,
    class_name,
    student_number
  )
  VALUES (
    NEW.id,
    COALESCE(NEW.raw_user_meta_data->>'full_name', ''),
    COALESCE(NEW.email, ''),
    COALESCE(NEW.raw_user_meta_data->>'class_name', ''),
    COALESCE(NEW.raw_user_meta_data->>'student_number', '')
  )
  ON CONFLICT (user_id) DO UPDATE SET
    full_name = EXCLUDED.full_name,
    email = EXCLUDED.email,
    class_name = EXCLUDED.class_name,
    student_number = EXCLUDED.student_number;

  INSERT INTO public.learning_progress (
    user_id,
    current_stage,
    max_open_stage,
    completed_stages,
    progress_percentage,
    learning_state,
    last_activity_at
  )
  VALUES (
    NEW.id,
    1,
    1,
    '{}',
    0,
    '{}'::jsonb,
    now()
  )
  ON CONFLICT (user_id) DO NOTHING;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created_magnetoquest ON auth.users;
CREATE TRIGGER on_auth_user_created_magnetoquest
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_student_user();

-- ----------------------------------------------------------------------------
-- 5. ROW LEVEL SECURITY (RLS) UNTUK TABEL SISWA
-- ----------------------------------------------------------------------------
ALTER TABLE public.student_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.learning_progress ENABLE ROW LEVEL SECURITY;

-- Kebijakan student_profiles: hanya pemilik akun (auth.uid() = user_id)
DROP POLICY IF EXISTS "student_profiles_select_own" ON public.student_profiles;
CREATE POLICY "student_profiles_select_own"
  ON public.student_profiles
  FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "student_profiles_insert_own" ON public.student_profiles;
CREATE POLICY "student_profiles_insert_own"
  ON public.student_profiles
  FOR INSERT
  TO authenticated
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "student_profiles_update_own" ON public.student_profiles;
CREATE POLICY "student_profiles_update_own"
  ON public.student_profiles
  FOR UPDATE
  TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- Kebijakan learning_progress: hanya pemilik akun (auth.uid() = user_id)
DROP POLICY IF EXISTS "learning_progress_select_own" ON public.learning_progress;
CREATE POLICY "learning_progress_select_own"
  ON public.learning_progress
  FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "learning_progress_insert_own" ON public.learning_progress;
CREATE POLICY "learning_progress_insert_own"
  ON public.learning_progress
  FOR INSERT
  TO authenticated
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "learning_progress_update_own" ON public.learning_progress;
CREATE POLICY "learning_progress_update_own"
  ON public.learning_progress
  FOR UPDATE
  TO authenticated
  USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

-- Hak akses tabel untuk pengguna yang sudah login (authenticated)
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.student_profiles TO authenticated;
GRANT SELECT, INSERT, UPDATE ON public.learning_progress TO authenticated;

-- ----------------------------------------------------------------------------
-- 6. SUPABASE STORAGE (PRIVAT) UNTUK FOTO DOKUMENTASI SISWA
-- ----------------------------------------------------------------------------
-- Menyimpan foto di bucket privat 'student-photos' dengan folder '<user_id>/...'
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'student-photos',
  'student-photos',
  false,
  8388608,
  ARRAY['image/jpeg', 'image/png', 'image/webp']
)
ON CONFLICT (id) DO UPDATE SET
  public = false,
  file_size_limit = 8388608,
  allowed_mime_types = ARRAY['image/jpeg', 'image/png', 'image/webp'];

DROP POLICY IF EXISTS "student_photos_select_own" ON storage.objects;
CREATE POLICY "student_photos_select_own"
  ON storage.objects
  FOR SELECT
  TO authenticated
  USING (
    bucket_id = 'student-photos'
    AND auth.uid()::text = (storage.foldername(name))[1]
  );

DROP POLICY IF EXISTS "student_photos_insert_own" ON storage.objects;
CREATE POLICY "student_photos_insert_own"
  ON storage.objects
  FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'student-photos'
    AND auth.uid()::text = (storage.foldername(name))[1]
  );

DROP POLICY IF EXISTS "student_photos_update_own" ON storage.objects;
CREATE POLICY "student_photos_update_own"
  ON storage.objects
  FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'student-photos'
    AND auth.uid()::text = (storage.foldername(name))[1]
  )
  WITH CHECK (
    bucket_id = 'student-photos'
    AND auth.uid()::text = (storage.foldername(name))[1]
  );

DROP POLICY IF EXISTS "student_photos_delete_own" ON storage.objects;
CREATE POLICY "student_photos_delete_own"
  ON storage.objects
  FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'student-photos'
    AND auth.uid()::text = (storage.foldername(name))[1]
  );
