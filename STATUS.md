# venueOS status audit

Audited 8 December 2026, branch `main` at `b5c0a1f` (clean tree). Source of truth: the "VenueOS — Events & Marriage Hall
Booking SaaS Blueprint" dated 23 November 2026. It is not in the repo; it was supplied from outside it. The audit changed
no code. **Updated 10 December 2026** after the critical fixes of section 0: the rows they touch show the new state.

Status key: ✅ done · 🟡 partial or unverified · ❌ not started · ⚠️ different from the blueprint.

## 0. Critical fixes (10 December 2026)

Prepared for branch `fix/critical-booking-and-build`; not pushed or merged.

| Audit bug | State | Fix |
| --- | --- | --- |
| 1 Re-quoting moves sessions (double booking) | ✅ fixed | Re-quote reads times in the workspace zone when the venue has none; new venues store the workspace zone |
| 3 Expired hold can be extended and confirmed | ✅ fixed | The API refuses both; a database trigger refuses it too |
| 4 Added hall not blocked for existing bookings | ✅ fixed | The hall is blocked at once; if it is already taken the change is refused (`409`) |
| 5 Past dates can be held | ✅ fixed | Refused by the venue's date: hold, re-hold, restore to a hold, new or moved session |
| 2 Production build blocks every script | ✅ fixed | Pages render per request, so scripts carry the nonce. The policy is unchanged |
| CI tests only the dev server | 🟡 job added, not yet run | `e2e-production` in `ci.yml`; its steps' equivalent passed locally |
| A slot template edit moved untouched sessions on re-quote | ✅ fixed | Sessions keep their booked times; the template applies to new sessions and changed slots |

**Added: past records.** With `bookings.record_past` (Owner and Branch manager) a past draft can be recorded as CONFIRMED:
no hold, no automatic email, overlaps refused, audited (docs/05 section 2).

**Still open from this work**

- **Existing data may hold shifted sessions.** Back up, then run `packages/db/scripts/repair-shifted-sessions.sql` in report
  mode on each real database. It has not been run on real data. Rows it marks `blocked_by` are real double bookings.
- **Editing a slot template says nothing about the bookings that already use it** (nothing changes on them). Proposed, not
  built: list the affected future bookings and ask before saving.
- **A past record cannot carry the register's own price.** It is priced from today's catalogue and the only lever is the
  discount, capped by role. Where the old total differs, the balance stays in receivables and it never becomes COMPLETED.
- A past record's date or time cannot be corrected (cancel it and record it again). The draft preview of a quotation can
  show the template's new times although saving keeps the booked ones.
- Changing a venue's time zone through the API reinterprets its existing bookings, and the quotation email summary uses the
  workspace zone, not the venue's (both found by reading).
- Past dates are checked by day only, so an earlier slot of today can still be held (and cannot be recorded as past).
- The web app still shows Confirm and Extend on a lapsed hold; the API answers with an error.
- Removing a hall from a combined space leaves existing bookings' blocks (intended). Deactivating a space still does not
  check its future bookings.
- One `ECONNRESET` between the web proxy and the API during the first production journey run (email verification failed
  with "Something went wrong"); not seen again. The likely cause, not confirmed, is the API's 5 s keep-alive.
- On this machine under load the payments journey once exceeded the 120 s test timeout; a later full run passed.

## 1. Summary

- **About 70% of the blueprint MVP is built** (a judgement across the 12 modules in table D, not a measurement). Foundations are strong; reporting, messaging and pilot operations are thin.
- **Built, in development mode:** signup, venue setup, calendar with quick hold, leads, customers, quotations with PDF, hold → confirm → cancel, payments with receipts, refunds, receivables, staff, roles and audit log.
- **The production build works again** (section 0); all 8 browser journeys pass against `next build` + `next start`.
- **The double-booking, expired-hold, combined-space and past-date faults the audit reproduced are fixed** (section 0). Existing data still needs the report script.
- **Missing from the MVP:** dashboard and reports, WhatsApp/SMS sending, confirmation and event-reminder messages, public web inquiry form, and UI to add or change sessions on a held or confirmed booking.
- **Missing for a paying tenant:** deployment, Sentry, uptime checks, tested backups, any platform-admin or billing tool.
- **Tenant isolation:** no break found. Forced RLS, a non-superuser app role and per-route isolation tests are in place.

