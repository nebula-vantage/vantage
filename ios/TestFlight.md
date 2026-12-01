# TestFlight from GitHub Actions

The [CI workflow](../.github/workflows/ci.yml) runs tests, builds the iOS app and checks the landing site on pull requests and on `main`. After both CI jobs pass on `main`, its TestFlight job signs a Release archive and uploads it to the existing Vantage app (`com.vantage.detectorprototype`). It never publishes to the App Store, submits an external beta for review, or changes tester groups.

## Set up once

1. In GitHub, go to **Settings → Environments → testflight**. Only `main` should be allowed to deploy from that environment. Do not put Apple credentials in repository-wide secrets or in files in the repository.
2. In [App Store Connect → Users and Access → Integrations](https://appstoreconnect.apple.com/access/integrations/api), create a dedicated **Team API Key** with the Developer role (which can upload builds). Save the one-time `.p8` download, Key ID and Issuer ID.
3. In Apple Developer, use an **Apple Distribution** certificate and an **App Store Connect** provisioning profile for `com.vantage.detectorprototype` that includes that certificate. Export the certificate and its private key from Keychain Access as a password-protected `.p12`. A development certificate or a cloud-managed certificate without an exportable private key won't work for this workflow.
4. Set these GitHub **environment variables** and **environment secrets**:

| Kind | Name | Value |
| --- | --- | --- |
| Variable | `APPLE_TEAM_ID` | Apple Developer team ID (`8A6WLS3YR9` for Vantage) |
| Variable | `ASC_KEY_ID` | App Store Connect API Key ID |
| Variable | `ASC_ISSUER_ID` | App Store Connect API Issuer ID |
| Secret | `ASC_PRIVATE_KEY` | Contents of the `.p8` file (not base64) |
| Secret | `IOS_DISTRIBUTION_P12_BASE64` | Base64-encoded distribution `.p12` |
| Secret | `IOS_DISTRIBUTION_P12_PASSWORD` | Password used when exporting the `.p12` |
| Secret | `IOS_APPSTORE_PROFILE_BASE64` | Base64-encoded App Store Connect `.mobileprovision` |
| Optional secret | `VANTAGE_USAGE_KEY` | Rollout dashboard ingest key embedded in the Release build. Leave empty to disable anonymous usage reporting. |

From a trusted Mac, these commands load the files directly into GitHub without printing their contents. Set the password in GitHub's UI or use the interactive `gh secret set` prompt.

```sh
gh secret set --env testflight ASC_PRIVATE_KEY < /path/to/AuthKey_KEYID.p8
base64 -i /path/to/distribution.p12 | gh secret set --env testflight IOS_DISTRIBUTION_P12_BASE64
base64 -i /path/to/Vantage.mobileprovision | gh secret set --env testflight IOS_APPSTORE_PROFILE_BASE64
gh secret set --env testflight IOS_DISTRIBUTION_P12_PASSWORD
```

## Enable and verify

Set the **repository variable** `TESTFLIGHT_ENABLED=true` after the environment is configured. Until then, ordinary CI continues and the upload job is skipped. Start the first run under **Actions → CI → Run workflow → main**, or run:

```sh
gh variable set TESTFLIGHT_ENABLED --body true
gh workflow run ci.yml --ref main
```

Watch the **Upload iOS build to TestFlight** job. Its summary reports the uploaded version and build number. Apple processes builds separately; check **App Store Connect → Vantage → TestFlight** afterward for processing, export compliance and tester access. Disable uploads by setting `TESTFLIGHT_ENABLED=false`; CI still runs.

The marketing version comes from the Xcode project. CI sets the build number to `100 + GITHUB_RUN_NUMBER`, above previous manual builds. If a run fails before uploading, retry it. If Apple already accepted that build number, dispatch a new workflow run instead. Keep any manual uploads for the same marketing version below this CI range to avoid collisions. Replace the environment secrets before the distribution certificate or profile expires.
