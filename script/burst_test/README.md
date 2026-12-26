# Isolated arrival-burst test

Run from the repository on a development/test machine, **not the production Droplet**:

```sh
script/burst_test/run.sh
```

Requires Docker, Python 3, the existing `hiegra-dev-app` development image and `hiegra_bundle_cache` gem volume, and an existing `app/assets/builds/application.css`. It uses Docker for Ruby; local Rails installation is unnecessary. If needed, prepare the development image/dependencies using the repository's Docker development workflow before running this script. It does not install packages during the test.

Defaults:

- Archives live commit `10906d9c04110130d6375ad8f228c7a8dec5f124`, **not the working tree**.
- Runs production Rails/Puma, Solid Queue and Solid Cable with 2 CPU / 4 GB limits, no swap, five Puma threads, one queue worker process. Recurring tasks are skipped.
- Synthetic challenge, 30 chapters, locally seeded placeholder verses, 40 groups. No production data or credentials.
- Stages: 25 arrivals in 5 seconds, 100 in 10 seconds, 400 in 30 seconds. These are **user journeys**, not requests per second. Earlier synthetic users remain in the database; the final total is 525 participants plus the fixture owner.
- Each user signs up through a group invitation, logs in, views a reading, checks in, opens stats, then maintains an Action Cable reading-presence connection for 30 seconds with 15-second heartbeats. Signup plus an immediate password login is intentionally more work than a normal first visit.
- Every synthetic account receives a fake subscribed device. Push acceptance is mocked with 20 ms latency; mail delivery is disabled, while queue jobs still execute. This does **not** measure real provider throughput or phone display.
- The app has `--network none`. The driver connects exclusively to its Unix socket; it accepts **no target URL**. TLS termination is simulated with the forwarded HTTPS header so production secure session cookies/CSRF checks work.
- The app's custom CSS-build task is disabled only in the disposable archive; local built CSS is copied before asset compilation. No application source or production configuration is modified.

Start with one user to verify the harness:

```sh
BURST_STAGES=1:0 BURST_HOLD=3 BURST_DRAIN_SECONDS=2 script/burst_test/run.sh
```

Customize deliberately:

```sh
BURST_CPUS=2 BURST_MEMORY=4g BURST_STAGES=25:5,100:10,400:30 \
  BURST_HOLD=60 MOCK_PUSH_SECONDS=0.1 script/burst_test/run.sh
```

Other overrides: `DOCKER_BIN`, `BURST_IMAGE`, `BURST_REVISION` (a committed revision or `working-tree`), `BURST_DRAIN_SECONDS` (default 30). Each invocation uses a fresh database and cleans up only its own container on exit. Results remain under the printed `tmp/burst-*` directory.

## Read the results

```sh
python3 script/burst_test/summarize.py tmp/burst-XXXXXXXX
```


- `summary.txt` and `results.json`: journey successes, per-endpoint median/p95/max response times and HTTP errors, presence frames/bytes and heartbeat counts.
- `results.json.presence.json`: separate 400-connection WebSocket wave, when all 400 journeys succeed.
- `results.json.steady.json`: returning-user reading/stats latency after the burst (20 users, concurrency 5, three rounds by default). Set `BURST_STEADY_USERS=0` to skip these follow-up checks.
- `resources.jsonl`: Docker CPU and memory samples.
- `shared/server.log`: database locks, job exceptions, worker problems.
- `database-summary.json`: actual check-in count, unfinished/failed jobs after the drain interval, worker processes and SQLite integrity.
- `setup.log`: isolated database/asset preparation.

A redirect or HTTP 200 alone does not prove check-in success. Match persisted check-ins to expected users and inspect queue failures. Watch for growing latency, 5xx/timeouts, SQLite busy/lock errors, OOM, failed presence subscriptions and a backlog that does not recover. Initial response-time targets might be p95 below 2 seconds for page requests and below 5 seconds for signup/check-in, but those are proposed acceptance criteria, not measured guarantees.

More than approximately 5% failed journeys stops escalation; this can indicate a broken test fixture as well as an application bottleneck. Investigate before rerunning at higher load. The harness writes results even when journeys fail, so inspect their success counts rather than trusting shell exit status alone.

## Limits

A Docker CPU/RAM limit does not reproduce DigitalOcean shared-vCPU performance, storage latency, kernel/proxy settings, production database size, existing traffic, internet latency, or real notification-provider failures. This test exercises Rails HTTP and WebSocket behavior, **not browser rendering, CDN loading or service-worker behavior**. Group fan-out depends on actual group sizes; 400 people in one group is a different scenario from 400 people split across many groups. Real mail/push tests and production-equivalent load testing remain separate checks. Passing this test is evidence, not a launch guarantee.

## Candidate and production-backup rehearsal

Use `BURST_REVISION=working-tree` to snapshot the tracked and nonignored candidate source (including untracked implementation files). Secrets, local databases and runtime directories are excluded. Each run writes a SHA-256 source manifest; the app then runs from that isolated snapshot rather than the changing working tree.

```bash
BURST_REVISION=working-tree \
BURST_BACKUP="$PWD/production_20261225_184413.sqlite3" \
BURST_CHALLENGE_ID=9 \
BURST_WEB_WORKERS=2 \
BURST_STAGES=400:30 \
script/burst_test/run.sh
```

Choose a challenge ID from the backup that has readings on the current challenge-local date, or omit `BURST_CHALLENGE_ID` to create a synthetic challenge. `BURST_WEB_WORKERS=0` uses one Puma process; `2` benchmarks two workers. These settings do not change production configuration. `BURST_GROUPS` defaults to 40; set it explicitly for a different membership distribution.

The backup is opened read-only and SQLite's backup API creates a disposable copy. Pending migrations run before fixtures; the source file is never migrated. A restored copy is checked against every original table. Migration checks record counts, integrity, foreign keys, and email opt-out preservation. Historical queue jobs are cleared ONLY in the disposable benchmark copy, before synthetic accounts are created. This is isolation for a load test, not a production job-transition procedure. Retain separate evidence for old-job compatibility.

Provider calls remain mocked and networking remains disabled. Dummy VAPID settings pass configuration checks so the fake provider boundary actually executes; `/shared/mock-push-acceptances.log` records acceptance counts without endpoints or message contents. Database summaries include delivery statuses. These prove queue/provider-boundary behavior, not real phone display or email deliverability. Recurring producers are disabled; their real-world scheduling must be checked separately.

`shared/exceptions.jsonl` captures server exceptions during the isolated test. Treat all artifacts from a production-copy run as private: they contain a copy of real data and may contain sensitive exception details. They belong under ignored `tmp/`, not in git or public reports.

Run `python3 script/burst_test/test_migration_hook.py` to check deployment-hook failure propagation without deploying anything.
