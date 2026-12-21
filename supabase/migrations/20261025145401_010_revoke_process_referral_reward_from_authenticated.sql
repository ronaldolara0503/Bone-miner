/*
# Revoke EXECUTE on process_referral_reward from authenticated

## Purpose
process_referral_reward is an internal function called only by the
handle_new_user trigger during user registration. It should NOT be
callable by any client role. The original migration revoked EXECUTE
from PUBLIC and anon, but forgot to revoke from authenticated.

## Security
- EXECUTE revoked from authenticated (and PUBLIC, anon for safety).
- The function is only called internally by the trigger, which runs
  as SECURITY DEFINER (the function owner), not as the caller.
*/

REVOKE EXECUTE ON FUNCTION process_referral_reward(uuid) FROM authenticated;
REVOKE EXECUTE ON FUNCTION process_referral_reward(uuid) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION process_referral_reward(uuid) FROM anon;
