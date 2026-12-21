/*
# Change initial bones balance from 10,000 to 100

## Purpose
New accounts should start with 100 bones instead of 10,000. This makes the
early game more strategic — players must save before buying their first dog.

## Changes
1. ALTER TABLE profiles ALTER COLUMN bones SET DEFAULT 100
2. Update handle_new_user() to explicitly insert 100 bones (belt and suspenders
   — even if the default changes again in the future, the trigger function
   controls the starting value).

## Security
- handle_new_user() remains SECURITY DEFINER with SET search_path = public.
- EXECUTE remains revoked from PUBLIC, anon, and authenticated.
- No RLS or grant changes — existing policies are unaffected.
- Existing profiles are NOT modified — only new accounts get 100 bones.
*/

ALTER TABLE profiles ALTER COLUMN bones SET DEFAULT 100;

CREATE OR REPLACE FUNCTION handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
BEGIN
  INSERT INTO profiles (id, bones) VALUES (NEW.id, 100);
  RETURN NEW;
END;
$$;

-- Re-revoke EXECUTE since CREATE OR REPLACE resets grants
REVOKE EXECUTE ON FUNCTION handle_new_user() FROM PUBLIC, anon, authenticated;
