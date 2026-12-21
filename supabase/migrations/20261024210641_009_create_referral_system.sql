/*
# Create referral system: referral codes, referrals table, reward logic

## Purpose
Implement a server-enforced referral system where:
- Every user gets a unique 8-character referral code at registration.
- New users can register with an invite code (passed via URL ?ref=CODE).
- The inviter earns bones: 10 per referral for #1-9, 15 for #10-20, max 20 referrals.
- Maximum total reward: 9*10 + 11*15 = 90 + 165 = 255 bones.
- Rewards are credited to profiles.bones (spendable balance), not warehouse_bones.
- Each referral can only be rewarded once (unique constraint + server-side check).
- Self-referrals are blocked.
- A user can only have one inviter (unique on referred_id).

## Changes

### ALTER TABLE profiles
- Add referral_code varchar(8) UNIQUE NOT NULL (generated at registration).

### New table: referrals
- inviter_id (uuid, FK profiles) — who invited
- referred_id (uuid, FK profiles) — who was invited (UNIQUE, one inviter only)
- reward_amount (bigint) — bones awarded (0 if no reward: over limit or inviter had no code)
- rewarded (boolean, default false) — whether the reward was actually paid
- created_at (timestamp with time zone)
- PRIMARY KEY (inviter_id, referred_id) — prevents duplicate referral records
- UNIQUE (referred_id) — one inviter per user

### Rewrite handle_new_user trigger
- Generate a unique 8-char referral code for the new profile.
- Accept the invite code via raw_auth_user_meta_data ->> 'referral_code'.
- After creating the profile, if an invite code was provided:
  - Look up the inviter by referral_code.
  - Block self-referral (inviter_id = NEW.id).
  - Insert a referrals row with a PENDING status (rewarded = false).
  - The reward is processed by process_referral_reward called after profile creation.

### New function: process_referral_reward(p_referred_id uuid)
- SECURITY DEFINER, called by the trigger after profile creation.
- Looks up the pending referral for p_referred_id.
- If already rewarded -> return (idempotent).
- Counts the inviter's existing rewarded referrals.
- If count >= 20 -> mark as rewarded with 0 amount (no more rewards).
- Calculate reward: 10 for #1-9, 15 for #10-20.
- Atomically: lock inviter profile FOR UPDATE, add reward to bones, mark
  referral as rewarded=true, log operation.

### New function: get_referral_data()
- SECURITY DEFINER, returns jsonb with the user's referral code, link,
  referral stats (total, rewarded count, bones earned), next reward amount,
  and reward history.

## Security
- referral_code on profiles: readable by the owner only (existing RLS).
- referrals table: RLS enabled, owner (inviter) can SELECT their referrals.
- process_referral_reward: SECURITY DEFINER, revoked from PUBLIC/anon, not
  callable by clients — only by the trigger.
- get_referral_data: SECURITY DEFINER, granted to authenticated.
- All reward calculations done server-side; client never supplies amounts.
- UNIQUE constraints prevent duplicate referrals and double-rewards.
*/

-- ── Add referral_code to profiles ───────────────────────────

ALTER TABLE profiles ADD COLUMN IF NOT EXISTS referral_code varchar(8) UNIQUE NOT NULL DEFAULT '';

-- Backfill existing profiles with a code if empty
UPDATE profiles
SET referral_code = upper(substr(md5(random()::text || id::text), 1, 8))
WHERE referral_code = '' OR referral_code IS NULL;

-- ── referrals table ─────────────────────────────────────────

CREATE TABLE IF NOT EXISTS referrals (
  inviter_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  referred_id uuid NOT NULL REFERENCES profiles(id) ON DELETE CASCADE,
  reward_amount bigint NOT NULL DEFAULT 0,
  rewarded boolean NOT NULL DEFAULT false,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  PRIMARY KEY (inviter_id, referred_id),
  UNIQUE (referred_id)
);

ALTER TABLE referrals ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON referrals TO authenticated;

DROP POLICY IF EXISTS "select_own_referrals_as_inviter" ON referrals;
CREATE POLICY "select_own_referrals_as_inviter"
  ON referrals FOR SELECT
  TO authenticated
  USING (auth.uid() = inviter_id);

CREATE INDEX IF NOT EXISTS idx_referrals_inviter_id ON referrals(inviter_id, rewarded);

-- ── process_referral_reward (internal, not callable by clients) ──

