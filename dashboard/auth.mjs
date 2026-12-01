// The dashboard's one shared password, and the signed cookie that remembers it for 30 days.
// Changing the password (the DASHBOARD_PASSWORD secret) signs everyone out.
import { createHash, createHmac, timingSafeEqual } from "node:crypto";

const COOKIE = "vantage_rollout";
const DAYS = 30;

const digest = (text) => createHash("sha256").update(String(text)).digest();
/** Compares without leaking, through timing, how much of a guess was right. */
export const sameSecret = (given, expected) =>
  typeof given === "string" && Boolean(expected) && timingSafeEqual(digest(given), digest(expected));

const sign = (password, expires) =>
  createHmac("sha256", password).update(`vantage-rollout:${expires}`).digest("base64url");

export function sessionCookie(password, now = Date.now()) {
  const expires = now + DAYS * 86_400_000;
  return `${COOKIE}=${expires}.${sign(password, expires)}; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=${DAYS * 86_400}`;
}

export const signOutCookie = `${COOKIE}=; Path=/; HttpOnly; Secure; SameSite=Lax; Max-Age=0`;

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
  const failures = new Map();
  return {
    blocked(address, now = Date.now()) {
      const entry = failures.get(address);
      if (entry && now - entry.since > windowMs) failures.delete(address);
      return (failures.get(address)?.count ?? 0) >= limit;
    },
    failed(address, now = Date.now()) {
      const entry = failures.get(address);
      if (!entry || now - entry.since > windowMs) failures.set(address, { count: 1, since: now });
      else entry.count++;
    },
    succeeded(address) {
      failures.delete(address);
    },
  };
}
