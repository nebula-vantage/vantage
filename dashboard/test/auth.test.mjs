// The shared-password checks on their own: comparing a guess with a secret, and the signed
// session cookie that remembers a correct password for 30 days.
import assert from "node:assert/strict";
import { test } from "node:test";
import { loginThrottle, sameSecret, sessionCookie, signedIn, signOutCookie } from "../auth.mjs";

const day = 86_400_000;
/** The `name=value` part of a Set-Cookie header, as a browser sends it back. @param {string} header */
const sent = (header) => header.split(";")[0];

test("a guess matches only the exact secret", () => {
  assert.equal(sameSecret("hunter22", "hunter22"), true);
  assert.equal(sameSecret("hunter23", "hunter22"), false, "same length, one character off");
  assert.equal(sameSecret("hunter2", "hunter22"), false, "a prefix of the secret");
  assert.equal(sameSecret("hunter222", "hunter22"), false, "the secret and more");
  assert.equal(sameSecret("", "hunter22"), false);
  assert.equal(sameSecret("pässwörd", "pässwörd"), true);
  assert.equal(sameSecret("passwörd", "pässword"), false, "same number of bytes, different characters");
});

test("only a string can match, and an unset secret matches nothing", () => {
  for (const given of [undefined, null, 22, ["hunter22"], { toString: () => "hunter22" }]) {
    assert.equal(sameSecret(given, "hunter22"), false, `given ${String(given)}`);
  }
  assert.equal(sameSecret("", ""), false);
  assert.equal(sameSecret("anything", undefined), false);
});

test("the session cookie signs in until it expires", () => {
  const now = Date.UTC(2026, 11, 2);
  const cookie = sent(sessionCookie("hunter22", now));
  assert.equal(signedIn(cookie, "hunter22", now + 1000), true);
  assert.equal(signedIn(`theme=dark; ${cookie}`, "hunter22", now + 1000), true, "among other cookies");
  assert.equal(signedIn(cookie, "hunter22", now + 29 * day), true);
  assert.equal(signedIn(cookie, "hunter22", now + 31 * day), false, "after 30 days");
});

test("a changed password, an edited cookie or no cookie doesn't sign in", () => {
  const now = Date.UTC(2026, 11, 2);
  const cookie = sent(sessionCookie("hunter22", now));
  assert.equal(signedIn(cookie, "a-new-password", now), false, "changing the password signs everyone out");
  const [name, value] = cookie.split("=");
  const [expires, mac] = value.split(".");
  assert.equal(signedIn(`${name}=${Number(expires) + 365 * day}.${mac}`, "hunter22", now), false, "a later expiry");
  assert.equal(signedIn(`${name}=${expires}.${mac.slice(1)}x`, "hunter22", now), false, "an edited signature");
  assert.equal(signedIn(`${name}=${expires}`, "hunter22", now), false, "no signature");
  assert.equal(signedIn(sent(signOutCookie), "hunter22", now), false);
  assert.equal(signedIn(undefined, "hunter22", now), false);
  assert.equal(signedIn(cookie, undefined, now), false, "with no password set, nobody is signed in");
});

test("eight wrong passwords from one address make it wait out the 15 minutes", () => {
  const throttle = loginThrottle();
  const now = Date.UTC(2026, 11, 2);
  for (let i = 0; i < 7; i++) throttle.failed("10.0.0.1", now);
  assert.equal(throttle.blocked("10.0.0.1", now), false);
  throttle.failed("10.0.0.1", now);
  assert.equal(throttle.blocked("10.0.0.1", now + 60_000), true);
  assert.equal(throttle.blocked("10.0.0.2", now + 60_000), false, "other addresses can still sign in");
  assert.equal(throttle.blocked("10.0.0.1", now + 16 * 60_000), false, "after the 15 minutes");
  for (let i = 0; i < 8; i++) throttle.failed("10.0.0.3", now);
  throttle.succeeded("10.0.0.3");
  assert.equal(throttle.blocked("10.0.0.3", now), false, "a correct password clears the count");
});
