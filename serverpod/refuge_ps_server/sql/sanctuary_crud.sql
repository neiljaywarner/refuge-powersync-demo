-- Additive sanctuary tables for the Serverpod CRUD upload.
-- Safe to run more than once. Run this as a role that owns the tables and,
-- when the powersync publication exists, owns that publication too.
-- ALTER PUBLICATION ADD TABLE requires both. refuge_app cannot run this.
-- Create NOLOGIN role refuge_admin first when refuge_app or powersync_role
-- owns schema public or crud_upload_receipts. That role owns the schema and
-- the receipts table. The replication role does not.
-- POST /batch only checks these tables. A fresh database can use
-- infra/postgres/01-init.sql instead. This script grants refuge_app the same
-- row access as that initializer, keeps receipts append-only, and, when the
-- powersync publication is already present, adds any public sanctuary table
-- that is not a member. Receipts stay out of the publication. A FOR ALL
-- TABLES publication, a schema publication, and an existing receipt member
-- are refused before receipts are created, because any of those would
-- publish them.

CREATE TABLE IF NOT EXISTS public.sanctuary_spaces (
  id TEXT PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE,
  title TEXT NOT NULL,
  description TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.sanctuary_reflections (
  id TEXT PRIMARY KEY,
  space_id TEXT NOT NULL REFERENCES public.sanctuary_spaces (id),
  author_id TEXT NOT NULL,
  author_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.sanctuary_comments (
  id TEXT PRIMARY KEY,
  reflection_id TEXT NOT NULL REFERENCES public.sanctuary_reflections (id),
  parent_comment_id TEXT REFERENCES public.sanctuary_comments (id),
  author_id TEXT NOT NULL,
  author_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.direct_messages (
  id TEXT PRIMARY KEY,
  sender_id TEXT NOT NULL,
  recipient_id TEXT NOT NULL,
  sender_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.belong_care_reactions (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  post_id TEXT NOT NULL,
  reaction_type TEXT NOT NULL,
  created_at TEXT NOT NULL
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
  IF to_regclass('public.crud_upload_receipts') IS NOT NULL AND EXISTS (
    SELECT 1
    FROM pg_publication_rel
    JOIN pg_publication
      ON pg_publication.oid = pg_publication_rel.prpubid
    WHERE pg_publication.pubname = 'powersync'
      AND pg_publication_rel.prrelid = to_regclass('public.crud_upload_receipts')
  ) THEN
    RAISE EXCEPTION
      'powersync already publishes crud_upload_receipts';
  END IF;
END
$$;

CREATE TABLE IF NOT EXISTS public.crud_upload_receipts (
  id TEXT PRIMARY KEY,
  subject TEXT NOT NULL,
  applied INTEGER NOT NULL
);

-- refuge_app can change sanctuary rows. Receipts stay append-only: no
-- UPDATE, DELETE, or TRUNCATE, so a retry cannot erase a completed upload.
GRANT SELECT, INSERT, UPDATE, DELETE ON public.sanctuary_spaces TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.sanctuary_reflections TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.sanctuary_comments TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.direct_messages TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.belong_care_reactions TO refuge_app;
GRANT SELECT, INSERT ON public.crud_upload_receipts TO refuge_app;
REVOKE UPDATE, DELETE, TRUNCATE ON public.crud_upload_receipts FROM refuge_app;

-- Replication grants and publication membership apply only when that role or
-- publication already exists, so a scratch database can still create tables.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'refuge_admin') THEN
    ALTER TABLE public.crud_upload_receipts OWNER TO refuge_admin;
    IF EXISTS (
      SELECT 1
      FROM pg_namespace
      JOIN pg_roles ON pg_roles.oid = pg_namespace.nspowner
      WHERE pg_namespace.nspname = 'public'
        AND pg_roles.rolname IN ('refuge_app', 'powersync_role')
    ) THEN
      ALTER SCHEMA public OWNER TO refuge_admin;
    END IF;
  ELSIF EXISTS (
    SELECT 1
    FROM pg_class
    JOIN pg_namespace ON pg_namespace.oid = pg_class.relnamespace
    JOIN pg_roles ON pg_roles.oid = pg_class.relowner
    WHERE pg_namespace.nspname = 'public'
      AND pg_class.relname = 'crud_upload_receipts'
      AND pg_roles.rolname IN ('refuge_app', 'powersync_role')
  ) OR EXISTS (
    SELECT 1
    FROM pg_namespace
    JOIN pg_roles ON pg_roles.oid = pg_namespace.nspowner
    WHERE pg_namespace.nspname = 'public'
      AND pg_roles.rolname IN ('refuge_app', 'powersync_role')
  ) THEN
    RAISE EXCEPTION
      'create NOLOGIN role refuge_admin before this script';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'powersync_role') THEN
    GRANT SELECT ON public.sanctuary_spaces TO powersync_role;
    GRANT SELECT ON public.sanctuary_reflections TO powersync_role;
    GRANT SELECT ON public.sanctuary_comments TO powersync_role;
    GRANT SELECT ON public.direct_messages TO powersync_role;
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

INSERT INTO public.sanctuary_spaces (id, slug, title, description, sort_order)
VALUES
  ('space-notes', 'notes', 'Notes', 'A shared reading table', 0),
  ('space-prayer', 'prayer', 'Prayer', 'Requests and thanks', 1),
  ('space-study', 'study', 'Study', 'Passages and questions', 2)
ON CONFLICT (id) DO NOTHING;
