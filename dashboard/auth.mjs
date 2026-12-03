// The dashboard's one shared password, and the signed cookie that remembers it for 30 days.
// Changing the password (the DASHBOARD_PASSWORD secret) signs everyone out.
import { createHmac, timingSafeEqual } from "node:crypto";

const COOKIE = "vantage_rollout";
const DAYS = 30;

/**
 * Compares without leaking, through timing, how much of a guess was right. A guess of another
 * length is compared with the secret itself, so the time taken depends only on the secret's
 * length, never on the guess, and nothing is hashed.
 * @param {unknown} given  A header or form value: anything but a string is wrong.
 * @param {string | undefined} expected  An unset secret matches nothing.
 */
export function sameSecret(given, expected) {
  if (typeof given !== "string" || !expected) return false;
  const guess = Buffer.from(given);
  const secret = Buffer.from(expected);
  const sameLength = guess.length === secret.length;
  return timingSafeEqual(sameLength ? guess : secret, secret) && sameLength;
}

/** @param {string} password @param {number | string} expires */
const sign = (password, expires) =>
  createHmac("sha256", password).update(`vantage-rollout:${expires}`).digest("base64url");

/** @param {string} password */
export function sessionCookie(password, now = Date.now()) {
  const expires = now + DAYS * 86_400_000;
  return `${COOKIE}=${expires}.${sign(password, expires)}; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=${DAYS * 86_400}`;
}

export const signOutCookie = `${COOKIE}=; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=0`;

/** @param {string | undefined} cookieHeader @param {string | undefined} password */
export function signedIn(cookieHeader, password, now = Date.now()) {
  if (!password) return false;
  const cookie = String(cookieHeader ?? "")
    .split(/;\s*/)
    .find((c) => c.startsWith(`${COOKIE}=`));
  if (!cookie) return false;
  const [expires, mac] = cookie.slice(COOKIE.length + 1).split(".");
  if (!expires || !mac || !(Number(expires) > now)) return false;
  return sameSecret(mac, sign(password, expires));
}

/** Wrong passwords per address: after 8 in 15 minutes, sign-in waits out the rest of them. */
export function loginThrottle(limit = 8, windowMs = 15 * 60_000) {
  /** @type {Map<string, { count: number, since: number }>} */
  const failures = new Map();
  return {
    /** @param {string} address */
    blocked(address, now = Date.now()) {
      const entry = failures.get(address);
      if (entry && now - entry.since > windowMs) failures.delete(address);
      return (failures.get(address)?.count ?? 0) >= limit;
    },
    /** @param {string} address */
    failed(address, now = Date.now()) {
      const entry = failures.get(address);
      if (!entry || now - entry.since > windowMs) failures.set(address, { count: 1, since: now });
      else entry.count++;
    },
    /** @param {string} address */
    succeeded(address) {
      failures.delete(address);
    },
  };
}
