-- Generated from apps/api/src/store/migrations.ts by `npm run db:netlify-migrations`.
-- Do not edit by hand.
CREATE TABLE IF NOT EXISTS schema_migrations (
  version INTEGER PRIMARY KEY,
  name TEXT NOT NULL,
  applied_at TEXT NOT NULL
);
CREATE TABLE sections (
  seq BIGSERIAL,
  id TEXT PRIMARY KEY,
  department_id TEXT NOT NULL REFERENCES departments (id) ON DELETE CASCADE,
  year INTEGER NOT NULL CHECK (year >= 1),
  name TEXT NOT NULL,
  teacher_ids JSONB NOT NULL DEFAULT '[]',
  created_at TEXT NOT NULL,
  UNIQUE (department_id, year, name)
);
CREATE INDEX idx_sections_department ON sections (department_id);
ALTER TABLE student_departments ADD COLUMN year INTEGER NULL CHECK (year >= 1);
ALTER TABLE student_departments
  ADD COLUMN section_id TEXT NULL REFERENCES sections (id) ON DELETE SET NULL;
CREATE INDEX idx_student_dept_section ON student_departments (section_id);
CREATE TABLE teaching_materials (
  seq BIGSERIAL,
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  kind TEXT NOT NULL CHECK (kind IN ('video', 'file')),
  source TEXT NOT NULL CHECK (source IN ('link', 'upload')),
  url TEXT NOT NULL,
  file_name TEXT NULL,
  content_type TEXT NULL,
  size_bytes BIGINT NULL,
  course_id TEXT NULL REFERENCES courses (id) ON DELETE CASCADE,
  section_id TEXT NULL REFERENCES sections (id) ON DELETE CASCADE,
  uploaded_by TEXT NOT NULL REFERENCES users (id),
  created_at TEXT NOT NULL,
  CHECK (course_id IS NOT NULL OR section_id IS NOT NULL)
);
CREATE INDEX idx_materials_course ON teaching_materials (course_id);
CREATE INDEX idx_materials_section ON teaching_materials (section_id);

INSERT INTO schema_migrations (version, name, applied_at)
VALUES (6, 'sections_and_materials',
        to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'))
ON CONFLICT (version) DO NOTHING;
