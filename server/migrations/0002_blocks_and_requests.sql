-- Blocks live with the account, so they hold when a nickname changes or a phone is replaced (docs/action-items.md A6).
CREATE TABLE blocks (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  blocked_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (account_id, blocked_id)
);

-- A registration request carries what the admin approved (the look's recipe, base, city and its maker's nickname), so an
-- approved or shipped request survives the maker deleting the filter or the account (B4). No foreign keys: the rows that
-- are still open are deleted by the code that deletes the filter or the account, and refunded.
CREATE TABLE registrations_new (
  id TEXT PRIMARY KEY,
  account_id TEXT,
  filter_id TEXT,
  name TEXT NOT NULL,
  country TEXT NOT NULL,
  status TEXT NOT NULL,                       -- pending, needs_rename, approved, rejected, shipped
  note TEXT,
  shipped_version TEXT,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  creator TEXT,
  city TEXT,
  base_id TEXT,
  recipe TEXT
);
INSERT INTO registrations_new
  SELECT r.id, r.account_id, r.filter_id, r.name, r.country, r.status, r.note, r.shipped_version, r.created_at, r.updated_at,
         a.nickname, f.city, f.base_id, f.recipe
  FROM registrations r JOIN accounts a ON a.id = r.account_id JOIN filters f ON f.id = r.filter_id;
DROP TABLE registrations;
ALTER TABLE registrations_new RENAME TO registrations;
CREATE INDEX registrations_status ON registrations (status, created_at);
CREATE INDEX registrations_account ON registrations (account_id);
CREATE INDEX registrations_filter ON registrations (filter_id);

-- One purchase may open the market on a few accounts (a reinstall, a new phone), not on any number (B3).
CREATE INDEX accounts_paid_transaction ON accounts (paid_transaction);
