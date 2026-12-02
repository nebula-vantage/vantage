# Security policy

## Supported versions

Vantage ships from `main`. Security fixes go into `main` and the next
TestFlight build; older builds and branches don't get backports.

| Component | Supported |
| --- | --- |
| `main` (desktop pipeline, local web app, iPhone app source) | Yes |
| Latest TestFlight build of the iPhone app | Yes |
| Earlier TestFlight builds | No: update to the latest build |
| Landing site (`vantage-landing`) and rollout dashboard (`vantage-rollout`) as deployed | Yes |

## Reporting a vulnerability

Please don't open a public issue, pull request or discussion for a security
problem. Report it privately through GitHub instead:

1. Open the repository's [Security tab](https://github.com/nebula-vantage/vantage/security)
   and choose **Report a vulnerability**, or go straight to
   [the advisory form](https://github.com/nebula-vantage/vantage/security/advisories/new).
2. Describe the issue, the affected component and version or commit, and the
   steps to reproduce it. Include a proof of concept if you have one, using
   synthetic data rather than real recordings or accounts.

Only the maintainers and you can see the report. We aim to acknowledge it within
five business days, agree on a fix and a disclosure date with you, and credit
you in the published advisory unless you'd rather stay anonymous.

## Scope

In scope:

- The desktop pipeline and the local web app (`vantage-app`), including account
  and session handling, uploads, and what the optional AI video coach sends to
  its provider.
- The iPhone app and the VantageKit package, including local accounts, stored
  recordings and the anonymous usage reporter.
- The rollout dashboard's ingest and sign-in, and the landing site's container.
- The CI workflows and release tooling in this repository.

Out of scope: vulnerabilities in third-party services or dependencies that are
already public (report those upstream; we track them with Dependabot), social
engineering, and denial-of-service testing against the deployed services.

## Safe harbor

We won't pursue or support legal action against good-faith research that
follows this policy, avoids privacy violations and service disruption, and
gives us reasonable time to fix the issue before disclosure.
