-- Old events entered from the paper register (docs/05 section 2): when such a record was made. The jobs email nothing
-- about a booking that has it.
ALTER TABLE "bookings" ADD COLUMN "recorded_past_at" TIMESTAMPTZ(6);

-- Permission back-fill for the two system roles that get it by default (lift FORCE RLS for the statement, put it back;
-- same technique as the earlier migrations).
ALTER TABLE "roles" NO FORCE ROW LEVEL SECURITY;
UPDATE "roles" SET "permissions" = array_append("permissions", 'bookings.record_past')
 WHERE "is_system" AND "name" IN ('Owner', 'Branch manager')
   AND NOT ('bookings.record_past' = ANY("permissions"));
ALTER TABLE "roles" FORCE ROW LEVEL SECURITY;
