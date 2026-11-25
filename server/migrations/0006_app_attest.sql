-- App Attest (docs/community.md): the keys real copies of the app proved, and how often point-making requests came signed.
CREATE TABLE attest_keys (
  key_id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
  public_key TEXT NOT NULL,
  counter INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);
CREATE INDEX attest_keys_account ON attest_keys (account_id, created_at);

-- A day's counts per action (account, like, use), proven or not. No account or address is kept.
CREATE TABLE attest_stats (
  day INTEGER NOT NULL,
  action TEXT NOT NULL,
  proven INTEGER NOT NULL,
  count INTEGER NOT NULL,
  PRIMARY KEY (day, action, proven)
);
