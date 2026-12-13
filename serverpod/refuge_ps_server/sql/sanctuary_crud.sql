-- Additive sanctuary tables for the Serverpod CRUD upload.
-- Safe to run more than once. Run this as a role that owns the tables and,
-- when the powersync publication exists, owns that publication too.
-- ALTER PUBLICATION ADD TABLE requires both. refuge_app cannot run this.
-- POST /batch only checks these tables. A fresh database can use
-- infra/postgres/01-init.sql instead. This script grants refuge_app the same
-- row access as that initializer, keeps receipts append-only, and, when the
-- powersync publication is already present, adds any public sanctuary table
-- that is not a member. Receipts stay out of the publication. A FOR ALL
-- TABLES publication is refused before receipts are created, because that
-- publication would publish them.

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
-- not run those operations again. Stop before creating the table when the
-- publication would publish every new table.
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_publication
    WHERE pubname = 'powersync' AND puballtables
  ) THEN
    RAISE EXCEPTION
      'powersync is FOR ALL TABLES and would publish crud_upload_receipts';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM pg_publication_namespace
    JOIN pg_publication
      ON pg_publication.oid = pg_publication_namespace.pnpubid
    JOIN pg_namespace
      ON pg_namespace.oid = pg_publication_namespace.pnnspid
    WHERE pg_publication.pubname = 'powersync'
      AND pg_namespace.nspname = 'public'
  ) THEN
    RAISE EXCEPTION
      'powersync publishes schema public and would publish crud_upload_receipts';
  END IF;
END
$$;

CREATE TABLE IF NOT EXISTS crud_upload_receipts (
  id TEXT PRIMARY KEY,
  subject TEXT NOT NULL,
  applied INTEGER NOT NULL
);

-- refuge_app can change sanctuary rows. Receipts stay append-only: no
-- UPDATE, DELETE, or TRUNCATE, so a retry cannot erase a completed upload.
GRANT SELECT, INSERT, UPDATE, DELETE ON sanctuary_spaces TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON sanctuary_reflections TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON sanctuary_comments TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON direct_messages TO refuge_app;
GRANT SELECT, INSERT ON crud_upload_receipts TO refuge_app;
REVOKE UPDATE, DELETE, TRUNCATE ON crud_upload_receipts FROM refuge_app;

-- Replication grants and publication membership apply only when that role or
-- publication already exists, so a scratch database can still create tables.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'powersync_role') THEN
    ALTER TABLE crud_upload_receipts OWNER TO powersync_role;
    GRANT SELECT ON sanctuary_spaces TO powersync_role;
    GRANT SELECT ON sanctuary_reflections TO powersync_role;
    GRANT SELECT ON sanctuary_comments TO powersync_role;
    GRANT SELECT ON direct_messages TO powersync_role;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'powersync') THEN
    RETURN;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_rel
    WHERE prpubid = (SELECT oid FROM pg_publication WHERE pubname = 'powersync')
      AND prrelid = 'public.sanctuary_spaces'::regclass
  ) THEN
    ALTER PUBLICATION powersync ADD TABLE public.sanctuary_spaces;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_rel
    WHERE prpubid = (SELECT oid FROM pg_publication WHERE pubname = 'powersync')
      AND prrelid = 'public.sanctuary_reflections'::regclass
  ) THEN
    ALTER PUBLICATION powersync ADD TABLE public.sanctuary_reflections;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_rel
    WHERE prpubid = (SELECT oid FROM pg_publication WHERE pubname = 'powersync')
      AND prrelid = 'public.sanctuary_comments'::regclass
  ) THEN
    ALTER PUBLICATION powersync ADD TABLE public.sanctuary_comments;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_rel
    WHERE prpubid = (SELECT oid FROM pg_publication WHERE pubname = 'powersync')
      AND prrelid = 'public.direct_messages'::regclass
  ) THEN
    ALTER PUBLICATION powersync ADD TABLE public.direct_messages;
  END IF;
END
$$;
