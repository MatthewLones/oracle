# Tribe development defaults

## Local development and Apple enrollment

- Local development is the standing default. Build, test and upgrade-install on
  the connected development iPhone as part of relevant UI work. Simulator checks
  supplement physical checks. The earlier blanket testing/install pause was
  explicitly lifted on December 5, 2026.
- Apple Developer Program approval is pending. Defer paid-program enrollment
  administration, App Store Connect, TestFlight and distribution work until the
  owner explicitly resumes it. This does not block local Xcode development using
  the existing Apple Development signing setup.
- Keep local signing distinct from paid membership. iOS Developer Mode, trust and
  a valid development signature are still required; do not bypass device security.
- Preserve bundle identifier `com.evanjohnstone.myapp` and the existing local
  signing team `NC7493JR2A` for upgrades to the current iPhone. Do not switch the
  owner's app to a different identity or uninstall it to resolve installation errors.
- Before an upgrade or physical test run, take a fresh app-data backup. Compare
  journal records, profile edits, media, sidecars and saved preferences afterward.
  Preserve existing data; distinguish additive demo activity from data loss.
- Never use reset, snapshot, fixture, appearance or preference-changing launch
  arguments on the owner's existing phone. Use preservation-aware physical tests.
  Reset-enabled fixtures belong on Simulator or an explicitly isolated test app.
- Keep personal photos, recordings, reference screenshots, backups, signing files
  and test artifacts local and ignored. Never commit or upload them to GitHub.
- Continue normal additive commits on `main`, preserving the initial commit.
  GitHub CI remains manual-only; local testing does not require cloud CI.

These defaults persist until the owner changes them. Reconnect paid-program and
distribution services later without making ordinary local UI work depend on them.
