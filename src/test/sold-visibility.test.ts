import { describe, expect, it } from "vitest";
import {
  DEFAULT_SOLD_VISIBILITY_MONTHS,
  getSoldVisibilityExpiry,
  isSoldVehicleVisible,
  isVehiclePubliclyVisible,
  normalizeSoldVisibilityMonths,
} from "@/lib/sold-visibility";

describe("sold vehicle visibility", () => {
  it("defaults visibility months to 1 and normalizes invalid values", () => {
    expect(DEFAULT_SOLD_VISIBILITY_MONTHS).toBe(1);
    expect(normalizeSoldVisibilityMonths(undefined)).toBe(1);
    expect(normalizeSoldVisibilityMonths(null)).toBe(1);
    expect(normalizeSoldVisibilityMonths(Number.NaN)).toBe(1);
    expect(normalizeSoldVisibilityMonths(-3)).toBe(0);
    expect(normalizeSoldVisibilityMonths(0)).toBe(0);
    expect(normalizeSoldVisibilityMonths(3.9)).toBe(3);
  });

  it("keeps sold vehicles visible for 1 month by default and hides after expiry", () => {
    const soldAt = "2026-06-15T12:00:00Z";
    expect(isSoldVehicleVisible(soldAt, undefined, new Date("2026-07-14T12:00:00Z"))).toBe(true);
    expect(isSoldVehicleVisible(soldAt, undefined, new Date("2026-07-15T11:59:59Z"))).toBe(true);
    expect(isSoldVehicleVisible(soldAt, undefined, new Date("2026-07-15T12:00:00Z"))).toBe(false);
  });

  it("supports admin-configured durations and 0 months immediate hiding", () => {
    const soldAt = "2026-03-10T10:00:00Z";
    expect(isSoldVehicleVisible(soldAt, 0, new Date("2026-03-10T10:00:01Z"))).toBe(false);
    expect(isSoldVehicleVisible(soldAt, 3, new Date("2026-06-09T10:00:00Z"))).toBe(true);
    expect(isSoldVehicleVisible(soldAt, 3, new Date("2026-06-10T10:00:01Z"))).toBe(false);
  });

  it("clamps month-end dates consistently with PostgreSQL calendar months", () => {
    const expiry = getSoldVisibilityExpiry("2026-01-31T12:00:00Z", 1);
    expect(expiry?.toISOString()).toBe("2026-02-28T12:00:00.000Z");
  });

  it("hides sold vehicles with missing or invalid sold_at timestamps", () => {
    expect(isSoldVehicleVisible(null, 1)).toBe(false);
    expect(isSoldVehicleVisible("", 1)).toBe(false);
    expect(isSoldVehicleVisible("not-a-date", 1)).toBe(false);
  });

  it("evaluates public visibility across all vehicle statuses", () => {
    const now = new Date("2026-07-01T00:00:00Z");
    expect(isVehiclePubliclyVisible({ status: "available" }, 1, now)).toBe(true);
    expect(isVehiclePubliclyVisible({ status: "reserved" }, 1, now)).toBe(true);
    expect(isVehiclePubliclyVisible({ status: "sold", sold_at: "2026-06-20T00:00:00Z" }, 1, now)).toBe(true);
    expect(isVehiclePubliclyVisible({ status: "sold", sold_at: "2026-05-20T00:00:00Z" }, 1, now)).toBe(false);
    expect(isVehiclePubliclyVisible({ status: "sold", sold_at: "2026-05-20T00:00:00Z" }, 2, now)).toBe(true);
    expect(isVehiclePubliclyVisible({ status: "draft" }, 1, now)).toBe(false);
    expect(isVehiclePubliclyVisible({ status: "withdrawn" }, 1, now)).toBe(false);
    expect(isVehiclePubliclyVisible({ status: "archived" }, 1, now)).toBe(false);
  });
});
