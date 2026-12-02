# Web app browser tests

Playwright tests that drive the desktop web app (`vantage-app`) in Chromium, the way a
player would. Each run starts the app from this checkout on an empty, temporary game
library, so the tests never touch your own games.

| Test | What it checks |
| --- | --- |
| Account | Creating the library's account signs you in, and a reload keeps you signed in. |
| Sample game | The overview, the 3D replay (view switch, play, pause) and the coaching panel's suggested question all work. |
| Accessibility | axe finds no serious or critical WCAG 2.1 A/AA violation on the library, the sample game's three views or the account page. |
| Phone width | At 390 px no screen scrolls sideways, and the initials-only account button still has a name for screen readers. |

Every test also fails on a console error or warning, an uncaught page error, or a failed or
4xx/5xx request.

## Run them

From this folder, after `uv sync --locked` at the repository root:

```sh
npm ci
npx playwright install chromium
npx playwright test
```

Set `VANTAGE_E2E_PORT` if port 8799 is taken. CI runs the same tests in the
"Web app browser tests" job and keeps traces of failures as an artifact.
