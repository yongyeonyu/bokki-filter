-- Filter Market (docs/community.md). Times are Unix seconds.

CREATE TABLE accounts (
  id TEXT PRIMARY KEY,
  token_hash TEXT NOT NULL UNIQUE,            -- SHA-256 of the app's token; the token itself is never kept
  nickname TEXT NOT NULL,
  nickname_key TEXT NOT NULL UNIQUE,          -- lower case: one per spelling
  nickname_is_default INTEGER NOT NULL DEFAULT 1,
  nickname_changed_at INTEGER,
  country TEXT NOT NULL,                      -- ISO 3166 two letters
  terms_at INTEGER,                           -- when the terms were accepted (needed to post, like or report)
  paid INTEGER NOT NULL DEFAULT 0,            -- the unlock was confirmed with Apple
  paid_transaction TEXT,
  banned INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);

CREATE TABLE filters (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  city_id INTEGER NOT NULL,
  city TEXT NOT NULL,
  country TEXT NOT NULL,                      -- the city's country
  base_id TEXT,                               -- the bundled look it stands on; NULL: Original
  recipe TEXT NOT NULL,                       -- JSON, clamped to Shared/recipe-ranges.json
  official_name TEXT,                         -- set when a registration is approved
  likes INTEGER NOT NULL DEFAULT 0,
  uses INTEGER NOT NULL DEFAULT 0,
  reports INTEGER NOT NULL DEFAULT 0,
  hidden INTEGER NOT NULL DEFAULT 0,          -- 0 shown, 1 hidden by reports, 2 hidden by the admin
  created_at INTEGER NOT NULL,
  UNIQUE (account_id, city_id)                -- one person, one look per city
);
CREATE INDEX filters_popular ON filters (hidden, (likes + uses) DESC, created_at DESC);
CREATE INDEX filters_new ON filters (hidden, created_at DESC);
CREATE INDEX filters_account ON filters (account_id);

CREATE TABLE likes (
  filter_id TEXT NOT NULL REFERENCES filters(id) ON DELETE CASCADE,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (filter_id, account_id)
);

CREATE TABLE uses (
  filter_id TEXT NOT NULL REFERENCES filters(id) ON DELETE CASCADE,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (filter_id, account_id)
);

CREATE TABLE reports (
  filter_id TEXT NOT NULL REFERENCES filters(id) ON DELETE CASCADE,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  reason TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (filter_id, account_id)
);

-- The points ledger: a balance is the sum of the rows already available. Earning rows are unique by (kind, ref), so a
-- like or a download is paid once however often it is repeated.
CREATE TABLE points (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  delta INTEGER NOT NULL,
  kind TEXT NOT NULL,                         -- like, use, unlock, registration, refund
  ref TEXT NOT NULL,
  available_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  UNIQUE (kind, ref)
);
CREATE INDEX points_account ON points (account_id, available_at);

CREATE TABLE unlocks (
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  look_id TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (account_id, look_id)
);

CREATE TABLE registrations (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  filter_id TEXT NOT NULL REFERENCES filters(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  country TEXT NOT NULL,
  status TEXT NOT NULL,                       -- pending, needs_rename, approved, rejected, shipped
  note TEXT,
  shipped_version TEXT,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX registrations_status ON registrations (status, created_at);

-- Counters for the daily limits (account creation per hashed IP, uploads, reports).
CREATE TABLE limits (
  key TEXT PRIMARY KEY,
  count INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);
