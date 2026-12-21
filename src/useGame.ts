import { useCallback, useEffect, useRef, useState } from 'react';
import type { ActiveDog, GameState } from './types';
import { DOGS, STORAGE_LEVELS, dogByType } from './dogs';
import { supabase } from '@/lib/supabase';

const DAY_MS = 24 * 60 * 60 * 1000;
const MAX_USDT_DECIMALS = 2;

interface ServerProfile {
  id: string;
  bones: number;
  warehouse_bones: number;
  usdt: number;
  storage_level: number;
  storage_updated_at: string;
  is_admin?: boolean;
}

interface ServerActiveDog {
  id: string;
  user_id: string;
  type_id: number;
  purchased_at: string;
  expires_at: string;
  last_claim_at: string;
  claimed_total: number;
}

interface ServerDogType {
  id: number;
  name: string;
  emoji: string;
  price: number;
  per_day: number;
  cap: number;
  duration_days: number;
}

interface ServerStorageLevel {
  level: number;
  capacity: number;
  upgrade_cost: number;
}

interface GameStateResponse {
  profile: ServerProfile;
  active_dogs: ServerActiveDog[];
  dog_types: ServerDogType[];
  storage_levels: ServerStorageLevel[];
  storage_capacity: number;
  is_admin?: boolean;
  is_banned?: boolean;
  banned_reason?: string | null;
  has_deposited?: boolean;
  support_contact?: string;
  server_time: number;
}

function toEpochMs(iso: string): number {
  return new Date(iso).getTime();
}

function parseGameState(data: GameStateResponse): GameState {
  return {
    bones: data.profile.bones,
    warehouseBones: data.profile.warehouse_bones,
    usdt: Number(data.profile.usdt),
    activeDogs: (data.active_dogs || []).map((d) => ({
      typeId: d.type_id,
      purchasedAt: toEpochMs(d.purchased_at),
      expiresAt: toEpochMs(d.expires_at),
      lastClaimAt: toEpochMs(d.last_claim_at),
      claimedTotal: d.claimed_total,
    })),
    storageLevel: data.profile.storage_level,
    storageUpdatedAt: toEpochMs(data.profile.storage_updated_at),
    isAdmin: data.is_admin ?? data.profile.is_admin ?? false,
    isBanned: data.is_banned ?? false,
    bannedReason: data.banned_reason ?? null,
    hasDeposited: data.has_deposited ?? false,
    supportContact: data.support_contact ?? '',
    serverTime: data.server_time,
  };
}

const EMPTY_STATE: GameState = {
  bones: 0,
  warehouseBones: 0,
  usdt: 0,
  activeDogs: [],
  storageLevel: 0,
  storageUpdatedAt: 0,
  isAdmin: false,
  isBanned: false,
  bannedReason: null,
  hasDeposited: false,
  supportContact: '',
  serverTime: 0,
};

export const BONES_PER_USDT = 1000;
export const MIN_WITHDRAWAL_BONES = 500; // 0,5 USDT
export const MIN_DEPOSIT_USDT = 1;

export interface DogStatus {
  typeId: number;
  active: boolean;
  dog: ReturnType<typeof dogByType>;
  activeRecord?: ActiveDog;
  pending: number;
  cap: number;
  msRemaining: number;
  expired: boolean;
  capped: boolean;
  producing: boolean;
}

function computePending(d: ActiveDog, now: number): { pending: number; capped: boolean } {
  const dog = dogByType(d.typeId);
  if (!dog) return { pending: 0, capped: false };
  const since = Math.max(0, now - d.lastClaimAt);
  const produced = (dog.perDay / DAY_MS) * since;
  const pending = Math.min(dog.cap, produced);
  return { pending, capped: pending >= dog.cap };
}

export interface GameApi {
  state: GameState;
  bones: number;
  warehouseBones: number;
  usdt: number;
  isAdmin: boolean;
  isBanned: boolean;
  bannedReason: string | null;
  hasDeposited: boolean;
  supportContact: string;
  storageCapacity: number;
  storageLevel: number;
  dogStatuses: DogStatus[];
  buyDog: (typeId: number) => Promise<{ ok: boolean; error?: string }>;
  claimDog: (typeId: number) => Promise<{ ok: boolean; error?: string; claimed?: number }>;
  upgradeStorage: () => Promise<{ ok: boolean; error?: string }>;
  transferWarehouse: (amount: number) => Promise<{ ok: boolean; error?: string }>;
  loading: boolean;
  reload: () => Promise<void>;
  signOut: () => Promise<void>;
}

