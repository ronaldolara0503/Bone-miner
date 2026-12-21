/*
# Create user tables: profiles, active_dogs, operation_log

## Purpose
Store per-player game state (bones balance, storage level), purchased dogs,
and an audit log of all economic operations.

## New Tables

### profiles
- `id` (uuid, primary key, references auth.users) — links to Supabase auth
- `bones` (bigint, not null, default 10000) — current bone balance
- `usdt` (numeric, not null, default 0) — demo USDT balance (not used yet)
- `storage_level` (integer, not null, default 0) — current storage level (0–4)
- `storage_updated_at` (timestamptz, default now()) — last upgrade timestamp
- `created_at` (timestamptz, default now())

### active_dogs
- `id` (uuid, primary key) — row identifier
- `user_id` (uuid, not null, references profiles) — owner
- `type_id` (integer, not null, references dog_types) — which dog type
- `purchased_at` (timestamptz, not null, default now()) — purchase time
- `expires_at` (timestamptz, not null) — when the dog expires
- `last_claim_at` (timestamptz, not null, default now()) — last claim time
- `claimed_total` (bigint, not null, default 0) — total bones claimed from this dog
- Unique constraint on (user_id, type_id) to prevent duplicate active dogs

### operation_log
- `id` (uuid, primary key)
- `user_id` (uuid, not null, references profiles) — who performed the operation
- `operation` (text, not null) — 'buy', 'claim', or 'upgrade'
- `type_id` (integer) — dog type involved (null for storage upgrades)
- `amount` (bigint, not null) — bones involved in the operation
- `created_at` (timestamptz, default now())

## Security
- RLS enabled on all three tables.
- profiles: authenticated can SELECT only their own row. No direct INSERT/UPDATE/DELETE.
- active_dogs: authenticated can SELECT only their own rows. No direct INSERT/UPDATE/DELETE.
- operation_log: authenticated can SELECT only their own rows. No direct INSERT/UPDATE/DELETE.
- All mutations go through SECURITY DEFINER functions (created in a later migration).
- service_role granted full access for server-side operations.
*/

-- ── profiles ────────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS profiles (
  id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  bones bigint NOT NULL DEFAULT 10000,
  usdt numeric NOT NULL DEFAULT 0,
  storage_level integer NOT NULL DEFAULT 0,
  storage_updated_at timestamptz NOT NULL DEFAULT now(),
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE profiles ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON profiles TO authenticated;

REVOKE INSERT, UPDATE, DELETE ON profiles FROM authenticated;

DROP POLICY IF EXISTS "select_own_profile" ON profiles;
CREATE POLICY "select_own_profile"
  ON profiles FOR SELECT
  TO authenticated
  USING (auth.uid() = id);

-- ── active_dogs ─────────────────────────────────────────────

CREATE TABLE IF NOT EXISTS active_dogs (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  type_id integer NOT NULL REFERENCES dog_types(id),
  purchased_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL,
  last_claim_at timestamptz NOT NULL DEFAULT now(),
  claimed_total bigint NOT NULL DEFAULT 0,
  UNIQUE(user_id, type_id)
);

ALTER TABLE active_dogs ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON active_dogs TO authenticated;

REVOKE INSERT, UPDATE, DELETE ON active_dogs FROM authenticated;

DROP POLICY IF EXISTS "select_own_dogs" ON active_dogs;
CREATE POLICY "select_own_dogs"
  ON active_dogs FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id);

-- Index for fast lookup by user
CREATE INDEX IF NOT EXISTS idx_active_dogs_user_id ON active_dogs(user_id);

-- ── operation_log ───────────────────────────────────────────

CREATE TABLE IF NOT EXISTS operation_log (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  operation text NOT NULL,
  type_id integer REFERENCES dog_types(id),
  amount bigint NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE operation_log ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON operation_log TO authenticated;

REVOKE INSERT, UPDATE, DELETE ON operation_log FROM authenticated;

DROP POLICY IF EXISTS "select_own_operations" ON operation_log;
CREATE POLICY "select_own_operations"
  ON operation_log FOR SELECT
  TO authenticated
  USING (auth.uid() = user_id);

CREATE INDEX IF NOT EXISTS idx_operation_log_user_id ON operation_log(user_id, created_at);