## 2. Build health

Run on Windows 11, Node 24.18.0, pnpm 12.21.0, Postgres in Docker. Results of 10 December 2026, after the fixes.

| Step | Result | Notes |
| --- | --- | --- |
| `pnpm install --frozen-lockfile` | ✅ pass | |
| `prisma validate` | ✅ pass | |
| `pnpm typecheck` | ✅ pass | 12 of 12 tasks |
| `pnpm lint` | ✅ pass | ESLint with zero warnings, plus Prettier |
| `pnpm build` | ✅ pass | 8 of 8 tasks |
| Unit tests: shared, templates, web | ✅ pass | 152, 59, 112 |
| `test:constraints`, db, worker | ✅ pass | 59, 51, 100 (run one suite at a time) |
| API tests | ✅ pass, with a caveat | 1023 of 1023 with `--maxWorkers=2`; default parallelism overloads this machine |
| Playwright journeys, production build | ✅ pass | 8 of 8, plus 14 CSP nonce checks (`e2e/csp-nonce.spec.ts`). Standalone server: nonces checked on 8 pages |
| Playwright journeys, dev server (as CI runs them) | 🟡 not rerun | At audit time 7 of 8 on the first run, the eighth passed alone |
| CI run history | 🟡 not checked | `.github/workflows/ci.yml` exists; `gh` is not installed here |
| Dependency audit, secret scan | 🟡 not run | CI jobs exist for both |

Local environment notes (not code defects):

- "Unable to start a transaction in the given time" appeared only under load on this machine's small Docker VM. Check that connection and transaction limits are adequate when sizing the real database.
- A native Windows PostgreSQL already uses port 5432, so the project database ran on `POSTGRES_PORT=5434`.
- Another project of yours uses port 3000, so the web app ran on port 3100.
- In the first parallel `pnpm test`, one Postgres backend in the container crashed (`exited with exit code 2`). It did not recur when suites ran one at a time.

## 3. Status tables

### A. Foundations

| Item | Status | Evidence | Gap |
| --- | --- | --- | --- |
| Monorepo, shared types | ✅ | `pnpm-workspace.yaml`, `turbo.json`, `packages/shared`, `packages/api-client` | |
| Next.js app | ✅ | `apps/web/src/features/*` | |
| Workers | ✅ | `apps/worker`, job names in `packages/shared/src/jobs.ts` | No event-reminder or confirmation job |
| API layer | ⚠️ | Separate NestJS REST API, `apps/api`; `docs/adr/0002-nestjs-backend.md` | Blueprint: Next.js server actions and route handlers |
| Auth library | ⚠️ | Own implementation: argon2id, hashed server-side session tokens, `apps/api/src/modules/auth` | Blueprint: Better Auth or Auth.js |
| Tenant memberships | ✅ | `memberships`, tenant switch, invitations | |
| Roles as permission bundles with max discount % | ✅ | `packages/shared/src/permissions.ts`, `modules/roles`, check in `apps/api/src/pricing/quote.ts:281-304` | |
| Phone / OTP login | ❌ | Email and password only | |
| `tenant_id` on tenant tables, RLS | ✅ | `migrations/20261123073702_init/migration.sql:1384-1394,1655-1701`; later tables enable it in their own migrations | |
| `app.tenant_id` set per transaction | ✅ | `packages/db/src/tenant-db.ts` | |
| Non-superuser app role; no tenant sees nothing | ✅ | `packages/db/tests/db-constraints.test.mjs` (passed) | |
| Tenant subdomains, custom domains | ❌ | `resolve_tenant()` exists in SQL; no app calls it | |
| Entitlements: plan limits | 🟡 | `plan-limits.service.ts` enforces venues, spaces, users | `emailsPerMonth` and `customDomain` never enforced; no message credits; `trialEndsAt` is set at signup and never read, so trials do not expire |
| Entitlements: feature flags | ❌ | No code | |
| Audit log on writes (who, what, before/after) | ✅ | `AuditService.record` in the same transaction across business modules; the worker writes SYSTEM rows | Login, session and password changes do not write audit rows (login attempts are stored separately) |

