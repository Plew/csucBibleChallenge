# Overnight deployment and capacity plan

Status: proposed plan, not deployment approval or a scheduled deployment. Prepared 2026-12-25 against live baseline `10906d9` and the current uncommitted working tree. No production access or changes were made to prepare this plan.

## Decision

Use a staffed low-traffic maintenance window, selected from actual traffic and challenge time zones. Do not deploy unattended just because it is late. Reserve 60–90 minutes for rollout, verification, and recovery; this is an operating window, not an outage estimate. Derive the actual outage estimate from a rehearsal. If gates below are incomplete, postpone the combined release rather than compressing verification.

Keep SQLite and the current server for the initial release. Do not combine the security/notification/statistics changes with a new database engine, extra web hosts, or an untested process topology. A load balancer alone would not fix application errors, broadcast amplification, or shared SQLite writes.

## Evidence and limits

- The last reported full Docker suite passed: 1,588 examples, zero failures, one pending; repository defaults exclude slow examples. Rerun after any further changes, on the final candidate.
- Migrations were rehearsed on a local development database copy, NOT a production backup. Production schema state, timings, backup restoration, and secrets remain unverified.
- The live commit was tested in isolated containers capped at 2 vCPU / 4 GB. A 25-user stage succeeded; the following 100-user stage had nine stats HTTP 500s. A fresh 100-user diagnostic run had three stats HTTP 500s. Every signup and check-in in those stages succeeded; jobs drained and SQLite integrity passed.
- The diagnostic failures were filesystem-cache `Errno::ENOENT` errors while atomically writing stats cache entries. Recovery on refresh has not been tested. Reading request p95 was approximately 13–17 seconds in the 100-user stages.
- The 400-user stage was not run. These results test the live baseline, not the pending fixes. They do not establish candidate capacity.
- The harness uses synthetic data, an extra login after signup, mocked push calls, one shared reading, and memberships distributed over 40 groups. Local filesystem/CPU performance differs from DigitalOcean. Real provider delivery and installed-PWA behavior are not measured.
- Current pending code caps presence snapshots at 40 users and attempts broadcasts at most once per five seconds per reading when membership changes. Its effect still needs measurement.

## Release scope

Include the reviewed SSO/authentication and authorization fixes, subscription/device ownership fixes, preserved notification preferences, durable delivery records and retries, completion/statistics rules, presence limits, scheduled-days preview repair, local JavaScript dependency repair, and custom admin notification UI with its regression coverage.

Before including all of this, make an explicit inventory from the final diff: the tree contains broad changes by multiple contributors. Record a single release commit and image digest, migration versions, and corresponding test results. Do not deploy an uncommitted working directory whose contents cannot be reproduced.

Keep new optional behaviors quiet initially: do not send an all-challenge custom announcement during rollout, and keep freezes disabled for existing challenges unless the administrator deliberately enables them. The current November migration defaults `streak_freezes_enabled` to false; verify actual existing data and migration history rather than assuming defaults apply to already-migrated rows.

External Club Hub SSO is not a prerequisite for the reading challenge. Validate ordinary login independently. If embedding is enabled, configure the exact trusted ancestor origin. Do not restore broad framing or permissive SSO to make an unfinished integration work.

## Required preparation before the maintenance window

