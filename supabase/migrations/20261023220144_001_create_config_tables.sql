/*
# Create configuration tables: dog_types and storage_levels

## Purpose
Store the game's static configuration (dog prices, production rates, caps,
durations, and storage capacities) in the database so they can be adjusted
without rebuilding the frontend.

## New Tables

### dog_types
- `id` (integer, primary key) — dog type identifier (1–5)
- `name` (text, not null) — display name
- `emoji` (text, not null) — emoji shown in the UI
- `price` (bigint, not null) — cost in bones to purchase
- `per_day` (integer, not null) — bones produced per day
- `cap` (integer, not null) — maximum accumulated bones before claiming
- `duration_days` (integer, not null) — how many days the dog stays active

### storage_levels
- `level` (integer, primary key) — storage level (0–4)
- `capacity` (bigint, not null) — maximum bones the storage can hold
- `upgrade_cost` (bigint, not null) — cost in bones to upgrade to this level

## Security
- RLS enabled on both tables.
- Players (authenticated) can SELECT only.
- No INSERT/UPDATE/DELETE policies for authenticated — these are admin-only tables.
- All write verbs revoked from authenticated.
- service_role retains full access for server-side admin operations.

## Initial Data
- 5 dog types matching the current dogs.ts constants.
- 5 storage levels matching the current STORAGE_LEVELS array.
*/

CREATE TABLE IF NOT EXISTS dog_types (
  id integer PRIMARY KEY,
  name text NOT NULL,
  emoji text NOT NULL,
  price bigint NOT NULL,
  per_day integer NOT NULL,
  cap integer NOT NULL,
  duration_days integer NOT NULL
);

ALTER TABLE dog_types ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON dog_types TO authenticated;

REVOKE INSERT, UPDATE, DELETE ON dog_types FROM authenticated;

DROP POLICY IF EXISTS "select_all_dog_types" ON dog_types;
CREATE POLICY "select_all_dog_types"
  ON dog_types FOR SELECT
  TO authenticated
  USING (true);

-- Insert initial dog data (idempotent via ON CONFLICT)
INSERT INTO dog_types (id, name, emoji, price, per_day, cap, duration_days) VALUES
  (1, 'Cachorro', '🐶', 1000, 160, 112, 7),
  (2, 'Sabueso', '🐕', 3000, 480, 336, 7),
  (3, 'Pastor', '🦮', 10000, 1600, 1120, 7),
  (4, 'Husky', '🐺', 25000, 4000, 2800, 7),
  (5, 'León Dorado', '🦁', 75000, 12000, 8400, 7)
ON CONFLICT (id) DO UPDATE SET
  name = EXCLUDED.name,
  emoji = EXCLUDED.emoji,
  price = EXCLUDED.price,
  per_day = EXCLUDED.per_day,
  cap = EXCLUDED.cap,
  duration_days = EXCLUDED.duration_days;

-- ── storage_levels ──────────────────────────────────────────

CREATE TABLE IF NOT EXISTS storage_levels (
  level integer PRIMARY KEY,
  capacity bigint NOT NULL,
  upgrade_cost bigint NOT NULL
);

ALTER TABLE storage_levels ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON storage_levels TO authenticated;

REVOKE INSERT, UPDATE, DELETE ON storage_levels FROM authenticated;

DROP POLICY IF EXISTS "select_all_storage_levels" ON storage_levels;
CREATE POLICY "select_all_storage_levels"
  ON storage_levels FOR SELECT
  TO authenticated
  USING (true);

INSERT INTO storage_levels (level, capacity, upgrade_cost) VALUES
  (0, 2000, 0),
  (1, 5000, 1000),
  (2, 15000, 2000),
  (3, 40000, 3000),
  (4, 100000, 4000)
ON CONFLICT (level) DO UPDATE SET
  capacity = EXCLUDED.capacity,
  upgrade_cost = EXCLUDED.upgrade_cost;
