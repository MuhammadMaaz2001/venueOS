-- Finds, and on request repairs, sessions moved by the "UTC fallback" bug: in a venue without a time zone of its own,
-- re-quoting a booking read the stored times as UTC, so the session and its occupancy rows moved.
--
-- BACK UP THE DATABASE FIRST. Connect as a superuser: it reads every workspace, which RLS hides from the other roles.
--
--   report only (changes nothing):
--     psql "$ADMIN_DATABASE_URL" -f packages/db/scripts/repair-shifted-sessions.sql
--   repair the rows marked SHIFTED:
--     psql "$ADMIN_DATABASE_URL" -v apply=1 -f packages/db/scripts/repair-shifted-sessions.sql
--   also repair REVIEW rows you have checked with the venue:
--     psql "$ADMIN_DATABASE_URL" -v apply=1 -v also=<session id>,<session id> -f ...
--
-- Verdicts
--   SHIFTED  moved by a change to ANOTHER session, so nobody can have asked for it. Safe to repair.
--   REVIEW   matches the bug exactly, but the same change edited this session, so it may be intended. Ask the venue.
--   MANUAL   moved by the bug and changed again afterwards. Correct it by hand.
--   CHECK    a draft re-priced in place (no history is left) with times the bug could have moved. Confirm with the venue.
--
-- `blocked_by` names a booking that has since taken the real slot: a true double booking. Such a row is never repaired
-- here; one of the two customers has to be moved. Repaired bookings also need their quotation, price (date rules) and
-- payment due dates checked: this script only puts the times and the calendar back.

\set ON_ERROR_STOP on
\if :{?apply}
\else
  \set apply 0
\endif
\if :{?also}
\else
  \set also ''
\endif

BEGIN;

CREATE TEMP TABLE sessions_in_scope ON COMMIT DROP AS
SELECT s.id AS session_id, s.booking_id, s.tenant_id, b.venue_id, t.slug, v.name AS venue, b.number, b.status::text AS status,
       t.timezone AS tz, sl.mode::text AS mode, s.starts_at, s.ends_at
FROM booking_sessions s
JOIN bookings b ON b.id = s.booking_id
JOIN venues v ON v.id = b.venue_id
JOIN tenants t ON t.id = s.tenant_id
LEFT JOIN slot_templates sl ON sl.id = s.slot_id
WHERE v.timezone IS NULL AND s.status = 'ACTIVE'
  -- Already repaired by an earlier run of this script.
  AND NOT EXISTS (
    SELECT 1 FROM audit_logs a
    WHERE a.tenant_id = s.tenant_id AND a.entity_type = 'booking' AND a.entity_id = s.booking_id
      AND a.action = 'booking.session.repair_times' AND a.after ->> 'sessionId' = s.id
  );

-- Every stored value of a session: one per quotation version, then the row as it is now.
CREATE TEMP TABLE history ON COMMIT DROP AS
SELECT c.session_id, q.version, (e ->> 'startsAt')::timestamptz AS starts_at, (e ->> 'endsAt')::timestamptz AS ends_at
FROM sessions_in_scope c
JOIN quotations q ON q.booking_id = c.booking_id
CROSS JOIN LATERAL jsonb_array_elements(q.line_items -> 'sessions') e
WHERE e ->> 'id' = c.session_id
UNION ALL
SELECT session_id, 2147483647, starts_at, ends_at FROM sessions_in_scope;

CREATE TEMP TABLE steps ON COMMIT DROP AS
SELECT h.session_id, h.version, h.prev_start, h.prev_end,
       -- What the bug does: read the stored instant as UTC wall-clock time (HOURLY), or move to its UTC date.
       CASE WHEN c.mode = 'HOURLY' THEN
              h.starts_at = (h.prev_start AT TIME ZONE 'UTC') AT TIME ZONE c.tz
              AND h.ends_at = (h.prev_end AT TIME ZONE 'UTC') AT TIME ZONE c.tz
            ELSE
              h.starts_at = ((h.prev_start AT TIME ZONE 'UTC')::date + (h.prev_start AT TIME ZONE c.tz)::time) AT TIME ZONE c.tz
       END AS bug,
       -- The audit row of that version proves nobody edited this session in it.
       EXISTS (
         SELECT 1 FROM audit_logs a
         WHERE a.tenant_id = c.tenant_id AND a.entity_type = 'booking' AND a.entity_id = c.booking_id
           AND (a.after ->> 'quoteVersion')::int = h.version
           AND (a.action IN ('booking.session.cancel', 'booking.session.add')
                OR (a.action = 'booking.session.update' AND a.after ->> 'sessionId' <> c.session_id))
       ) AS untouched
