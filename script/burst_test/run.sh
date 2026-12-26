#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT"
DOCKER=${DOCKER_BIN:-docker}
if [[ -z "${DOCKER_BIN:-}" && -x /mnt/wsl/docker-desktop/cli-tools/usr/bin/docker ]]; then
  DOCKER=/mnt/wsl/docker-desktop/cli-tools/usr/bin/docker
fi
REV=${BURST_REVISION:-10906d9c04110130d6375ad8f228c7a8dec5f124}
IMAGE=${BURST_IMAGE:-hiegra-dev-app}
RUN_DIR=$(mktemp -d "$ROOT/tmp/burst-XXXXXXXX")
NAME="csuc-burst-$(basename "$RUN_DIR")"
mkdir -p "$RUN_DIR/app" "$RUN_DIR/shared"
if [[ "$REV" == "working-tree" ]]; then
  python3 script/burst_test/snapshot.py "$RUN_DIR/app"
else
  git archive "$REV" | tar -x -C "$RUN_DIR/app"
fi
if [[ -n "${BURST_BACKUP:-}" ]]; then
  python3 script/burst_test/backup_copy.py "$BURST_BACKUP" "$RUN_DIR/app/storage/burst.sqlite3"
fi
mkdir -p "$RUN_DIR/app/tmp" "$RUN_DIR/app/log" "$RUN_DIR/app/storage" "$RUN_DIR/app/app/assets/builds"
# The app explicitly attaches css:build even when SKIP_CSS_BUILD is set.
# Reuse existing CSS for this server benchmark; do not install packages offline.
printf '%s\n' 'Rake::Task["css:build"].clear' > "$RUN_DIR/app/lib/tasks/zzz_isolated_burst.rake"
cp script/burst_test/boot.rb "$RUN_DIR/app/config/initializers/000_isolated_burst.rb"
cp script/burst_test/fake_devices.rb "$RUN_DIR/app/config/initializers/zzz_fake_devices.rb"
cp script/burst_test/setup.rb "$RUN_DIR/app/tmp/burst_setup.rb"
# Credential loading precedes initializers: point at deliberately missing credentials in the isolated archive.
python3 - "$RUN_DIR/app/config/application.rb" <<'PY'
import sys
p=sys.argv[1]
s=open(p).read().replace('class Application < Rails::Application', '''class Application < Rails::Application
    config.credentials.content_path = Pathname.new("/tmp/no-burst-credentials.yml.enc")
    config.credentials.key_path = Pathname.new("/tmp/no-burst-key")''')
open(p,'w').write(s)
PY
if [[ -f app/assets/builds/application.css ]]; then
  cp app/assets/builds/application.css "$RUN_DIR/app/app/assets/builds/application.css"
fi
cleanup() { "$DOCKER" stop -t 3 "$NAME" >/dev/null 2>&1 || true; }
trap cleanup EXIT INT TERM
printf 'Results directory: %s\nRevision: %s\n' "$RUN_DIR" "$REV"
"$DOCKER" run --rm -d --name "$NAME" --network none --cpus="${BURST_CPUS:-2}" --memory="${BURST_MEMORY:-4g}" --memory-swap="${BURST_MEMORY:-4g}" \
  --mount "type=bind,source=$RUN_DIR/app,target=/app" \
  --mount "type=bind,source=$RUN_DIR/shared,target=/burst" \
  --mount type=volume,source=hiegra_bundle_cache,target=/usr/local/bundle,readonly \
  -e RAILS_ENV=production -e ISOLATED_BURST=yes -e SECRET_KEY_BASE=isolated-burst-test-only-not-a-production-secret-12345678901234567890 \
  -e DATABASE_URL=sqlite3:/app/storage/burst.sqlite3 -e RAILS_MAX_THREADS=5 \
  -e WEB_CONCURRENCY="${BURST_WEB_WORKERS:-0}" -e JOB_CONCURRENCY=1 -e SOLID_QUEUE_IN_PUMA=true -e SOLID_QUEUE_SKIP_RECURRING=true \
  -e BURST_CHALLENGE_ID="${BURST_CHALLENGE_ID:-}" -e BURST_GROUPS="${BURST_GROUPS:-40}" -e SKIP_CSS_BUILD=true -e RAILS_LOG_LEVEL=warn -e MOCK_PUSH_SECONDS="${MOCK_PUSH_SECONDS:-0.02}" \
  "$IMAGE" sleep infinity > "$RUN_DIR/container-id.txt"
"$DOCKER" exec "$NAME" bash -lc 'if [ -f storage/burst.sqlite3 ]; then time bundle exec rails db:migrate; else bundle exec rails db:schema:load; fi && bundle exec rails runner tmp/burst_setup.rb && bundle exec rails assets:precompile' > "$RUN_DIR/setup.log" 2>&1
"$DOCKER" exec -d "$NAME" bash -lc 'bundle exec puma -C config/puma.rb -b unix:///burst/app.sock > /burst/server.log 2>&1'
for _ in $(seq 1 90); do
  [[ -S "$RUN_DIR/shared/app.sock" ]] && break
  sleep 1
done
[[ -S "$RUN_DIR/shared/app.sock" ]] || { cat "$RUN_DIR/shared/server.log"; exit 1; }
"$DOCKER" stats --format '{{json .}}' "$NAME" > "$RUN_DIR/resources.jsonl" &
STATS_PID=$!
python3 script/burst_test/driver.py --socket "$RUN_DIR/shared/app.sock" --fixture "$RUN_DIR/app/tmp/fixture.json" \
  --stages "${BURST_STAGES:-25:5,100:10,400:30}" --hold "${BURST_HOLD:-30}" --steady-users "${BURST_STEADY_USERS:-20}" --output "$RUN_DIR/results.json" | tee "$RUN_DIR/summary.txt"
# Record drain rather than assuming all queued jobs are finished when HTTP responses complete.
sleep "${BURST_DRAIN_SECONDS:-30}"
"$DOCKER" exec "$NAME" bundle exec rails runner 'puts({users: User.count, check_ins: UserReading.count, unfinished_jobs: SolidQueue::Job.where(finished_at: nil).count, failed_jobs: SolidQueue::FailedExecution.count, delivery_statuses: NotificationDelivery.group(:status).count, processes: SolidQueue::Process.count, integrity: ApplicationRecord.connection.select_values("PRAGMA quick_check")}.to_json)' > "$RUN_DIR/database-summary.json" 2>&1
kill "$STATS_PID" 2>/dev/null || true
printf '\nSaved results to %s\n' "$RUN_DIR"
cat "$RUN_DIR/database-summary.json"
