# Pending production update review — 2026-12-25

**Recommendation: do not deploy this working tree unchanged.** This reviews an update to an already-live application, not an initial launch. The baseline is local HEAD `10906d9`, plus all tracked modifications and untracked application files present during the review. “Existing” means present in that baseline; it does not establish which commit is running in production.

No application implementation was changed, no production database was accessed, and no deployment or real notification was performed. Review artifacts are in `tmp/launch_review/`. Findings below distinguish verified behavior, source inspection, and unmeasured capacity risks.

## Verification

- Rails tests run in the existing `hiegra-dev-app` Docker image with Ruby 3.2.3 and the installed bundle. Source and gems are mounted read-only; database, logs, and Rails temporary files use isolated temporary storage; networking is disabled.
- Six additional Rails regression examples reproduce six defects: unauthorized reading credit, campus connection takeover, unauthorized pokes, invalid subscription acceptance, inconsistent frozen-day percentages, and reduced leaderboard credit after catching up. All six intentionally assert the desired behavior and fail against this candidate. See `tmp/launch_review/pending_update_spec.rb` and `regressions.log`.
- Five focused checks load the actual push service/browser source with mocked dependencies. They reproduce deletion on authorization errors, swallowed transient errors, an unhandled invalid-input error interrupting a batch, skipped account-switch sync, and endpoint rotation without backend sync. See `push_checks.rb`, `pwa_checks.cjs`.
- All 33 JavaScript files checked parse successfully. `git diff --check` passes.
- All four migration data-update SQL statements parse and execute against an empty in-memory fixture table. This is not a production-sized migration rehearsal.
- Brakeman 8.0.6 reports six warnings: five possible SQL injections and one unsupported Ruby version. The interpolation warnings use model IDs/dates or a leaderboard limit; I have not established a request-controlled injection path and do not count them as confirmed SQL injection vulnerabilities.
- Full existing suite: **1,550 examples, 1 failure, 1 pending**, seed `6756`, 2 minutes 10.9 seconds of examples. The failure is the new Saved by Grace badge fixture passing an unknown `reading` attribute to `StreakFreeze`; it is not a network failure. The pending item is the existing empty GroupMessage spec. Browser smoke examples ran. See `tmp/launch_review/rspec.log`. Read-only mounts also produced a harmless warning that RSpec could not update `spec/examples.txt`.

## Highest-priority findings

### 1. Critical — ordinary accounts can create or replace trusted campus SSO connections [existing]

**Location:** `app/controllers/campus_pairings_controller.rb:18`, `app/controllers/sso_controller.rb:18`, `app/controllers/sso_controller.rb:185`.

Pairing requires only login. It finds a connection globally by `hub_url`, then overwrites its owner, shared secret, and challenge from request parameters. There is no existing-owner check, organizer authorization, or verified campus enrollment process. Inbound SSO then trusts a connection's identity assertions and looks up an existing account globally by email. This is an application trust-boundary failure, independent of the token-signing algorithm.

**Verified:** a normal user replaced another user's connection owner in a Rails request test. Fix pairing authorization and provider identity scoping before relying on this integration. Treat existing connections as requiring an ownership audit. Also remove the hard-coded fallback SSO secret at line 106 and fail closed when configuration is absent; whether production currently uses that fallback was not inspected.

### 2. High — outbound SSO sends a login token to an arbitrary destination [existing]

**Location:** `app/controllers/sso_controller.rb:75`.

`authorize` accepts `return_to`, generates a token for the signed-in user, and redirects with `allow_other_host: true`. A recognized connection is optional. An unrelated destination can therefore receive an identity token. Restrict redirects to registered exact callback URLs and issue tokens only for the matching trusted connection/audience. Test rejected destinations and cross-campus isolation.

### 3. High — push endpoints and subscription material are not validated [existing; retained in new service]

**Location:** `app/models/push_subscription.rb:4`, `app/controllers/push_subscriptions_controller.rb:6`, `app/services/web_push_service.rb:76`.

Only presence/uniqueness is checked. The endpoint ultimately controls an outbound server request, including its host and port. The installed provider library creates the HTTP client from that URI. An authenticated user can store arbitrary URLs and malformed subscription material. This permits outbound request abuse where the target accepts the library's TLS request and allows corrupt subscriptions to disrupt sending. The test endpoint also sends synchronously to every subscription without an account cap or rate limit.