### B. Data model

- **All 32 blueprint tables exist** (`packages/db/prisma/schema.prisma`, 10 migrations).
- **Missing:** none.
- **Extra (14):** `tenant_counters`, `user_credentials`, `auth_sessions`, `auth_tokens`, `invitations`, `login_attempts`, `auth_requests`, `quotations`, `receipt_files`, `refund_requests`, `vendor_assignments`, `expenses`, `inventory_items`, `inventory_movements`.
- **No marriage-hall-specific table or column names.** Such words appear only in comments and examples.
- **Schema only, no feature code:** `vendors`, `vendor_assignments`, `expenses`, `inventory_items`, `inventory_movements`, `message_templates`.
- **Columns that nothing uses:** `event_types.default_package_id` (blueprint: event type has a default package).

| Item | Status | Gap |
| --- | --- | --- |
| Tables | ✅ | |
| Timezone per venue | 🟡 | New venues store the workspace zone; older ones fall back to it. No UI to change it |
| Currency per venue | ⚠️ | Currency is per tenant |

### C. Core booking engine

| Item | Status | Evidence | Gap |
| --- | --- | --- | --- |
| Exclusion constraint (btree_gist, half-open ranges) | ✅ | `init/migration.sql:1536-1541`; constraint tests pass | |
| Setup and cleanup buffers | ✅ | `bookings/core/booking-writer.service.ts:140-166`, `booking/timing.ts` | |
| Combined spaces write one row per component | ✅ | `quote-builder.service.ts`, `spaces.service.ts` (`blockAddedComponents`) | |
| Lifecycle states and transitions | ✅ | `packages/shared/src/booking-states.ts` | |
| Re-confirm fails if the slot was taken | ✅ | restore and rehold conflict tests, `bookings.int-spec.ts:526,546` | |
| Hold-expiry job frees occupancy | ✅ | `apps/worker/src/bookings/hold-jobs.ts`, every 5 minutes; confirm and extend check expiry too | |
| Multi-session bookings | 🟡 | API supports add, update, cancel session | Web UI cannot add or update a session |
| Pricing order | ✅ | `apps/api/src/pricing/quote.ts:195-414`: rent → date rules → per-head × max(guests, minimum) → add-ons → discount → tax; unit tests | |
| Discount capped by role | ✅ | Over-limit discount is rejected | No "confirm with approval" flow for sales agents (blueprint roles table) |
| Quotation frozen into line items | ✅ | `booking-writer.service.ts`, `booking_line_items`, quotation snapshot | |
| Quotation versioning | ✅ | An unsent draft is updated in place, otherwise a new version | |
| Guest-count change creates a new version | 🟡 | API only (`PATCH /v1/bookings/{id}/sessions/{sessionId}`) | No UI to change guests or to record acceptance; the Edit button is for drafts only (`booking-detail.tsx:484-491`) |
| Token on hold, advance % to confirm, owner override | ✅ | `payments/core/schedule.service.ts`, `bookings.service.ts:583-653` | |
| Balance due N days before | ✅ | `packages/shared/src/payment-schedule.ts:63-71`; reminder job | |
| Refunds as `REFUND` payments with approver | ✅ | `payments/refunds.service.ts`; a different person approves unless only one approver exists | |
| Cancellation policy → refund % | ✅ | `bookings.service.ts:656-714` | |
| Local rules (closing time, guest cap, menu limits) | 🟡 | `latestEndTime`, `maxGuests` in `booking/timing.ts`; past dates refused | No menu limits, no minimum notice |

