export interface DogType {
  id: number;
  name: string;
  emoji: string;
  price: number;
  perDay: number;
  cap: number;
  durationDays: number;
}

export interface ActiveDog {
  typeId: number;
  purchasedAt: number; // ms epoch
  expiresAt: number; // ms epoch
  lastClaimAt: number; // ms epoch
  claimedTotal: number;
}

export interface GameState {
  bones: number; // spendable balance (non-withdrawable origin: initial, referrals, deposits, ads)
  warehouseBones: number; // mined bones stored in the warehouse (the only withdrawable bones)
  usdt: number;
  activeDogs: ActiveDog[];
  storageLevel: number;
  storageUpdatedAt: number;
  isAdmin: boolean;
  isBanned: boolean; // account suspended for fraud by an admin
  bannedReason: string | null;
  hasDeposited: boolean; // has at least one approved deposit
  supportContact: string; // public support contact configured by the admin (may be '')
  serverTime: number; // ms epoch from server
}