**Verified:** Rails accepts an untrusted endpoint and invalid keys. No internal network requests were attempted. Require HTTPS, supported push-provider hosts/ports with appropriate egress protections, bounded and structurally valid subscription fields, per-account subscription limits, and rate limiting. Validate existing rows before enabling new bulk senders. Library reference: [web-push request implementation](https://raw.githubusercontent.com/pushpad/web-push/v3.1.0/lib/web_push/request.rb).

### 4. High — authorization failures delete working push subscriptions [introduced]

**Location:** `app/services/web_push_service.rb:87`.

The new service treats `WebPush::Unauthorized` as a dead endpoint and destroys the row. Provider authorization errors can reflect sender configuration/VAPID problems; they do not establish that the browser subscription expired. A configuration incident can erase subscriptions as jobs process the user base.

**Verified:** an injected authorization error deletes both subscriptions in a two-recipient batch. Delete only confirmed permanent endpoint failures, retain subscriptions on authorization/configuration failures, and alert on abnormal failure rates. The provider maps 401/403 to `Unauthorized`: [library response handling](https://raw.githubusercontent.com/pushpad/web-push/v3.1.0/lib/web_push/request.rb).

### 5. High — migration silently enables new email channels for previously opted-out users [introduced]

**Location:** `db/migrate/20261103155300_add_streaks_freezes_notifications_and_equipped_badge.rb:34`, `app/jobs/send_habit_reminders_job.rb:113`.

Both new email preferences default to `true` for existing rows. The reminder job consults those flags independently of `daily_email`. Someone who previously disabled email can start receiving streak and group emails after deployment. Multiple types can arrive the same evening.

Preserve existing opt-outs in the migration/backfill. Decide whether these are separately consented channels or governed by a master email opt-out. Add upgrade tests starting from pre-migration users with email disabled, not just factories created on the new schema.

### 6. High — freeze credit disagrees across personal, group, leaderboard, and admin statistics [introduced]

**Location:** `app/services/user_statistics.rb:26`, `app/services/group_statistics.rb:84`, `app/services/top_readers_statistics.rb:39`, `app/services/manage_participant_statistics.rb:22`, `app/controllers/stats_controller.rb:233`.

Personal completion credits every chapter on a frozen date. Group and leaderboard calculations add one unit per frozen date, while the stats controller and admin completion reports count actual completions without freezes. The same state has several incompatible percentages. A completed chapter on a frozen date can also suppress all group/leaderboard freeze credit for that date.

**Verified:** a user with a frozen two-chapter day gets **100% personal completion and 50% group completion**. Establish one explicit contract for actual completion versus protected credit, implement it once, and test every reporting surface with one chapter, multiple chapters, partial catch-up, and full catch-up. The new UI explicitly promises freeze protection for group and On-Target statistics, while `docs/reading-credit-rules.md` still describes actual-completion rules.

### 7. High — catching up a frozen reading lowers leaderboard On Target [introduced]

**Location:** `app/services/top_readers_statistics.rb:43`, `app/services/top_readers_statistics.rb:95`.

The freeze query excludes a date if *any* completion exists for it. When a protected missed reading is completed late, its freeze bonus disappears, but the completion does not become on-time credit. `OnScheduleStatistic` retains the freeze, so the leaderboard and group On Target diverge too.

**Verified:** completing the protected reading changes leaderboard On Target from **100% to 50%**. Keep protected-date credit stable independently of late completion, and prevent double counting by evaluating each scheduled reading's effective status.

### 8. High — shared-device push ownership does not follow logout/login [existing logout gap; new sync is incomplete]

**Location:** `app/controllers/application_controller.rb:66`, `app/javascript/controllers/pwa_install_controller.js:53`, `app/controllers/push_subscriptions_controller.rb:11`.

Logout clears the session but leaves the browser endpoint assigned to the old user. The new background sync uses one `sessionStorage` flag, not a user-specific flag. After account A syncs, logging into B in the same tab skips the intended reassignment unless a separate profile-page sync happens. A's activity notifications can continue appearing on the shared device, and B's can be absent.

**Verified:** actual controller JavaScript sends no second sync after a simulated account switch with the same session storage. Associate endpoint synchronization with the authenticated user and endpoint version; detach this device at logout without deleting subscriptions for the user's other devices.

### 9. High — any signed-in user can poke unrelated users, including before 9 PM [existing]

**Location:** `app/controllers/pokes_controller.rb:5`, `app/models/poke.rb:6`.

The controller globally finds the group and recipient but checks neither sender membership nor recipient membership in that group. The public `simulate_9pm=true` parameter bypasses the time restriction. The model only prevents self-pokes and duplicate sender/recipient/day pairs.

**Verified:** an outsider creates a poke for a group member before the permitted hour. Resolve the group through the sender's memberships, resolve the target through that group, remove the production simulation bypass, and bound recipient notification frequency.

### 10. High — reading, verse, and presence actions lack challenge authorization [existing]

**Location:** `app/controllers/user_readings_controller.rb:11`, `app/controllers/verse_messages_controller.rb:67`, `app/controllers/verse_likes_controller.rb:51`, `app/channels/reading_presence_channel.rb:9`.

The check-in endpoint uses global `Reading.find` and the model has no enrollment validation. Verse endpoints and the presence channel similarly accept arbitrary reading IDs. Nonmembers can write completion records, interact with another challenge's verse conversations, or subscribe to its presence stream. The newly added pending-login check-in path checks membership, but the normal path still does not.

**Verified:** a nonmember's POST creates a reading completion. Scope all these paths to authorized challenge readings and reject unauthorized channel subscriptions before streaming or recording presence. Apply authorization when queued jobs execute as appropriate.

### 11. High capacity risk — presence broadcasts amplify quadratically [existing; unmeasured under load]

**Location:** `app/javascript/controllers/reading_presence_controller.js:6`, `app/channels/reading_presence_channel.rb:30`, `app/services/reading_presence.rb:59`, `config/cable.yml:10`.

Every active client sends a heartbeat every 15 seconds. Every heartbeat writes presence and broadcasts the complete user/avatar list to every subscriber, even if membership has not changed. Avatar access is not preloaded. Solid Cable also stores broadcasts in SQLite.

If 400 users are actively reading the same chapter, this implies about 27 broadcasts/second, 10,667 client message deliveries/second, and 4.27 million repeated user entries/second, before serialization and avatar queries. These are counts derived from the code, **not measured throughput or proof the server will fail**. Total registered users is not simultaneous readers.

Refresh liveness independently of broadcasts, broadcast only changed membership at a bounded frequency, preload avatar data, cap displayed users, and load-test the actual deployment shape. Ordinary check-in, queue, and presence writes otherwise contend on the same database.

## Push reliability and reminder correctness

### 12. Medium — temporary failures are treated as completed jobs; missing configuration is silent [existing behavior centralized/expanded]

**Location:** `app/services/web_push_service.rb:43`, `app/services/web_push_service.rb:91`, `app/jobs/send_user_push_notification_job.rb:10`, `app/jobs/application_job.rb:1`.

Provider/server errors and timeouts become a failed count, which jobs ignore. No retry is scheduled. Missing VAPID configuration returns zero for every count without logging, and can consume a reminder's daily eligibility without delivering anything. Invalid argument/URI/key errors are outside the rescue list and can stop the remaining recipients.

**Verified:** a temporary error returns normally; an `ArgumentError` stops before recipient two. Use per-subscription delivery work with bounded retries/backoff and expiry. Separate configuration failures, transient failures, and permanently invalid subscriptions. Emit structured attempt/result metrics and alert on disabled configuration and queue age. Avoid retrying a whole partially delivered batch.

### 13. Medium — reminder deduplication is neither challenge-scoped nor atomic with enqueue [introduced]

**Location:** `app/jobs/send_habit_reminders_job.rb:113`, `app/jobs/send_habit_reminders_job.rb:137`, `app/jobs/send_habit_reminders_job.rb:180`.

The last-sent date is stored on the user, so a reminder for one challenge suppresses another challenge's reminder on the same date. Those dates are written before enqueueing: enqueue failure suppresses a reminder that was never queued. Concurrent job runs can both pass the check. Smart reminders use a non-atomic cache read/write with similar races.

Use a unique delivery record keyed by user, challenge, reminder type, channel, and scheduled date, with explicit pending/sent/failed states and recoverable enqueueing. Test failure between reservation and enqueue plus concurrent execution.

### 14. Medium — user-local dates select the wrong challenge reading [introduced]

**Location:** `app/jobs/send_habit_reminders_job.rb:49`, `app/jobs/send_daily_reading_emails_job.rb:21`.

Personal timezones are documented as controlling delivery time; reading credit remains challenge-local. Habit reminders instead select `readings_by_date[user_today]` when available. For a user whose local evening falls on a different date from the challenge, this can choose a future/already-missed reading and promise a streak deadline that does not match check-in credit. Daily reading emails still select the challenge date, so the two channels disagree.

Use the challenge's credit date consistently and the user's timezone only for selecting a delivery window. Include the actual deadline where necessary. Test users on both sides of the date boundary and challenge start/end dates; `Challenge.active` itself currently uses the application's date.

### 15. Medium — reminders open the currently selected challenge, not the notified challenge [existing and expanded]

**Location:** `app/jobs/send_habit_reminders_job.rb:106`, `app/jobs/send_poke_notification_job.rb:18`, `app/views/pwa/service-worker.js:63`, `app/controllers/home_controller.rb:20`.

Reminder payloads use `/reading` without challenge/date/reading parameters. A user enrolled in multiple challenges can tap a notification about A and arrive in B, then check in against the wrong schedule. Activity notifications still use `/`, adding another navigation step.

Send the target challenge/date/reading explicitly. The existing reading controller already supports those parameters. Update click handling to compare complete target URLs, including query strings, and validate same-origin destinations.

### 16. Medium — rotated browser endpoints are never synchronized from the worker [introduced, incomplete recovery]

**Location:** `app/views/pwa/service-worker.js:43`, `app/javascript/controllers/pwa_install_controller.js:53`.

The rotation handler creates a new subscription but never informs Rails. Its comment relies on a later page visit, and the session-wide sync flag may suppress that visit's sync too. The backend continues sending to the stale endpoint; idle users are especially likely to miss reminders.

**Verified:** the handler resubscribes without making a backend request. Implement authenticated subscription renewal suitable for a service worker, or durable pending-sync state that foreground code always reconciles. Test rotation while no app window is open and rotation after an earlier sync.

### 17. Medium — daily notifications inherit a four-week provider TTL [existing, retained]

**Location:** `app/services/web_push_service.rb:76`.

No TTL is supplied. Version 3.1.0 defaults to four weeks, which allows obsolete “read today”/streak messages to arrive after an offline device reconnects. Notification tags only address replacement for matching tags; most tags contain the date, and group reading notifications have none. Set a short, purpose-specific expiry tied to the relevant reading deadline. Reference: [provider defaults](https://raw.githubusercontent.com/pushpad/web-push/v3.1.0/lib/web_push/request.rb).

### 18. High reliability risk — one daily email failure stops the remaining batch and suppresses its own retry [existing]

**Location:** `app/jobs/send_daily_reading_emails_job.rb:28`.

The job creates a login token before `deliver_now`. If delivery raises, the outer batch stops and the token remains. Subsequent executions skip that user/reading because the token exists, regardless of delivery success. Later users also miss their selected hour if the batch is not successfully retried in time. Serial network I/O occupies one of the deployment's three worker threads for the whole mailing.

Fan out per-recipient work, separate login-token existence from delivery status, and make retries idempotent. Test one failed recipient between successful recipients and enqueue/provider failure paths.

## Statistics and user-facing correctness

### 19. Medium — a single chapter satisfies a multi-chapter streak day [introduced]

**Location:** `app/services/streak_service.rb:288`, `app/services/streak_service.rb:227`, `app/jobs/process_streak_freezes_job.rb:24`.

On-time dates are built from any matching completion, rather than all scheduled chapters. The batch method does the same, and the freeze job skips anyone with any on-time completion yesterday. A user can leave most of a day's chapters unread while keeping the streak and earning milestone rewards, although `Challenge#daily_reading_status` requires every chapter.

Define whether a streak means any activity or completion of the daily assignment; make the reading screen, rewards, reminders, and freeze consumption use that definition consistently. If daily completion is intended, compare completed chapter counts against scheduled counts per date.

### 20. Medium — sprint On Target still uses early-inclusive UTC timestamps [existing; relevant after reading-credit changes]

**Location:** `app/controllers/stats_controller.rb:325`.

Sprint stats use `date(user_readings.created_at) <= readings.scheduled_date`, whereas the corrected rule elsewhere is challenge-local `completed_on == scheduled_date`. Early readings count as on time here, and late-evening timezone boundaries can disagree. The personal/sprint controller percentages also use completed readings as the denominator, while `OnScheduleStatistic` uses scheduled readings.

Use the canonical On Target calculation across these views. Test early, late, missed, and timezone-boundary readings together, rather than only the newly updated service paths.

### 21. Medium — reading graphs mix chapter counts with calendar-day offsets [existing, extended by freeze display]

**Location:** `app/controllers/stats_controller.rb:356`, `app/components/reading_history_graph_component.rb:8`.

Graph width is a count of reading records, but cell keys are calendar-day offsets. Multi-chapter days collapse into the same cell, whose status depends on whichever completion is last; skipped days can push real dates beyond the graph. Freeze bounds use the same mismatched width.

Construct a date-indexed schedule explicitly, aggregate all chapters for each date, and distinguish partial completion, full completion, and protected days. Test skipped days and mixed on-time/late chapters on the same date.

### 22. Medium — chat becomes stuck on the first 50 messages [existing]

**Location:** `app/controllers/group_messages_controller.rb:9`, `app/controllers/verse_messages_controller.rb:11`.

Queries sort ascending and limit 50, including after a successful new post. Once a conversation has 50 messages, later messages are stored but disappear from the rendered list. With a large intake this threshold will be easy to reach. Select the newest page in descending order and reverse for display, or add cursor pagination; cover message 51 in tests.

## Operational and account protection gaps

### 23. Medium — production logs disclose addresses/endpoints and omit actionable push totals [existing and expanded]

**Location:** `config/initializers/fallback_delivery_method.rb:18`, `config/initializers/filter_parameter_logging.rb:6`, `app/services/web_push_service.rb:88`.

The mail delivery implementation logs recipient addresses directly, bypassing Rails parameter filtering. Push request endpoints are not filtered. Provider exception messages can include raw response bodies; job success logs do not establish that a push was delivered because the service swallows failures.

Log stable user/subscription/delivery IDs, provider status categories, elapsed time, attempt counts, and queue age. Filter endpoint parameters and avoid raw provider bodies/recipient addresses in routine logs. Define retention and alerting for repeated failures; a provider accepting a push is not proof that a phone displayed it.

### 24. High — CI permits security warnings and the container Ruby is unsupported [existing]

**Location:** `.github/workflows/ci.yml:24`, `.ruby-version:1`, `Dockerfile:7`, `Dockerfile.dev:4`.

Brakeman runs with `--no-exit-on-warn`, so a security warning does not block the deployment gate. The container uses Ruby 3.2.3; Ruby 3.2 is now end-of-life. This is a container issue, not a requirement to install Ruby locally. Upgrade the image/runtime as a separately tested change, and gate on reviewed actionable findings with narrowly documented suppressions.

Brakeman found six warnings in this review. Its five SQL-injection warnings are not confirmed exploits; do not equate scanner count with vulnerability count. Ruby's official [maintenance table](https://www.ruby-lang.org/en/downloads/branches/) confirms the unsupported branch.

### 25. High — password changes do not invalidate existing sessions or email login links [existing]

**Location:** `app/controllers/application_controller.rb:53`, `app/controllers/profile/passwords_controller.rb:10`, `app/controllers/password_resets_controller.rb:38`, `app/models/email_login_token.rb:21`.

Sessions identify the user only by ID; changing/resetting a password does not change a session version checked on requests. Daily email login tokens remain reusable for seven days even after `clicked_at` is set, and are not revoked on password reset. Account recovery therefore does not reliably remove other existing access.

Add server-validated session revocation/versioning and revoke applicable login credentials on password reset. Explicitly decide whether daily links are reusable; if so, provide revocation and sufficiently scoped access. Exercise password recovery with a previously authenticated browser and a previously issued email link.

### 26. High — any site may frame authenticated app pages [existing]

**Location:** `config/application.rb:65`, `config/initializers/session_store.rb:3`.

The default framing policy is `frame-ancestors *`, X-Frame-Options is cleared, and production cookies default to SameSite=None. If the deployment does not override the ancestor list, unrelated sites can embed authenticated pages and expose users to clickjacking. Allow only trusted Campus Hub origins, using an explicit deployment allowlist. The actual production environment override was not inspected.

### 27. Medium — check-in side effects can be lost after the completion saves [expanded by new streak processing]

**Location:** `app/controllers/user_readings_controller.rb:31`, `app/controllers/sessions_controller.rb:27`.

The completion is saved before streak processing and job enqueueing. If either fails, the request can fail after the check-in commits. A retry sees the existing completion and skips the success branch, so missing notifications/rewards are not reliably repaired. Concurrent duplicate submissions also have an unhandled database uniqueness race despite the sequential duplicate check.

Use one idempotent completion operation with durable side-effect scheduling and a safe duplicate response. Test failure after persistence, during reward updates, and during enqueue, plus simultaneous submissions for the same reading.

### 28. Medium — the candidate fails its existing CI test suite [introduced]

**Location:** `spec/services/badge_awarder_spec.rb:244`, `app/models/streak_freeze.rb:3`.

The new Saved by Grace test calls `StreakFreeze.create!(..., reading: r1, ...)`, but the model/schema associates a freeze with a user, challenge, and date only. This raises `ActiveModel::UnknownAttributeError` before the badge behavior is tested. Correct the fixture to match the intended date-based model, then rerun that example and the suite. Do not add an unnecessary model association just to satisfy the fixture.

**Verified:** this is the sole failure in the 1,550-example existing-suite run; the six additional audit regressions are separate.

## Live-update rollout concerns

The new migration enables freezes for every existing challenge and grants existing enrollments an inventory. The next job/check-in can apply protection to missed dates in the previous seven days. That changes ongoing competition statistics immediately. This may be an intended product change, but it needs an explicit rollout decision, particularly given findings 6–7; defaults should not silently alter existing competitions.

The migration also performs whole-table verse cleanup while the application uses SQLite. Rehearse it on a production-sized **copy**, measure the write-lock duration, and confirm both code rollback compatibility and backup restoration. The column additions are largely additive, but data repairs are not undone by the down direction. Do not infer production safety from a successful empty-database test.

The configured queue/cable connections deserve runtime verification: `queue:` is a top-level database environment entry rather than a secondary production database, and no explicit separate Solid Queue/Solid Cable connection is configured in the shown application configuration. Do not assume the declared queue database isolates queue writes from primary app writes. Confirm effective connections in the deployed image before load testing.

Existing tests disable CSRF protection globally, and push tests mock the provider. A green suite alone will not validate expired-session recovery, installed-PWA permission prompts, device ownership, or background delivery. Exercise iOS installed PWA, Android Chrome, and a desktop browser using real test accounts/devices, including offline reconnection, logout/login, permission revocation, and a different selected challenge.

For the intake, benchmark actual simultaneous usage: a burst of signups/enrollments, reading-page loads, 400 open presence connections with realistic activity, check-ins, badge jobs, and scheduled notification delivery. Capture HTTP p95/p99, errors, SQLite busy/locked errors, queue age, job duration, and process memory. No production-scale load test was performed in this review.

## Suggested repair order

1. Close SSO trust/redirect issues and challenge/group authorization gaps.
2. Fix subscription validation, device ownership, and non-destructive provider failure handling.
3. Preserve existing notification opt-outs and implement reliable per-recipient delivery state.
4. Unify freeze/completion/On Target rules and add the demonstrated regression cases to the permanent suite.
5. Bound presence broadcasting, verify effective database connections, and rehearse the migration and intake load.
6. Run the full suite and browser/device delivery checks on the exact candidate, then release with rollback and delivery monitoring.

## Reproducing the isolated Rails checks

The following uses the existing development image and bundle volume. It does not start the stopped development web server or use its database. Run from the repository root; use the real Docker CLI for your environment.

```sh
docker run --rm --network none \
  --mount type=bind,source="$PWD",target=/app,readonly \
  --mount type=volume,source=hiegra_bundle_cache,target=/usr/local/bundle,readonly \
  --tmpfs /app/storage --tmpfs /app/log --tmpfs /app/tmp \
  -e RAILS_ENV=test hiegra-dev-app \
  bundle exec rspec --format progress
```

To run the additional six audit examples, add `--mount type=bind,source="$PWD/tmp/launch_review",target=/review,readonly` before the image name and replace the final command with `bundle exec rspec -I /app/spec /review/pending_update_spec.rb --format documentation`. The examples are intentionally outside the normal suite so this review does not silently change its test inventory.