### D. MVP modules (blueprint list)

| # | Module | Status | What exists | Gap |
| --- | --- | --- | --- | --- |
| 1 | Onboarding and setup wizard | 🟡 | Signup, email verification, wizard: venue → spaces → slots → prices → package (`features/setup/wizard.tsx`) | No tax or language step; menus are added later in the catalogue |
| 2 | Venues and spaces | 🟡 | Multi-venue, capacity, combined spaces, buffers | No venue timezone field, no photo upload |
| 3 | Availability calendar | ✅ | Month and week, per space and slot, held/confirmed colours, quick hold (`calendar-page.tsx`, `availability.service.ts`) | A failed quick hold leaves a draft booking behind (read from `quick-hold-dialog.tsx`, not reproduced) |
| 4 | Leads and inquiries | 🟡 | Six sources, seven stages, assignment, follow-up emails and dashboard card | No public web inquiry form; no WhatsApp capture (source is typed by staff) |
| 5 | Quotations | 🟡 | Builder, server-side preview, versions, PDF, email send | WhatsApp share is a `wa.me` text summary with no PDF or link; no UI to mark accepted; English only |
| 6 | Bookings | 🟡 | List, detail, hold, extend, confirm, cancel, restore, rehold, cancel session | No UI to add or edit sessions; booking and session custom fields can be defined but are never captured |
| 7 | Packages, menus, add-ons | ✅ | `features/catalogue`, per-head with minimum guests, four add-on pricing types | |
| 8 | Payments and receipts | ✅ | Schedule, cash/bank/cheque/card/wallet, receipt PDF and email, cheque clear/bounce, reversals, refunds, receivables | Race noted in section 5 |
| 9 | Customers | 🟡 | Profile, custom fields, sealed sensitive values, duplicate warning by phone or email | History shows leads only, not bookings or payments (`customer-detail.tsx:319`) |
| 10 | Notifications | 🟡 | Email: quotation, receipt, payment due, hold expiring and expired, lead, staff, auth | No WhatsApp or SMS sending; no booking-confirmed or event-reminder message (`eventReminderDays` setting does nothing); templates not editable per tenant |
| 11 | Dashboard and reports | ❌ | Dashboard has follow-ups and payments cards; separate receivables page | No occupancy, revenue, conversion-by-agent or upcoming-events report; `report.view` and `report.financial` permissions are unused |
| 12 | Staff, roles, audit log UI | ✅ | `features/staff`, `features/roles`, `features/audit` | |

The repo's own scope (`docs/01-product-scope.md`) lists 14 MVP modules and includes event sheet, vendors, expenses and
inventory, which the blueprint puts in Phase 2. None of those three is built. Decide which scope the pilot follows.

### E. Cross-cutting

| Item | Status | Evidence | Gap |
| --- | --- | --- | --- |
| Urdu / English | ⚠️ | `apps/web/src/i18n/config.ts`: `LOCALES = ['en']` | No Urdu; docs now say Arabic later |
| RTL readiness | 🟡 | next-intl, logical CSS enforced by lint | Never exercised with an RTL locale |
| Currency | 🟡 | Per tenant, with ISO minor units | Not per venue; signup defaults to PKR |
| Timezone per venue | 🟡 | Column exists; set at creation | No UI |
| Test: double booking | ✅ | `db-constraints.test.mjs`, `bookings.int-spec.ts:112,130` | |
| Test: combined-space conflict | ✅ | `bookings.int-spec.ts:148` | |
| Test: cancel frees slot | ✅ | `bookings.int-spec.ts:435` | |
| Test: tenant isolation | ✅ | `tenant-isolation-sweep.int-spec.ts` requires a case for every non-public route | |
| Test: hourly, full-day, timezone changes | 🟡 | `bookings.int-spec.ts` (venue without a zone, venue day for past dates) | No daylight-saving case on the booking endpoints |
| Structured logs | ✅ | pino with redaction, health and readiness, dead-letter check | |
| Sentry, uptime checks | ❌ | `SENTRY_DSN` is in env examples; no code reads it | |
| Backups | 🟡 | Described in `docs/08-deployment-and-ops.md` | No configuration or restore test in the repo |
| Env and secrets | ✅ | `.env` ignored, env validated at startup, examples hold fake values | |
| Hosting and deploy | 🟡 | Dockerfiles for api, web, worker; `docker-compose.apps.yml` | No infrastructure code or deploy pipeline |
| Platform admin (tenants, plans, flags, impersonation) | ❌ | Only a `PLATFORM_ADMIN` actor type | Suspending a tenant or changing a plan needs SQL |