1. **Resolve the reproduced stats-cache failure.** Reproduce concurrent invalidation/write behavior, then implement a bounded fix. A cache failure should not make the stats page unavailable. Avoid a blanket rescue that hides unrelated bugs or an uncontrolled uncached fallback that overloads the database. Test cold/warm cache, concurrent check-ins, and invalidation. This fix is not yet present merely because it is listed here.
2. **Make deployment fail closed.** `.kamal/hooks/pre-deploy` currently lacks fail-fast handling and ends with a successful `echo`; a failed migration can therefore appear successful. Make failures propagate, validate the target version, and test a deliberately failing migration command on a disposable target. Review destination forwarding and which image/volumes the command uses. `bin/docker-entrypoint` also runs `db:prepare` when starting Rails: establish one controlled migration phase and ensure no old application/worker process writes during it. Do not remove either path without testing the replacement sequence.
3. **Finish release review and tests.** Run the complete applicable suite, browser preview/CSRF checks, lint for changed code, security scanning, and production-image boot. Record the pending test and excluded slow examples. Triage scanner findings rather than treating a non-blocking scanner exit as a pass. Ruby 3.2 end-of-support remains a separately tracked runtime risk.
4. **Obtain a consistent production backup.** Use SQLite's backup API or `.backup`, not a plain copy of an active database file. Inventory all actual database paths, volumes, storage attachments, and encryption/secrets needed for restoration. Store an encrypted copy off-server with restricted access. Do not print secrets or notification endpoints in test reports.
5. **Rehearse on a disposable production copy.** Use the exact candidate image; block outbound network and replace email/push providers. First inventory `schema_migrations` and effective primary/queue/cable connections. Apply only genuinely pending migrations. Measure wall time and write-lock duration. Check SQLite integrity and foreign keys, account/enrollment/check-in counts, preference preservation, and constraints. Test an actual restore and old-image startup; a successful backup command is insufficient.
6. **Audit queued work across versions.** Inventory ready, scheduled, running, failed, and recurring jobs and their class/argument formats. Test old serialized jobs against new code. Ensure old workers cannot consume new-only job classes. Define handling of new queued jobs before any code rollback. Do not clear queue tables or replay all notifications to simplify the transition.
7. **Load-test the exact candidate.** Extend the current harness to test an immutable candidate revision/image, not its default live baseline. Run 25, 100, then 400 new users with realistic arrival timing, 400 readers on one reading, and both actual group distribution and a worst-case large group. Exercise signup, check-in duplicates/retries, stats, presence, and notification fan-out concurrently. Add representative existing history, not only new accounts. Test a 400-user burst plus a 10–15 minute steady period and queue recovery afterward. Simulate slow, rate-limited, expired, and failing push providers with network still isolated. Separate baseline measurements from retry measurements so retries cannot hide failures.
8. **Establish release gates and observability.** Proposed targets: zero unexplained HTTP 5xx/timeouts, no lost/duplicate check-ins or ownership violations, no OOM/restarts, page p95 below 3 seconds and signup/check-in p95 below 5 seconds in the agreed scenario. These are acceptance targets, not current measured capacity. Confirm eligible notification backlog drains after the burst (initial target: within five minutes with healthy mocked providers), with no stuck reservations or opt-out violations. Measure oldest eligible pending age, p95/p99, CPU, host available memory/swap, SQLite lock failures, and broadcast bytes. Expired and intentionally future-scheduled work should not count as overdue.

If the candidate fails gates, fix and repeat the affected checks. A reduced release is an option only if dependency review and tests show it stands alone; do not cherry-pick schema-dependent fixes blindly.

## Maintenance-window sequence

1. Have the old image digest, candidate digest, rehearsed commands, restore procedure, and operator available. Verify disk space and off-server backup accessibility. Check recurring schedules and avoid a reminder/daily-job boundary when possible; verify scheduler timezone rather than guessing.
2. Put the site into a tested maintenance mode that blocks normal writes, not merely a visual banner. Stop new recurring producers, gracefully drain or stop workers, and stop old application writers, including existing WebSocket clients and other containers. Record outstanding jobs. Do not delete queued work.
3. Take a final consistent backup after writes stop, record its timestamp and check-in count, and verify it. Save migration versions and old image identity. This is the recovery point for the schema transition.
4. Run the migration once, using the exact candidate image against the confirmed production volume. A failure keeps maintenance active. Inspect migration status, integrity, foreign keys, counts, and preference invariants before continuing.
5. Start candidate web/worker processes under controlled access. Verify actual SQLite paths and Solid Queue configuration, worker heartbeats, scheduler operation, the notification dispatcher, and completion side-effect recovery. Check there is only the intended producer/worker topology. Do not enable broad notification campaigns yet.
6. Run a small production smoke test with designated accounts: login, challenge enrollment, reading, check-in and duplicate submission, stats, schedule preview, opt-out preservation, authorization denial, and admin notification to a test-only audience. On real iOS installed PWA, Android, and desktop devices, verify subscription/account switching, one push, click-through, and an opted-out recipient receiving none. Provider acceptance is not proof of phone display. Never use the real 400-person challenge as a smoke-test audience.
7. Reopen traffic when smoke checks pass. Watch errors, latency, signups/check-ins, database locks, queue age, delivery outcomes, CPU, and memory for at least 30–60 minutes. Confirm an actual recurring dispatcher cycle. Continue morning monitoring when real usage resumes; quiet overnight traffic is not a capacity test.

## Stop and recovery rules

Keep maintenance active or stop reopening if migrations/invariants fail, authentication or check-ins regress, unexplained 5xx persist, workers cannot process queued classes, or unintended notification delivery occurs.

