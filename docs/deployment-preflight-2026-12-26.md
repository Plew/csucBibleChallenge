# December 26 deployment preflight

The user selected the existing GitHub Actions version-tag release path. No release tag was pushed and production was not changed during this preflight.

## Verified

- Remote main and the running production container both identify `10906d9c04110130d6375ad8f228c7a8dec5f124`.
- Production host: 2 logical CPUs, approximately 4 GB RAM, 2 GB unused swap, and 13 GB available disk space at inspection.
- The active SQLite database is `/rails/storage/production.sqlite3`, on `andgodsaid_storage`. The separate `andgodsaid_db` volume is mounted at `/rails/sqlite`; do not assume it holds the active database.
- Full network-isolated Docker RSpec run: **1,598 examples, zero failures, one pending**, seed 13795. The pending example is the existing GroupMessage placeholder. Repository defaults exclude slow import examples. Browser schedule-preview and Cuprite smoke examples ran.
- Full RuboCop recheck: **516 files, no offenses**.
- After formatting fixes, notification-delivery, fallback-mailer, and verse-message specs: **19 examples, zero failures**, seed 31782.
- Migration hook failure, success, destination forwarding, and missing-version checks pass. `git diff --check` passes.
- Brakeman: no scanner errors, one warning for unsupported Ruby 3.2.3. Its warning exit status is 3; this is not a clean security scan. Existing CI uses `--no-exit-on-warn`.

Private test logs remain in ignored `tmp/deployment-2026-12-26-*.log`. Tests used disposable storage with external networking disabled. RSpec's inability to write its example-status cache on the read-only source mount did not fail the suite.

## Repairs made during preflight

- The migration hook called nonexistent `./bin/kamal`. It now invokes `kamal` from PATH, matching the GitHub Actions installation. The mock-command regression test now supplies that PATH explicitly.
- Fixed the 12 array-spacing lint offenses in four files.
- Ignore generated Python bytecode from the local test harness.

## Remaining rollout work

1. Restore GitHub write authentication in this workspace. HTTPS push dry run failed for missing credentials; GitHub SSH authentication also failed. Read-only remote inspection works. No registry password is configured in this shell. Do not put tokens in this document or chat.
2. Capture the combined changes in an immutable release commit, push for CI, and inspect all required CI results, including the online importmap audit. A version-tag push automatically deploys after CI; push that only when the maintenance sequence is prepared.
3. Build and boot the production candidate image. Current tests used the development dependency image with current source mounted; they do not validate the final production image.
4. Validate the current three-web-worker/four-thread/YJIT configuration on the two-CPU host budget. Yesterday's interrupted load test used a different topology and is not candidate capacity acceptance. Follow the existing profiling evidence before another expensive burst.
5. Prepare the staffed maintenance sequence from `overnight-deployment-plan.md`: stop old web/worker writers, take and verify a fresh consistent backup, migrate the exact candidate, smoke-test, then reopen and monitor. The hook itself does not stop writers, and the Rails server entrypoint still runs `db:prepare`. A tag-triggered ordinary rolling deploy alone does not implement this maintenance sequence.
6. Replace or bypass the stale `bin/backup_prod_db` procedure: it targets `hetzprod` and `/storage/reverse`, unlike the inspected deployment. Yesterday's supplied-backup restore rehearsal remains useful evidence, but does not substitute for a fresh recovery point.
7. Confirm delivery-provider credentials and a designated test audience, then perform real-device/email smoke checks and monitor recurring jobs after rollout. Do not bulk replay historical failed notifications.

See `production-backup-rehearsal-2026-12-25.md` for the earlier restore rehearsal and the explicitly interrupted capacity test. The combined source is captured in the commit containing this preflight record, ready for the user to push main for CI. No candidate image or release digest has been produced in this preflight.
