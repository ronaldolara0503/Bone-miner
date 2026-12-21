/*
# Revoke EXECUTE on handle_new_user from all client roles

## Purpose
handle_new_user() is a trigger function called internally when a new auth.users
row is inserted. It should never be callable directly via the REST API by anon
or authenticated users. Postgres grants EXECUTE to PUBLIC by default on every
new function, so we must explicitly revoke it.

## Changes
- REVOKE EXECUTE ON FUNCTION handle_new_user() FROM PUBLIC, anon, authenticated.
- The trigger still works because it runs with the function owner's privileges.
*/
REVOKE EXECUTE ON FUNCTION handle_new_user() FROM PUBLIC, anon, authenticated;
