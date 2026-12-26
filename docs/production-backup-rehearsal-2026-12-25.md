# Candidate rehearsal using the supplied production backup

This is local verification, not a deployment. Production was not contacted or modified. Load tests use isolated Docker containers limited to 2 vCPU / 4 GB with networking disabled. The source backup is opened read-only; providers are mocked. The source application is snapshotted with a per-file SHA-256 manifest for each run.

## Backup and migrations

Source: `production_20261225_184413.sqlite3` (ignored by git).
SHA-256: `99cfdc7a6d9dcf06878d6a21188fa9ee22a42056d15fa89aaf96d73b7ff433d9`.

The supplied backup contains 88 users, 6 challenges, 7,512 check-ins, and 185,569 verses. Both pending migrations applied to a disposable copy, preserving these counts. November migration: 0.2966 s; December migration: 0.1214 s; Rails migration process including boot: 7.821 s. These are local container timings, not DigitalOcean outage or concurrent-write-lock measurements.

After migration: SQLite integrity `ok`, zero foreign-key violations, zero existing daily-email opt-outs with the new reminder email flags enabled. The effective Solid Queue connection resolves to the same isolated primary database; no queue database transition was attempted.

Restoration was tested both into a fresh file and over a migrated disposable database. Every original table's rows matched the source afterward, and new migration tables were removed by restoration. Integrity and foreign keys passed. The live-version code (`10906d9`) booted against the restored database with 88 users and 7,512 check-ins and no pending migrations. This is a database/code restore rehearsal; production attachments, secrets, proxy configuration, and off-server backup retrieval were not exercised.

## Fixes added in this pass

- File-cache invalidation no longer removes hash directories another process is using for an atomic write. A concurrent explicit cache clear can skip a failed cache write without failing the request or rerunning the expensive computation. Computation errors still propagate. Short stats-cache expiration races can serve a briefly stale cached value while refreshing.
- Migration hook exits on errors, requires a release version, and forwards the deployment destination. The hook does not itself establish a maintenance window or stop old writers; follow the deployment plan for schema changes.
- Reading-page chat loading uses one bounded query for the newest 50 messages per verse. Weekly progress and group completion are batched across dates, including multi-chapter days.
- Group stats rendering preloads member avatar associations and batches streak/badge display data. HTML rendering no longer explicitly processes avatar variants; image requests use the normal Active Storage representation flow.
- Group activity notifications honor group push opt-outs at delivery time.
- Resend requests are conservatively paced across processes sharing the storage volume (default minimum interval 0.5 seconds, configurable via `RESEND_MIN_INTERVAL`). Provider 429 responses retain `Retry-After`; durable notification retries honor it and add jitter. SES calls have bounded connection/read timeouts and SDK retries. Pacing is local to this shared volume, not global across other applications using the same provider account.
- No welcome email was added after the follow-up discussion. Signup remains independent of email delivery. Existing reading/reminder/password-reset email functionality remains separate.

## Historical email failures found in the backup

There are 32 pre-existing failed queue jobs, with no ready/scheduled/claimed jobs in the backup. They include 23 daily-email failures reporting Resend HTTP 429, four template errors for missing URL hosts, three older SMTP argument errors, one mail timeout, and one unknown import job class. These are historical failures; they do not prove current production credentials/configuration are still wrong.

Historical jobs are removed only from the disposable load-test copy so they cannot interfere with synthetic traffic. No historical email was replayed. Production operators should inspect and resolve those failed jobs deliberately rather than bulk retrying obsolete reminders/imports. Confirm provider quota, sending-domain status, and a real test-account email before deployment. Mock acceptance is not inbox delivery.

## Verification and capacity results

The full regression run passed **1,596 examples, zero failures, one pending** (seed 36018). After the final retry-delay boundary fix, the focused mail/provider and delivery-job suite passed **10 examples, zero failures**. Migration-hook failure/success/destination/missing-version checks passed. `git diff --check` passed. Brakeman reported one warning for the existing unsupported Ruby 3.2.3 runtime; upgrading Ruby remains separate work.

### Direct 400-user burst — interrupted at user request

Artifacts: `tmp/burst-dwyk02TA`; source manifest SHA-256 `4d0ce6ea831bde159bf5de968dc49db2b787b8bf44f6ca79a8ff691380b8f7eb`.

Configuration: production-mode Rails, two Puma workers with five threads each, one queue worker process, 2 vCPU / 4 GB limit. Fresh copy of the supplied production backup, existing challenge 9, 400 synthetic arrivals over 30 seconds across 40 new groups. Each journey includes signup, an extra immediate password login, reading, check-in, stats, and 30 seconds of reading presence. That extra login makes this heavier than normal signup. Historical queue jobs were cleared only from this disposable copy. Providers were mocked and external networking disabled.

