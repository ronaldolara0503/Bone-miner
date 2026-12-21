/*
# Revoke anon access from all game tables

## Purpose
Remove default INSERT/UPDATE/DELETE grants that Postgres gives to the anon
role on every new table. RLS already blocks anon (no policies exist for it),
but revoking the grants adds defense in depth — anon cannot even reach the
tables through the Data API.

## Changes
- REVOKE INSERT, UPDATE, DELETE FROM anon on all five game tables.
- Also REVOKE SELECT FROM anon — the game requires authentication, so anon
  has no business reading any table.
*/
REVOKE SELECT, INSERT, UPDATE, DELETE ON profiles FROM anon;
REVOKE SELECT, INSERT, UPDATE, DELETE ON active_dogs FROM anon;
REVOKE SELECT, INSERT, UPDATE, DELETE ON dog_types FROM anon;
REVOKE SELECT, INSERT, UPDATE, DELETE ON storage_levels FROM anon;
REVOKE SELECT, INSERT, UPDATE, DELETE ON operation_log FROM anon;
