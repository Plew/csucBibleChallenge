# Reading credit rules

- A check-in stores the actual date in the challenge's configured timezone. Eastern Time (US & Canada) observes EST and EDT. Users can configure a personal timezone for email and push reminder delivery, while reading credit dates remain anchored to the challenge's timezone.
- Reading ahead is allowed and saved. Future readings enter the due-to-date Completion % only when their scheduled day arrives.
- Completion % on personal, group, leaderboard, and admin statistics is completed due readings divided by all due readings, through today in the challenge's timezone, subject to configured statistics dates. Catching up restores completion credit. Future readings do not offset missed past readings or inflate completion over 100%.
- When streak freezes are enabled, a freeze protects every scheduled chapter on its date for Completion and On Target, including after late catch-up. Actual chapter totals never include freeze credits.
- On Target otherwise counts only readings completed on their scheduled date. Early and late check-ins never earn on-target credit. Group On Target preserves the average of rounded member percentages.
- Existing records are not rewritten. Resubmitting a completion cannot replace its original date.
- Pre-existing whole-plan fields in legacy UserChallengeStats/GroupChallengeStats and participant/challenge API completion_rate retain their existing contracts; this fix does not redefine those fields.

Regression tests cover early/on-time/late check-ins, summer/winter midnight, daylight saving transitions, different challenge zones, spoofed dates, duplicate submissions, completion of every due reading midway through a challenge, and future readings not offsetting missed readings. Request tests cover admin HTML/CSV and authenticated API reports.

CI runs the full suite on branch pushes, pull requests, and version tags. Production deployment remains gated on passing checks for version tags only.
