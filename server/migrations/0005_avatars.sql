-- 2026-11-21 (대표): a profile photo per account, shown on the Filter Market. The photo itself is in R2, encrypted with the
-- Worker's AVATAR_KEY (AES-GCM); here only its version (the time it was set, null for none), whether moderation hid it, and
-- its reports.
ALTER TABLE accounts ADD COLUMN avatar_version INTEGER;
ALTER TABLE accounts ADD COLUMN avatar_hidden INTEGER NOT NULL DEFAULT 0;
ALTER TABLE accounts ADD COLUMN avatar_reports INTEGER NOT NULL DEFAULT 0;
CREATE TABLE avatar_reports (
  owner_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  reason TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (owner_id, account_id)
);
