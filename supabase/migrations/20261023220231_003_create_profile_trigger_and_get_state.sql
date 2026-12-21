/*
# Create auto-profile trigger and get_game_state function

## Purpose
1. Automatically create a profile row when a new user signs up, so every
   new account starts with 10,000 bones, 0 USDT, and storage level 0.
2. Provide a single RPC function the client can call to load the full game
   state in one round-trip, including the server's current time for
   production calculations.

## Changes

### Trigger: handle_new_user
- AFTER INSERT on auth.users
- Calls a SECURITY DEFINER function that inserts a row into profiles
  with the user's UUID and default starting values.

### Function: get_game_state()
- SECURITY DEFINER, returns jsonb
- Returns the player's profile, active dogs, dog types, storage levels,
  current storage capacity, and server time (epoch ms) in one call.

## Security
- The trigger function is SECURITY DEFINER with search_path = public.
- EXECUTE revoked from PUBLIC and anon; granted to authenticated only for get_game_state.
*/

-- ── Auto-profile trigger ────────────────────────────────────

CREATE OR REPLACE FUNCTION handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  INSERT INTO profiles (id) VALUES (NEW.id);
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION handle_new_user();

-- ── get_game_state() ────────────────────────────────────────

CREATE OR REPLACE FUNCTION get_game_state()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_profile jsonb;
  v_dogs jsonb;
  v_dog_types jsonb;
  v_storage_levels jsonb;
  v_capacity bigint;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT to_jsonb(p) INTO v_profile
  FROM profiles p
  WHERE p.id = v_uid;

  IF v_profile IS NULL THEN
    INSERT INTO profiles (id) VALUES (v_uid) ON CONFLICT DO NOTHING;
    SELECT to_jsonb(p) INTO v_profile
    FROM profiles p
    WHERE p.id = v_uid;
  END IF;

  SELECT jsonb_agg(to_jsonb(d)) INTO v_dogs
  FROM active_dogs d
  WHERE d.user_id = v_uid;

  SELECT jsonb_agg(to_jsonb(t) ORDER BY t.id) INTO v_dog_types
  FROM dog_types t;

  SELECT jsonb_agg(to_jsonb(s) ORDER BY s.level) INTO v_storage_levels
  FROM storage_levels s;

  SELECT sl.capacity INTO v_capacity
  FROM storage_levels sl
  WHERE sl.level = (v_profile->>'storage_level')::int;

  RETURN jsonb_build_object(
    'profile', v_profile,
    'active_dogs', COALESCE(v_dogs, '[]'::jsonb),
    'dog_types', COALESCE(v_dog_types, '[]'::jsonb),
    'storage_levels', COALESCE(v_storage_levels, '[]'::jsonb),
    'storage_capacity', v_capacity,
    'server_time', extract(epoch from now()) * 1000
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_game_state() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_game_state() TO authenticated;
