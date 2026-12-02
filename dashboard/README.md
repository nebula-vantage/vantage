# Rollout dashboard

How the TestFlight rollout is going, by week: the iPhone app's anonymous usage events
(`UsageReporter`, see [ios/README.md](../ios/README.md#usage-reporting)) come in at
`POST /api/ingest`, and the dashboard shows them behind one team password.

Live at **https://vantage-rollout.fly.dev** (Fly app `vantage-rollout`, Toronto). Sign in with the
team password; Peter shares it.

Plain Node (24 or later): its own HTTP server and SQLite, no npm packages, no build step.

## What it shows

People play a few times a week at most, so everything is by week (Monday to Sunday, Toronto
time). A phone is active on a day it opened the app.

- **Overview**: WAU (people active in the last 7 days, against the 7 before), MAU (28 days),
  stickiness (WAU ÷ MAU), weekly retention (of the people active the week before last, the share
  back last week), installs, activation (analyzed a game), W1 and W4 retention, the
  quick ratio ((new + resurrected) ÷ churned, last whole week), and sessions per active person.
  Then active people by week, split into new (first week), current (also active the week before),
  reactivated (back after 1 to 3 weeks away) and resurrected (back after longer); retention by
  install week (W1, W2, W4, W8: back in that week after the install week, or in it or later),
  counted only for weeks that are over; weeks active in the last 4 or 8 seven-day stretches; the
  install weeks table; and weekly growth accounting (new, retained, resurrected, churned).
- **Features**: every event that isn't the app opening or closing is a feature. For each, the
  share of the last 7 days' active people who used it, people and uses, how many of those who used
  it one week did again the next (pooled over the last 4 whole weeks), and people and uses by
  week. A new event the app sends shows up here by itself; give it words in `public/format.js`.
- **Rollout**: installs by week, how far people get (an account, a game added, a game analyzed,
  back another week) overall and by install week, and builds, phones and iOS versions.
- **Users**: each phone, anonymous, with when it was last active and how many weeks it was.

The definitions live in [`metrics.mjs`](metrics.mjs) and are checked against hand-worked cases in
[`test/metrics.test.mjs`](test/metrics.test.mjs).

## Ingest

```
POST /api/ingest
x-vantage-key: <INGEST_KEY>
{"events": [{"id": "…", "name": "game_opened", "ts": "2026-12-01T17:20:00Z", "install_id": "…",
  "session_id": "…", "app_version": "0.3.1", "build": "9", "os_version": "iOS 26.1",
  "device": "iPhone18,1", "env": "testflight", "duration_s": 12.5, "props": {"rate": "1.5×"}}]}
```

At most 100 events a batch. It answers `{accepted, duplicates, rejected, ignored}`: an event's
`id` is kept once, so a resent batch is safe; events with a bad name or a time more than 45 days
back or a day ahead are rejected; and `debug` and `simulator` events are ignored, so only
TestFlight and App Store use is kept. A wrong or missing key gets 401.

## Run it locally

```sh
cd dashboard
INGEST_KEY=local DASHBOARD_PASSWORD=local node server.mjs   # http://localhost:8080, data in data/
node --test test/*.test.mjs                                  # also part of scripts/test.sh
```

## Deploy

```sh
cd dashboard
fly deploy --ha=false   # one machine: the SQLite file lives on its volume
```

The data is `/data/rollout.db` on the `rollout_data` volume, which Fly snapshots daily. The
machine sleeps when no one uses it and wakes on the next request, an app's batch included.
Secrets (Fly secrets, never in the repository): `INGEST_KEY`, which the TestFlight build sends,
and `DASHBOARD_PASSWORD`. Changing the password signs everyone out.

To remove a test phone's events (hover its name on the Users tab for its install ID, or read
`usage.installID` in the app's `UserDefaults`):

```sh
fly ssh console -a vantage-rollout -C "setpriv --reuid=node --regid=node --init-groups node scripts/delete-install.mjs <install_id>"
```

To look at the data yourself: `fly ssh sftp get /data/rollout.db -a vantage-rollout`.
Trailing spaces on purpose, to fail the pre-commit check.   