FROM (
  SELECT history.*,
         lag(starts_at) OVER w AS prev_start,
         lag(ends_at) OVER w AS prev_end
  FROM history
  WINDOW w AS (PARTITION BY session_id ORDER BY version)
) h
JOIN sessions_in_scope c USING (session_id)
WHERE h.prev_start IS NOT NULL AND (h.starts_at <> h.prev_start OR h.ends_at <> h.prev_end);

CREATE TEMP TABLE findings ON COMMIT DROP AS
WITH first_bug AS (
  SELECT DISTINCT ON (session_id) session_id, version, prev_start, prev_end FROM steps WHERE bug ORDER BY session_id, version
)
SELECT c.*, f.prev_start AS good_start, f.prev_end AS good_end,
       CASE
         WHEN EXISTS (SELECT 1 FROM steps s WHERE s.session_id = c.session_id AND s.version >= f.version AND NOT s.bug) THEN 'MANUAL'
         WHEN EXISTS (SELECT 1 FROM steps s WHERE s.session_id = c.session_id AND s.version >= f.version AND NOT s.untouched) THEN 'REVIEW'
         ELSE 'SHIFTED'
       END AS verdict
FROM sessions_in_scope c
JOIN first_bug f USING (session_id)
UNION ALL
SELECT c.*, NULL, NULL, 'CHECK'
FROM sessions_in_scope c
WHERE NOT EXISTS (SELECT 1 FROM first_bug f WHERE f.session_id = c.session_id)
  AND (c.mode = 'HOURLY' OR (c.starts_at AT TIME ZONE 'UTC')::date <> (c.starts_at AT TIME ZONE c.tz)::date)
  AND EXISTS (
    SELECT 1 FROM audit_logs a
    WHERE a.tenant_id = c.tenant_id AND a.entity_type = 'booking' AND a.entity_id = c.booking_id
      AND a.after ->> 'newVersion' = 'false'
  );

\echo 'Sessions to look at (times are venue-local):'
SELECT f.verdict, f.slug AS workspace, f.venue, f.number AS booking, f.status, f.session_id,
       to_char(f.starts_at AT TIME ZONE f.tz, 'YYYY-MM-DD HH24:MI') AS now_starts,
       to_char(f.good_start AT TIME ZONE f.tz, 'YYYY-MM-DD HH24:MI') AS should_start,
       (SELECT string_agg(DISTINCT coalesce(ob.number, ob.id), ', ')
        FROM space_occupancies mine
        JOIN space_occupancies other
          ON other.space_id = mine.space_id AND other.active AND other.session_id <> mine.session_id
         AND tstzrange(other.starts_at, other.ends_at, '[)') && tstzrange(
               mine.starts_at + (f.good_start - f.starts_at), mine.ends_at + (f.good_end - f.ends_at), '[)')
        JOIN booking_sessions os ON os.id = other.session_id
        JOIN bookings ob ON ob.id = os.booking_id
        WHERE mine.session_id = f.session_id) AS blocked_by
FROM findings f
ORDER BY f.verdict, f.slug, f.starts_at;

\if :apply
  CREATE TEMP TABLE to_repair ON COMMIT DROP AS
  SELECT * FROM findings
  WHERE verdict = 'SHIFTED' OR (verdict = 'REVIEW' AND session_id = ANY (string_to_array(:'also', ',')));

  DO $$
  DECLARE
    f record;
  BEGIN
    FOR f IN SELECT * FROM to_repair LOOP
      BEGIN
        UPDATE space_occupancies
           SET starts_at = starts_at + (f.good_start - f.starts_at), ends_at = ends_at + (f.good_end - f.ends_at)
         WHERE session_id = f.session_id;
        UPDATE booking_sessions SET starts_at = f.good_start, ends_at = f.good_end WHERE id = f.session_id;
        INSERT INTO audit_logs (id, tenant_id, actor_type, action, entity_type, entity_id, venue_id, before, after)
        VALUES (gen_random_uuid()::text, f.tenant_id, 'SYSTEM', 'booking.session.repair_times', 'booking', f.booking_id,
                f.venue_id, jsonb_build_object('sessionId', f.session_id, 'startsAt', f.starts_at, 'endsAt', f.ends_at),
                jsonb_build_object('sessionId', f.session_id, 'startsAt', f.good_start, 'endsAt', f.good_end));
        RAISE NOTICE 'repaired session %', f.session_id;
      EXCEPTION WHEN exclusion_violation THEN
        RAISE WARNING 'NOT repaired, the real slot is taken: session % (booking %)', f.session_id, coalesce(f.number, f.booking_id);
      END;
    END LOOP;
  END $$;
\else
  \echo 'Report only: nothing was changed.'
\endif

COMMIT;
