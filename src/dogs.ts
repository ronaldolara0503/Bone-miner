import type { DogType } from './types';

// Per-day production values. Cap = 0.7 days of production (rounded).
// Weekly profit scale decided by Ronaldo (2026-11-01): 7%, 8%, 9%, 10%, 11%
// from dog #1 to #5. Daily production is rounded to the nearest integer,
// so the real weekly profit stays within ±0.1 points of the target.
export const DOGS: DogType[] = [
  { id: 1, name: 'Cachorro', emoji: '🐶', price: 1000, perDay: 153, cap: 107, durationDays: 7 },
  { id: 2, name: 'Sabueso', emoji: '🐕', price: 3000, perDay: 463, cap: 324, durationDays: 7 },
  { id: 3, name: 'Pastor', emoji: '🦮', price: 10000, perDay: 1557, cap: 1090, durationDays: 7 },
  { id: 4, name: 'Husky', emoji: '🐺', price: 25000, perDay: 3929, cap: 2750, durationDays: 7 },
  { id: 5, name: 'León Dorado', emoji: '🦁', price: 75000, perDay: 11893, cap: 8325, durationDays: 7 },
];

export const STORAGE_LEVELS = [
  { capacity: 2000, upgradeCost: 0 }, // nivel 1 (inicial)
  { capacity: 5000, upgradeCost: 1000 }, // nivel 2
  { capacity: 15000, upgradeCost: 2000 }, // nivel 3
  { capacity: 40000, upgradeCost: 3000 }, // nivel 4
  { capacity: 100000, upgradeCost: 4000 }, // nivel 5
];

export function dogByType(typeId: number): DogType | undefined {
  return DOGS.find((d) => d.id === typeId);
}