### F. Phase 2 and 3

| Item | Status | Started |
| --- | --- | --- |
| Event sheet (BEO) | ❌ | Setup and kitchen notes fields only |
| Customer portal, public booking page | ❌ | Nothing |
| Online payments | ❌ | `ONLINE_GATEWAY` method value only |
| Vendors | ❌ | Tables and permissions |
| Expenses and inventory | ❌ | Tables and permissions |
| Multi-branch reports | ❌ | Nothing |
| Marketplace | ❌ | Nothing |
| AI features (all four) | ❌ | Nothing |

## 4. Deviations and unresolved decisions

| Topic | What the code shows |
| --- | --- |
| API | NestJS service instead of Next.js server actions (ADR 0002) |
| Auth library | Decided by building it in-house; no phone OTP and no OTP provider |
| PDFs | Playwright Chromium rendering HTML, not React-PDF (ADR 0006) |
| Messaging | Email only, SES or SMTP (ADR 0005). WhatsApp: Cloud API or BSP and template ownership are undecided |
| Payment gateways | Undecided; no provider interface exists yet |
| Subscription billing | Undecided; `subscriptions` rows are created, nothing bills them |
| Hosting | Docs choose AWS (ECS or EC2 with RDS); nothing is provisioned from the repo |
| Urdu UI scope | English only, including receipts, which is less than either option in the blueprint |
| Plan limits | `packages/db/prisma/seed.ts` differs from the blueprint: Growth 3 venues / 15 spaces / 20 users (blueprint 2 / 10 / 15); Enterprise capped at 50 / 500 / 200 (blueprint unlimited). Placeholder PKR prices are seeded |
| Product name | Still `venueOS` |
| Docs drift | `README.md` status says the next work is module 1; modules through payments are built |

## 5. Bugs, security issues, tech debt

### Reproduced against a locally running stack

As found on 8 December. All five are now fixed (section 0); the text is kept as the record of what was wrong.

**1. Critical: re-quoting moves sessions and causes double booking.**
`apps/api/src/modules/bookings/bookings.service.ts:1004` uses `b.venue.timezone ?? 'UTC'`. Everywhere else uses
`?? tenant.timezone`. The venue form never sends a timezone (`venues.service.ts:113` stores null).

- Hourly: held Hall A 18:00-22:00 (Karachi), then cancelled a *different* session in the same booking. The occupancy became 13:00-17:00, and a second booking for 18:00-22:00 was accepted.
- Full day: held 20 April, then changed only the guest count. The booking moved to 19 April, and a second booking for 20 April was accepted.
- Fixed slots (lunch, dinner) take their times from the slot template and keep the right time of day.
- By reading the code, adding a session and changing the discount go through the same function.

**2. Critical: the web app is dead in a production build.**
`apps/web/src/proxy.ts` sends a Content Security Policy with a new nonce per request, but most pages are prerendered at
build time, so their script tags carry no nonce and the browser blocks them all.