export function useGame(): GameApi {
  const [state, setState] = useState<GameState>(EMPTY_STATE);
  const [loading, setLoading] = useState(true);
  const stateRef = useRef(state);
  stateRef.current = state;
  const busyRef = useRef(false);

  const loadState = useCallback(async () => {
    const { data, error } = await supabase.rpc('get_game_state');
    if (error || !data) {
      setLoading(false);
      return;
    }
    setState(parseGameState(data as GameStateResponse));
    setLoading(false);
  }, []);

  useEffect(() => {
    loadState();
  }, [loadState]);

  // Tick every second for visual updates (uses server time as base + elapsed)
  const [, setTick] = useState(0);
  useEffect(() => {
    const id = setInterval(() => setTick((t) => t + 1), 1000);
    return () => clearInterval(id);
  }, []);

  const storageCapacity = STORAGE_LEVELS[state.storageLevel]?.capacity ?? 2000;

  // Use server time + elapsed since load for visual estimation
  const visualNow = state.serverTime > 0
    ? state.serverTime + (Date.now() - state.serverTime)
    : Date.now();

  const dogStatuses: DogStatus[] = DOGS.map((dog) => {
    const rec = state.activeDogs.find((a) => a.typeId === dog.id);
    const now = visualNow;
    if (!rec) {
      return { typeId: dog.id, active: false, dog, pending: 0, cap: dog.cap, msRemaining: 0, expired: false, capped: false, producing: false };
    }
    const msRemaining = Math.max(0, rec.expiresAt - now);
    const expired = msRemaining <= 0;
    const { pending, capped } = computePending(rec, now);
    return {
      typeId: dog.id,
      active: !expired,
      dog,
      activeRecord: rec,
      pending,
      cap: dog.cap,
      msRemaining,
      expired,
      capped,
      producing: !expired && !capped,
    };
  });

  const buyDog = useCallback(async (typeId: number): Promise<{ ok: boolean; error?: string }> => {
    if (busyRef.current) return { ok: false, error: 'Hay una operación en curso. Espera un momento.' };
    busyRef.current = true;
    try {
      const { data, error } = await supabase.rpc('buy_dog', { p_type_id: typeId });
      if (error) return { ok: false, error: 'Error de conexión. Inténtalo de nuevo.' };
      const result = data as { ok: boolean; error?: string };
      if (!result.ok) return { ok: false, error: result.error ?? 'No se pudo comprar.' };
      await loadState();
      return { ok: true };
    } finally {
      busyRef.current = false;
    }
  }, [loadState]);

  const claimDog = useCallback(async (typeId: number): Promise<{ ok: boolean; error?: string; claimed?: number }> => {
    if (busyRef.current) return { ok: false, error: 'Hay una operación en curso. Espera un momento.' };
    busyRef.current = true;
    try {
      const { data, error } = await supabase.rpc('claim_dog', { p_type_id: typeId });
      if (error) return { ok: false, error: 'Error de conexión. Inténtalo de nuevo.' };
      const result = data as { ok: boolean; error?: string; claimed?: number };
      if (!result.ok) return { ok: false, error: result.error ?? 'No se pudo reclamar.' };
      await loadState();
      return { ok: true, claimed: result.claimed };
    } finally {
      busyRef.current = false;
    }
  }, [loadState]);

  const upgradeStorage = useCallback(async (): Promise<{ ok: boolean; error?: string }> => {
    if (busyRef.current) return { ok: false, error: 'Hay una operación en curso. Espera un momento.' };
    busyRef.current = true;
    try {
      const { data, error } = await supabase.rpc('upgrade_storage');
      if (error) return { ok: false, error: 'Error de conexión. Inténtalo de nuevo.' };
      const result = data as { ok: boolean; error?: string };
      if (!result.ok) return { ok: false, error: result.error ?? 'No se pudo mejorar.' };
      await loadState();
      return { ok: true };
    } finally {
      busyRef.current = false;
    }
  }, [loadState]);

  const transferWarehouse = useCallback(async (amount: number): Promise<{ ok: boolean; error?: string }> => {
    if (busyRef.current) return { ok: false, error: 'Hay una operación en curso. Espera un momento.' };
    busyRef.current = true;
    try {
      const { data, error } = await supabase.rpc('transfer_warehouse_bones', { p_amount: amount });
      if (error) return { ok: false, error: 'Error de conexión. Inténtalo de nuevo.' };
      const result = data as { ok: boolean; error?: string };
      if (!result.ok) return { ok: false, error: result.error ?? 'No se pudo transferir.' };
      await loadState();
      return { ok: true };
    } finally {
      busyRef.current = false;
    }
  }, [loadState]);

  const signOut = useCallback(async () => {
    await supabase.auth.signOut();
  }, []);

  return {
    state,
    bones: state.bones,
    warehouseBones: state.warehouseBones,
    usdt: state.usdt,
    isAdmin: state.isAdmin,
    isBanned: state.isBanned,
    bannedReason: state.bannedReason,
    hasDeposited: state.hasDeposited,
    supportContact: state.supportContact,
    storageCapacity,
    storageLevel: state.storageLevel,
    dogStatuses,
    buyDog,
    claimDog,
    upgradeStorage,
    transferWarehouse,
    loading,
    reload: loadState,
    signOut,
  };
}

export function formatBones(n: number): string {
  return Math.floor(n).toLocaleString('es-ES');
}

export function formatUsdt(n: number): string {
  return n.toFixed(MAX_USDT_DECIMALS);
}

export function formatDuration(ms: number): string {
  if (ms <= 0) return 'Expirado';
  const totalSec = Math.floor(ms / 1000);
  const d = Math.floor(totalSec / 86400);
  const h = Math.floor((totalSec % 86400) / 3600);
  const m = Math.floor((totalSec % 3600) / 60);
  const s = totalSec % 60;
  if (d > 0) return `${d}d ${h}h ${m}m`;
  if (h > 0) return `${h}h ${m}m ${s}s`;
  if (m > 0) return `${m}m ${s}s`;
  return `${s}s`;
}

export function formatOffset(ms: number): string {
  if (ms <= 0) return 'Tiempo real';
  const totalSec = Math.floor(ms / 1000);
  const d = Math.floor(totalSec / 86400);
  const h = Math.floor((totalSec % 86400) / 3600);
  const m = Math.floor((totalSec % 3600) / 60);
  const parts: string[] = [];
  if (d > 0) parts.push(`${d}d`);
  if (h > 0) parts.push(`${h}h`);
  if (m > 0) parts.push(`${m}m`);
  return parts.join(' ') || '0m';
}
