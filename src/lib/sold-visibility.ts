import type { VehicleStatus } from "./vehicle-options";

export const DEFAULT_SOLD_VISIBILITY_MONTHS = 1;

/** Normalizes the configured sold-vehicle visibility window (whole months >= 0, default 1). */
export function normalizeSoldVisibilityMonths(value: number | null | undefined): number {
  if (typeof value !== "number" || !Number.isFinite(value)) {
    return DEFAULT_SOLD_VISIBILITY_MONTHS;
  }
  return Math.max(0, Math.floor(value));
}

/** Adds calendar months in UTC, clamping month-end overflow to match PostgreSQL interval math. */
export function addCalendarMonths(date: Date, months: number): Date {
  const target = new Date(date.getTime());
  const day = target.getUTCDate();
  target.setUTCMonth(target.getUTCMonth() + months);
  if (target.getUTCDate() !== day) {
    target.setUTCDate(0);
  }
  return target;
}

/** Returns the date until which a sold vehicle remains visible to the public, or null if hidden. */
export function getSoldVisibilityExpiry(
  soldAt: string | Date | null | undefined,
  visibilityMonths: number | null | undefined,
): Date | null {
  const months = normalizeSoldVisibilityMonths(visibilityMonths);
  if (months <= 0 || !soldAt) return null;
  const soldDate = soldAt instanceof Date ? soldAt : new Date(soldAt);
  if (Number.isNaN(soldDate.getTime())) return null;
  return addCalendarMonths(soldDate, months);
}

/** Returns true if a vehicle marked as sold is still within the configured public visibility window. */
export function isSoldVehicleVisible(
  soldAt: string | Date | null | undefined,
  visibilityMonths: number | null | undefined,
  now: Date = new Date(),
): boolean {
  const expiry = getSoldVisibilityExpiry(soldAt, visibilityMonths);
  if (!expiry) return false;
  return expiry.getTime() > now.getTime();
}

/** Determines whether a vehicle should be visible on the public showroom. */
export function isVehiclePubliclyVisible(
  vehicle: { status: VehicleStatus; sold_at?: string | Date | null | undefined },
  visibilityMonths: number | null | undefined,
  now: Date = new Date(),
): boolean {
  if (vehicle.status === "available" || vehicle.status === "reserved") return true;
  if (vehicle.status === "sold") return isSoldVehicleVisible(vehicle.sold_at, visibilityMonths, now);
  return false;
}