- On the production server, `/signup`, `/forgot-password`, `/`, `/calendar`, `/bookings` and `/setup` returned 0 scripts with a nonce. `/login`, `/verify-email`, `/reset-password` and `/accept-invite` had one on every script.
- Confirmed on `node .next/standalone/apps/web/server.js`, which is what `apps/web/Dockerfile` runs (checked `/login`, `/signup`, `/forgot-password`).
- Likely cause: commit `12150de` (English-only) removed the `cookies()` read from `src/i18n/request.ts`, which had been forcing every page to render per request.
- Not caught because CI runs the journeys on the dev server. The container health check requests `/login`, which still works, so a broken deployment would report healthy.

**3. High: expired holds can still be extended and confirmed.** With `hold_expires_at` three days in the past and the
sweep not yet run, `extend-hold` returned 200 and `confirm` returned 200 (`bookings.service.ts:550-653`).
`docs/05-business-rules.md` says both re-check the time. The window is normally minutes, but unlimited if the worker is down.

**4. High: editing a combined space does not re-block existing bookings.** Held Hall A+B, added the Lawn to that combined
space, then held the Lawn for the same date and slot: accepted (`spaces.service.ts:239-248`). Deactivating a space also
does not check its future bookings (read, not reproduced).

**5. Medium: past dates can be held.** A hold dated 5 January 2020 was accepted.

### Found by reading, not reproduced

- **Payment total race (medium):** cheque clear and bounce, reversal, refund payment and the refund-request limit compute totals without locking the booking row (`payments/core/ledger.service.ts`). Recording a payment is serialised by the receipt counter.
- **Occupancy defence in depth (low):** the app role can UPDATE and DELETE `space_occupancies`, and the trigger that derives `active` runs on insert only. An app bug could deactivate a row and defeat the constraint.
- **Same-tenant references (low):** composite foreign keys cover four relations only; the rest relies on the load-then-write rule in code.
- **Rate limiting (low):** the per-IP request throttle is in memory, so it resets on restart and is per instance.

### Tenant isolation

No break found. This rests on reading the RLS and `TenantDb` code and on the passing constraint and isolation tests, not
on a penetration test.

## 6. Remaining work for a paying pilot with 3 halls

Sizes are rough: S about a day or less, M a few days, L one to three weeks.

### P0: before any hall enters real bookings

| Work | Size |
| --- | --- |
| Run the shifted-session report on real data and repair what it finds | S |
| Refuse or warn on deactivating a space with future bookings | S |
| UI to add and edit sessions on held and confirmed bookings, and to record quotation acceptance | M |
| Deploy staging and production, secrets, HTTPS, email domain | L |
| Automated backups with point-in-time recovery, and one tested restore | M |
| Sentry and uptime checks | S |
| Lock the booking row in all money-changing paths | S |

### P1: needed for the halls to leave the register and keep using it

| Work | Size |
| --- | --- |
| Dashboard: upcoming events, occupancy, revenue, conversion by agent | L |
| Booking-confirmed and event-reminder messages | S |
| Printable event sheet for kitchen and decor (Phase 2 in the blueprint, MVP in the repo scope) | M |
| WhatsApp sending (Cloud API or BSP), starting with quotation, confirmation and payment due; start template approval early | L |
| Urdu on receipts and quotations | M |
| Bulk CSV import of the old paper or Excel register (single old events can be recorded by hand since 10 December) | M |
| Own price (the register's total) on a past record | S |
| Warn, listing affected bookings, when a slot template in use is edited | S |
| Customer history with bookings and payments | S |
| Minimal platform admin: list tenants, suspend, change plan | M |
| Venue timezone field in the UI | S |

### P2: after the pilot starts

| Work | Size |
| --- | --- |
| Public web inquiry form and tenant subdomains | M |
| Subscription billing, trial expiry, message credits, feature flags | L |
| Phone / OTP login | M |
| Booking and session custom fields (definable today, never captured) | S |
| Discount approval flow | M |
| Event-type default package, venue photos, editable message templates | M |
| Tighten `space_occupancies` grants and trigger | S |
| Align seeded plan limits and the README with the decisions | S |
