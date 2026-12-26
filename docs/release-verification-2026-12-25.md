# Follow-up verification — 2026-12-25

Reviewed the current combined, uncommitted changes after the Gemini pass. This is local verification, not a production deployment approval or a 400-user load test.

## Additional fixes

- Invalid push-subscription rotation no longer deletes a working endpoint. Rotation is transactional and can replace an existing device at the account device limit.
- The notification test endpoint requires the current browser's device cookie; it cannot silently test an unrelated device on the account.
- Removed the misleading top-level `queue:` database entry. Solid Queue intentionally continues using the primary database and its existing queue tables. No queued jobs are moved or discarded.
- Personal/group/sprint history graphs now share calendar-day aggregation: all scheduled chapters must be read before a day is complete, schedule gaps do not distort the graph width, and late catch-up retains freeze protection.
- Parameterized the legacy leaderboard SQL, including its LIMIT, removing all four remaining SQL-injection scanner warnings.
- Replaced obsolete SSO documentation that advertised a default test secret and wildcard iframe embedding. The guide now describes approvals, exact callbacks, audience claims, scoped campus identities, and linking existing accounts.

Regression coverage was added for invalid rotation preserving a subscription, cross-account endpoint claims, private-network endpoints, duplicate delivery jobs/reservations, temporary failures and retries, opt-outs after scheduling, expired work, device ownership changes, provider authorization/expiration/timeouts, stored invalid endpoints, campus account claims, unapproved campuses, wrong JWT audiences, multi-chapter graph days, and freeze protection after catch-up.

## Verification evidence

- Full Docker RSpec suite after push/graph/regression changes: **1,571 examples, 0 failures, 1 pending** (existing GroupMessage placeholder), seed 1969. The suite excludes examples tagged `slow` by repository configuration.
- After the final SQL parameterization: all **18 UserLeaderboard examples passed**, seed 39176.
- Targeted RuboCop: six changed/new implementation and test files passed. `git diff --check` passed. This is not a claim that repository-wide lint has passed.
- Final Brakeman: **one warning**, Ruby 3.2.3 end of support. No remaining SQL-injection warnings. CI still uses `--no-exit-on-warn`; this scanner step currently reports warnings without blocking release.
- Test execution used the existing Docker Ruby/gem image, network disabled, with disposable database/log/storage mounts. Provider calls were mocked; no real notifications were sent.

## Migration rehearsal

Used SQLite's backup API to copy the **local development database**, without modifying the source. On the disposable copy, reverted the already-applied November migration and reapplied both pending migrations, including the December hardening migration.

- Dataset: 22 users, 194,610 verses, 369 check-ins; counts preserved.
- November migration: 0.1184 seconds; December migration: 0.0717 seconds. Overall `rails db:migrate` process: 3.601 seconds, including boot.
- SQLite integrity: `ok`; foreign-key violations: zero.
- Existing daily-email opt-outs with new reminder emails enabled: zero.
- Presence columns and all 11 existing Solid Queue tables present.
- Production-mode boot with a dummy application secret and a database URL pointing exclusively at the copy confirmed both primary and Solid Queue resolve to that copy, the adapter is SolidQueueAdapter, and no migrations remain pending.

These timings are **not production lock-time measurements**: the local copy has only 22 users and no concurrent writes. Migration rollback was exercised only on a disposable copy; do not use it as a production rollback plan because it drops newly added data.

## Still required before production rollout

1. Verify production secrets (`EXTERNAL_SSO_SECRET` only if using the single external provider; VAPID keys for push), approved campus rows and exact callbacks, and explicit `SSO_FRAME_ANCESTORS` if embedding. Campus clients must send the documented audience, expiration and subject claims.
2. Back up production SQLite safely, rehearse on that backup with production-equivalent storage, and measure migration/write-lock impact. Stop application writes and workers during the actual schema transition; start the new code only after migrations finish.
3. Confirm production worker/recurring scheduler processes run, including the every-minute notification dispatcher and notifications queue. Monitor pending/failed delivery counts and age; database acceptance alone does not prove device display. Durable delivery is at-least-once across a worker crash after provider acceptance, not exactly-once.
4. Smoke-test actual iOS/Android/desktop PWA permission, subscription rotation, account switching/logout, deep links, opt-outs and a real reminder after deployment. Check production reverse-proxy logs also redact SSO tokens and sensitive URLs.
5. Upgrade the unsupported Ruby 3.2 runtime in an isolated, tested image change. This warning remains unresolved. The suite and migration checks do not establish capacity for 400 simultaneous users; production-equivalent load testing remains outstanding.

No production database, deployment, real notification delivery, or production environment variables were changed or inspected in this pass.