- **Before reopening:** if candidate repair cannot be completed within the window, stop all candidate writers. Use a tested code-only rollback only if old code and old workers are compatible with the migrated schema AND pending jobs. Otherwise restore the final pre-migration database backup with all database users stopped, handle WAL/SHM files according to the rehearsed restore process, and start the old image. Verify before reopening.
- **After reopening:** restoring the pre-release database would discard new registrations and check-ins. Prefer a narrowly tested forward fix or a rehearsed schema-compatible code rollback. If restoration is unavoidable, first stop writes, preserve a consistent copy of the current database, and explicitly plan reconciliation of post-backup user activity.
- Do not use `db:rollback` as the production recovery plan: down migrations drop new data and do not undo all data repairs. Notification sends already accepted by a provider cannot be undone by restoring a database; restoring delivery state can also cause repeats.
- The confirmed old live commit is a recovery artifact, not automatically a safe fallback for the new schema/job state. Compatibility must be demonstrated.

## Follow-up improvements, in priority order

### First: make failures visible and nonessential work controllable

- Add error reporting with request IDs and sanitized structured logs. Record HTTP endpoint/status/duration, SQLite contention, worker health, eligible queue age, and push outcomes by category. Alert on sustained errors, stopped workers, growing backlog, host memory pressure, and disk space. Add an external uptime check plus a separate functional check; `/up` alone does not verify login, writes, or workers.
- Add tested runtime controls for presence, broad notification producers, and optional expensive stats. Keep reading/check-in functionality available while disabling nonessential work. Pausing producers must preserve pending delivery state and allow expired work to be skipped when resumed.
- Bound/coalesce presence updates, stop unnecessary heartbeats for hidden/inactive pages, and avoid full-list broadcast amplification. Verify total counts remain accurate when avatars are capped. Measure database polling as well as WebSocket traffic.
- Reduce repeated stats work with measured query plans/indexes and shared summary caching that cannot fail requests during invalidation. Prevent cache stampedes. Keep personal cache keys authorization-scoped. Avoid materialized summaries until their invalidation/reconciliation behavior is defined.
- Schedule consistent encrypted off-server backups with retention and routine restore drills. Define acceptable recovery-point and recovery-time targets. Add retention for completed delivery/queue/cable records and logs so a 25 GB disk does not gradually fill.

### Next: isolate background work and tune within 2 vCPU / 4 GB

- Run a separately managed Solid Queue worker role so web restarts and notification workloads can be controlled independently. Explicitly disable the Puma queue plugin in the web role and verify no duplicate schedulers/workers are accidentally launched. Separate processes still share the same host CPU and memory.
- Bound provider concurrency, apply timeouts, backoff/jitter and expiry, and prioritize completion work over bulk notifications. Reserve capacity rather than letting a large mail/push batch occupy every worker. Test a provider outage and recovery; retain at-least-once semantics and deduplication without promising exactly-once display.
- Benchmark one versus two Puma workers with measured thread counts, DB pools, memory, and job concurrency. Do not assume extra threads solve CPU-bound Ruby work. Use the winning configuration only after mixed HTTP/WebSocket/job tests.
- Consider a dedicated SQLite database for Solid Queue if measurements show meaningful shared-database write contention. This isolates queue-table writes but not application reads/writes performed by jobs or primary notification-delivery records. Rehearse drain/move/rollback of existing jobs and test outbox recovery after cross-database enqueue failure. Do not just change a connection name and abandon existing jobs. Assess Solid Cable polling separately.
- Upgrade Ruby to a currently supported version compatible with this Rails/app dependency set, using a separately tested image and the same regression/load tests. This is urgent maintenance but should not be hidden inside an untested infrastructure change.

### Then: add infrastructure when measurements justify it

- Plan PostgreSQL when application write contention remains material after the fixes, or when multiple web hosts / stronger availability requirements are needed. Rehearse schema/data conversion, counts, constraints, timestamps, indexes, cutover, and restore separately. Database migration is not itself a fix for inefficient broadcasts or queries.
- Add multiple app hosts and a load balancer only with a shared database, shared attachment storage, compatible shared cache/Cable infrastructure, health checks, and correct WebSocket behavior. Two hosts using independent local SQLite databases would diverge. A load balancer in front of one host does not remove that host as a failure point.
- Keep a reproducible release benchmark and canary smoke test in the release workflow. Compare latency/error/queue-age results against the last known good image so regressions are found before announcements.

## References

- [Kamal hooks](https://kamal-deploy.org/docs/hooks/overview/): nonzero hook exits abort the command; failure propagation therefore matters.
- [SQLite online backup API](https://www.sqlite.org/backup.html): consistent snapshots of a live database.
- [Solid Queue documentation](https://github.com/rails/solid_queue): process roles, supported databases, connection pools, and separate-database configuration. Check features against the application's installed version before implementation.

Local evidence: `docs/release-verification-2026-12-25.md`, `script/burst_test/README.md`, `tmp/burst-46EtwY4q/`, and `tmp/burst-iarSewQ2/`. Temporary artifacts may not survive cleanup; preserve a sanitized summary with the release record.
