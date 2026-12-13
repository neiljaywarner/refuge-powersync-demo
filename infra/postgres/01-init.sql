-- Demo database for the public PowerSync stack.
-- Role passwords are the local placeholder demo-only, not a deployed secret.

CREATE ROLE powersync_role WITH LOGIN REPLICATION PASSWORD 'demo-only';
CREATE ROLE refuge_app WITH LOGIN PASSWORD 'demo-only';

CREATE DATABASE refuge_powersync OWNER refuge_app;
CREATE DATABASE powersync_storage OWNER powersync_role;

GRANT CONNECT ON DATABASE refuge_powersync TO powersync_role;
GRANT CONNECT ON DATABASE powersync_storage TO powersync_role;

\connect refuge_powersync

CREATE TABLE sanctuary_spaces (
  id TEXT PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE,
  title TEXT NOT NULL,
  description TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE sanctuary_reflections (
  id TEXT PRIMARY KEY,
  space_id TEXT NOT NULL REFERENCES sanctuary_spaces (id),
  author_id TEXT NOT NULL,
  author_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE sanctuary_comments (
  id TEXT PRIMARY KEY,
  reflection_id TEXT NOT NULL REFERENCES sanctuary_reflections (id),
  parent_comment_id TEXT REFERENCES sanctuary_comments (id),
  author_id TEXT NOT NULL,
  author_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE direct_messages (
  id TEXT PRIMARY KEY,
  sender_id TEXT NOT NULL,
  recipient_id TEXT NOT NULL,
  sender_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE app_users (
  id TEXT PRIMARY KEY,
  handle TEXT NOT NULL UNIQUE,
  display_name TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  role_label TEXT NOT NULL
);

-- Not published. POST /batch checks this table and does not create it.
-- refuge_app may SELECT and INSERT only. UPDATE, DELETE, and TRUNCATE stay
-- revoked, so a retry cannot erase a receipt and replay a committed upload.
CREATE TABLE crud_upload_receipts (
  id TEXT PRIMARY KEY,
  subject TEXT NOT NULL,
  applied INTEGER NOT NULL
);

GRANT USAGE ON SCHEMA public TO powersync_role;
GRANT SELECT ON sanctuary_spaces, sanctuary_reflections, sanctuary_comments, direct_messages
  TO powersync_role;
GRANT SELECT, INSERT, UPDATE, DELETE ON sanctuary_spaces TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON sanctuary_reflections TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON sanctuary_comments TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON direct_messages TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON app_users TO refuge_app;
GRANT SELECT, INSERT ON crud_upload_receipts TO refuge_app;
REVOKE UPDATE, DELETE, TRUNCATE ON crud_upload_receipts FROM refuge_app;
-- refuge_app owns the database. On PostgreSQL 15+ that role owns schema
-- public, so it could drop the schema and the receipt table with it.
-- The replication role owns both the table and the schema.
ALTER TABLE crud_upload_receipts OWNER TO powersync_role;
ALTER SCHEMA public OWNER TO powersync_role;

CREATE PUBLICATION powersync FOR TABLE
  sanctuary_spaces,
  sanctuary_reflections,
  sanctuary_comments,
  direct_messages;

INSERT INTO sanctuary_spaces (id, slug, title, description, sort_order)
VALUES
  ('space-notes', 'notes', 'Notes', 'A shared reading table', 0)
ON CONFLICT (id) DO NOTHING;

INSERT INTO app_users (id, handle, display_name, password_hash, role_label)
VALUES
  (
    'maya',
    'maya',
    'Maya',
    'pbkdf2-sha256$1000$ZGVtby1tYXlh$a3b7e5771a9295e9051bb637ab405e525c007650ef2476c1235312ec0eab53e8',
    'member'
  ),
  (
    'alex',
    'alex',
    'Alex',
    'pbkdf2-sha256$1000$ZGVtby1hbGV4$eba0744b47ffc5a3c24248ebd39538af6f3808a8746254a901ff49a1bbac4f9a',
    'member'
  ),
  (
    'jordan',
    'jordan',
    'Jordan',
    'pbkdf2-sha256$1000$ZGVtby1qb3JkYW4$e38e58341a0ece2aa0af51aeab21c0ad2e1f59d18733871b8963b1bd1174331d',
    'member'
  )
ON CONFLICT (id) DO NOTHING;

\connect powersync_storage

ALTER SCHEMA public OWNER TO powersync_role;
GRANT ALL ON SCHEMA public TO powersync_role;