The user requested stopping the test to conserve time/credits after CPU saturation was established. The container was stopped; **this is not a completed capacity test or a release acceptance pass**. Final driver output includes shutdown-induced WebSocket failures. The follow-up returning-user probe ran after shutdown and is invalid; discard its reported timings/errors. The separate 400-connection presence wave did not run.

| Measurement | Partial result |
| --- | --- |
| New accounts persisted | 400 / 400 |
| New check-ins persisted | 396 / 400 |
| Fully successful journeys recorded | 102 / 400 before/intermixed with shutdown |
| Driver elapsed time | 482.55 seconds |
| Reading / stats p95 | 73.649 / 63.826 seconds |
| Signup / login p95 | 71.871 / 74.528 seconds |
| Check-in p95 | 64.839 seconds |
| Peak sampled CPU | 212.13% (about both allotted cores; sampling can briefly exceed the quota) |
| Peak sampled memory | 20.21% of 4 GB, about 828 MiB |
| Captured HTTP server exceptions | 0 |
| SQLite busy/locked messages | 0 |
| Failed / unfinished queue jobs after stop | 0 / 0 |
| Notification delivery rows marked delivered | 3,958 |
| Mock push acceptances recorded | 3,558 |
| SQLite integrity / foreign-key violations | ok / 0 |

The journey errors comprise 178 timeouts and 120 early WebSocket closures. Four HTTP-step errors were recorded, including 120-second timeouts; other journey failures occurred during presence. These are not 298 observed HTTP 500s. Stopping the container contributed to the final failures, so do not treat the success ratio as an uninterrupted-run failure rate. Endpoint percentiles include the interrupted run and are diagnostic only. The source backup SHA-256 was rechecked unchanged.

**Conclusion:** the test established severe latency under CPU saturation, without evidence here of memory exhaustion, SQLite lock failures, cache-race 500s, or queue backlog. It does not establish that SQLite is never a bottleneck, or that real email/push delivery works. No production deployment or configuration change was made. Two Puma workers were tested but have not been added to deployment configuration.

### Resume here: prioritize CPU work

1. Profile representative authenticated reading and stats requests after the burst has cleared. Capture controller/view time, query counts/time, allocations, and repeated service calls. Avoid another long load run until there is a measured hotspot to change.
2. Defer collapsed group/member and stats lists until opened; cache shared, authorization-independent fragments with explicit invalidation. Keep personalized state, permissions, and CSRF tokens outside shared caches. The added top-groups flair preload should also be reviewed: the current template displays `user.name`, so that preload appears unnecessary unless a nested helper consumes it.
3. Evaluate moving remaining streak/badge/notification side effects out of the check-in request. Preserve the durable completion record and recovery mechanism; explicitly handle the resulting delay in celebration/streak display. Do not weaken duplicate-check-in protection.
4. Make the next signup scenario match normal use: avoid the extra immediate login after signup, and measure returning-user traffic separately. Keep bcrypt strength unchanged. Record successful HTTP journeys separately from presence failures, and add explicit interrupted-run handling so shutdown cannot produce a misleading steady-state report.
5. Recheck with one direct 400-user run after a focused fix, plus a valid returning-user latency sample. Record queue drain and real test-account mail/push acceptance separately. Do not add more Puma workers blindly on two cores.
6. If the optimized workload still saturates CPU, compare faster/additional CPU or separate background workers. Do not migrate SQLite or add a load balancer solely on this evidence. A multi-server deployment would require a deliberate shared database/storage/queue design.

Remaining correctness review: `TopGroupsStatistics` currently selects the first reading for today's completion percentage; multi-chapter days should use the same all-chapters rule as `GroupStatistics`, with a regression case. This was observed during the run and is not fixed in this pass.

Earlier runs `tmp/burst-TgpLMQOR` and `tmp/burst-5xrwtHT1` were also interrupted during iteration. Their partial results must not be presented as completed 400-user acceptance tests. All source changes remain uncommitted for review.

Private raw artifacts are under ignored `tmp/`. Do not publish their database copies or exception payloads. The reproducible harness and safety boundaries are documented in `script/burst_test/README.md`.

## Follow-up sequential CPU measurements

See [single-request profile](single-request-profile-2026-12-25.md) for measured endpoint CPU costs with and without YJIT. The disposable burst database was reused for ten additional profiling accounts; the saved interrupted summary retains the original burst counts. No additional burst was run.
