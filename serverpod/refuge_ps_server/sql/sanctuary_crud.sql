-- Additive sanctuary tables for the Serverpod CRUD upload.
-- Safe to run more than once on a database that already has refuge_app.
-- Run this as the table owner, not as refuge_app. POST /batch only checks
-- these tables. A fresh database can use infra/postgres/01-init.sql instead.

CREATE TABLE IF NOT EXISTS sanctuary_spaces (
  id TEXT PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE,
  title TEXT NOT NULL,
  description TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS sanctuary_reflections (
  id TEXT PRIMARY KEY,
  space_id TEXT NOT NULL REFERENCES sanctuary_spaces (id),
  author_id TEXT NOT NULL,
  author_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS sanctuary_comments (
  id TEXT PRIMARY KEY,
  reflection_id TEXT NOT NULL REFERENCES sanctuary_reflections (id),
  parent_comment_id TEXT REFERENCES sanctuary_comments (id),
  author_id TEXT NOT NULL,
  author_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS direct_messages (
  id TEXT PRIMARY KEY,
  sender_id TEXT NOT NULL,
  recipient_id TEXT NOT NULL,
  sender_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Completed POST /batch results. A retry returns the stored count and does
-- not run those operations again.
CREATE TABLE IF NOT EXISTS crud_upload_receipts (
  id TEXT PRIMARY KEY,
  subject TEXT NOT NULL,
  applied INTEGER NOT NULL
);

-- Append-only for the application role. UPDATE and DELETE would let a retry
-- erase a completed upload and replay it.
GRANT SELECT, INSERT ON crud_upload_receipts TO refuge_app;
REVOKE UPDATE, DELETE ON crud_upload_receipts FROM refuge_app;
