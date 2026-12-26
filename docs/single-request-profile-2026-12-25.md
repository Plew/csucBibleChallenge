# Sequential request CPU profile — December 25, 2026

No production changes or application performance edits were made. This profiles the candidate snapshot from `tmp/burst-dwyk02TA` against its disposable database after the interrupted 400-user test (489 users initially, including 400 synthetic arrivals). Original production backup untouched. Two sequential runs each created five more synthetic users. Networking disabled, email disabled, push mocked, no queue worker or other request traffic. Docker limits: 2 vCPU / 4 GB.

The runner uses ActionDispatch integration requests through the Rails middleware/controller/view stack, rather than Puma/network sockets. Each redirect is measured separately. It records request-thread CPU time, wall time, SQL event counts/duration, and controller view runtime. These are per-request costs without queueing, not saturation throughput or browser rendering times. Background delivery execution is excluded, but synchronous effects and enqueue costs remain included.

Five sequential journeys per configuration; the first journey is excluded as warm-up. Values below are medians of the remaining four observations. Ruby 3.2.3, bcrypt cost 12. All requests succeeded. The YJIT-enabled run preceded the disabled run; the database/cache state evolved slightly, so this is a small diagnostic comparison, not a controlled statistically robust benchmark.

| Request (redirect excluded) | CPU, YJIT off | CPU, YJIT on | SQL queries, off/on | View runtime, off/on |
| --- | ---: | ---: | ---: | ---: |
| Signup POST | 388 ms | 378 ms | 31 / 31 | — |
| Login POST | 344 ms | 336 ms | 4 / 4 | — |
| Reading GET | 219 ms | 161 ms | 125 / 125 | 161 / 107 ms |
| Check-in POST | 47 ms | 50 ms | 31 / 31 | — |
| Stats GET | 199 ms | 148 ms | 65 / 64 | 128 / 87 ms |

Wall times were within about a millisecond of thread CPU in these observations. Reading SQL duration medians were 21 ms off / 17 ms on; stats SQL duration 20 ms off / 13 ms on. SQL duration is nested in the request/view timings, not additive. Median HTML response sizes were about 156 KB for reading and 393 KB for stats. The warmed reading and stats requests were served in roughly 0.15–0.22 seconds in isolation; the earlier minute-long burst latencies are not their isolated execution cost.

## Findings and priorities

- Signup and login are the largest individual request CPU costs measured. BCrypt is intentionally expensive. Keep its strength; remove the load harness's redundant immediate login when testing normal new-user arrival behavior. These measurements do not attribute every signup millisecond exclusively to hashing.
- Reading is slightly more expensive than stats in this fixture. Both are rendering-heavy and worth optimizing. Reading's 125 SQL events warrant identifying repeated queries; stats' large HTML warrants lazy collapsed lists and carefully scoped shared fragment caching.
- Check-in's POST itself costs about 50 ms. Its redirect renders another reading page, which costs more. Moving synchronous side effects off the request can help, but is not the first CPU target suggested by these numbers.
- YJIT reduced observed reading/stats CPU by roughly 26–27% in this small sample, with little authentication benefit. Check-in showed no measured improvement. Do not extrapolate this directly to a 400-user capacity gain.
- Next implementation target: profile repeated reading-page queries/view components, then lazy stats lists and shared HTML caching. Measure again sequentially before another burst. Avoid changing bcrypt strength or adding worker processes beyond the CPU budget blindly.

## Reproduction and artifacts

Harness: `script/burst_test/profile_requests.rb`. It requires `ISOLATED_BURST=yes`, the existing disposable fixture, and `/burst` output mount. Use the same network-disabled Docker setup as the burst harness, but run `bundle exec rails runner /burst/profile_requests.rb` without starting Puma or queue workers. Never run this script against production: it creates synthetic accounts/check-ins.

Enable YJIT explicitly with `RUBY_YJIT_ENABLE=1`. Disable it by unsetting that variable and using `RUBYOPT=--disable-yjit`. **Do not use `RUBY_YJIT_ENABLE=0` as an off switch**: the first diagnostic run used that value and Ruby reported YJIT active. The results are labeled by the actual runtime `RubyVM::YJIT.enabled?` value, and the saved script now names its output from that value too. The earlier 400-user run did not record runtime YJIT status, so do not assume its setting from these profiles.

Raw private results: `tmp/burst-dwyk02TA/shared/request-profile-0.json` (disabled) and `request-profile-1.json` (enabled). Logs: `tmp/single-profile-no-yjit.log` and `tmp/single-profile.log`. Raw files stay ignored. The disposable database now has ten additional profiling users; refer to the saved interrupted summary for the original burst's counts.