CREATE OR REPLACE FUNCTION process_referral_reward(p_referred_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_referral referrals%ROWTYPE;
  v_inviter_bones bigint;
  v_rewarded_count integer;
  v_reward bigint;
BEGIN
  -- Lock the referral row to prevent concurrent processing
  SELECT * INTO v_referral
  FROM referrals
  WHERE referred_id = p_referred_id
  FOR UPDATE;

  -- No referral record -> nothing to do
  IF NOT FOUND THEN
    RETURN;
  END IF;

  -- Already rewarded -> idempotent return
  IF v_referral.rewarded THEN
    RETURN;
  END IF;

  -- Count the inviter's already-rewarded referrals
  SELECT count(*) INTO v_rewarded_count
  FROM referrals
  WHERE inviter_id = v_referral.inviter_id AND rewarded = true;

  -- Over the 20-referral limit -> no reward
  IF v_rewarded_count >= 20 THEN
    UPDATE referrals
    SET rewarded = true, reward_amount = 0
    WHERE referred_id = p_referred_id;
    RETURN;
  END IF;

  -- Calculate reward: 10 for #1-9, 15 for #10-20
  v_reward := CASE WHEN v_rewarded_count < 9 THEN 10 ELSE 15 END;

  -- Lock inviter profile and credit reward to spendable bones
  SELECT bones INTO v_inviter_bones
  FROM profiles WHERE id = v_referral.inviter_id
  FOR UPDATE;

  UPDATE profiles
  SET bones = bones + v_reward
  WHERE id = v_referral.inviter_id;

  -- Mark referral as rewarded
  UPDATE referrals
  SET rewarded = true, reward_amount = v_reward
  WHERE referred_id = p_referred_id;

  -- Log the operation
  INSERT INTO operation_log (user_id, operation, amount)
  VALUES (v_referral.inviter_id, 'referral_reward', v_reward);
END;
$$;

REVOKE EXECUTE ON FUNCTION process_referral_reward(uuid) FROM PUBLIC, anon;
-- Not granted to authenticated — only called internally by the trigger.

-- ── Rewrite handle_new_user to generate referral code and process invites ──

CREATE OR REPLACE FUNCTION handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_referral_code text;
  v_invite_code text;
  v_inviter_id uuid;
  v_code_exists integer;
  v_attempts integer := 0;
BEGIN
  -- Generate a unique 8-char referral code
  LOOP
    v_referral_code := upper(substr(md5(random()::text || NEW.id::text), 1, 8));
    SELECT 1 INTO v_code_exists FROM profiles WHERE referral_code = v_referral_code;
    EXIT WHEN v_code_exists IS NULL;
    v_attempts := v_attempts + 1;
    IF v_attempts > 10 THEN
      v_referral_code := upper(substr(md5(NEW.id::text || now()::text), 1, 12));
      EXIT;
    END IF;
  END LOOP;

  -- Create the profile with the referral code
  INSERT INTO profiles (id, referral_code)
  VALUES (NEW.id, v_referral_code);

  -- Check for an invite code in the signup metadata
  v_invite_code := NEW.raw_user_meta_data ->> 'referral_code';

  IF v_invite_code IS NOT NULL AND v_invite_code != '' THEN
    -- Look up the inviter by referral code
    SELECT id INTO v_inviter_id FROM profiles WHERE referral_code = upper(v_invite_code);

    -- Block self-referral and non-existent codes
    IF v_inviter_id IS NOT NULL AND v_inviter_id != NEW.id THEN
      -- Insert pending referral record (unique constraint protects against dupes)
      INSERT INTO referrals (inviter_id, referred_id, rewarded, reward_amount)
      VALUES (v_inviter_id, NEW.id, false, 0)
      ON CONFLICT (referred_id) DO NOTHING;

      -- Process the reward atomically
      PERFORM process_referral_reward(NEW.id);
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

-- ── get_referral_data() ─────────────────────────────────────

CREATE OR REPLACE FUNCTION get_referral_data()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_code text;
  v_total integer;
  v_rewarded_count integer;
  v_bones_earned bigint;
  v_next_reward bigint;
  v_history jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Not authenticated';
  END IF;

  SELECT referral_code INTO v_code FROM profiles WHERE id = v_uid;
  IF v_code IS NULL THEN
    RAISE EXCEPTION 'Profile not found';
  END IF;

  SELECT count(*) INTO v_total
  FROM referrals WHERE inviter_id = v_uid;

  SELECT count(*) INTO v_rewarded_count
  FROM referrals WHERE inviter_id = v_uid AND rewarded = true;

  SELECT COALESCE(sum(reward_amount), 0) INTO v_bones_earned
  FROM referrals WHERE inviter_id = v_uid AND rewarded = true;

  -- Next reward: 10 if < 9 rewarded, 15 if 9-19, 0 if >= 20
  v_next_reward := CASE
    WHEN v_rewarded_count >= 20 THEN 0
    WHEN v_rewarded_count < 9 THEN 10
    ELSE 15
  END;

  SELECT jsonb_agg(jsonb_build_object(
    'referred_id', r.referred_id,
    'reward_amount', r.reward_amount,
    'rewarded', r.rewarded,
    'created_at', r.created_at
  ) ORDER BY r.created_at DESC) INTO v_history
  FROM referrals r
  WHERE r.inviter_id = v_uid;

  RETURN jsonb_build_object(
    'referral_code', v_code,
    'total_referrals', v_total,
    'rewarded_count', v_rewarded_count,
    'bones_earned', v_bones_earned,
    'next_reward', v_next_reward,
    'max_referrals', 20,
    'max_bones', 255,
    'history', COALESCE(v_history, '[]'::jsonb)
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION get_referral_data() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION get_referral_data() TO authenticated;
