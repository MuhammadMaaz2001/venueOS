-- A hold ends exactly at hold_expires_at, whether or not the 5-minute sweep has released it (docs/05 section 18). The API
-- refuses to confirm or extend a lapsed hold; this trigger is the backstop. Releasing it (EXPIRED), cancelling it and
-- every change that does not keep it alive longer are still allowed.

CREATE OR REPLACE FUNCTION bookings_guard_expired_hold() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF OLD.status = 'TENTATIVE' AND OLD.hold_expires_at <= now()
     AND (NEW.status = 'CONFIRMED'
          OR (NEW.status = 'TENTATIVE'
              AND (NEW.hold_expires_at IS NULL OR NEW.hold_expires_at > OLD.hold_expires_at))) THEN
    RAISE EXCEPTION 'bookings_hold_expired: the hold has ended'
      USING ERRCODE = 'check_violation', CONSTRAINT = 'bookings_hold_expired';
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER guard_expired_hold BEFORE UPDATE ON "bookings"
  FOR EACH ROW EXECUTE FUNCTION bookings_guard_expired_hold();
