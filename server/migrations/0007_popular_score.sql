-- 2026-12-04 (대표): the popular list reads a kept score instead of counting every look's likes and gets on each page.
-- score = likes + gets so far + RULES.recentWeight (3) * those of the last RULES.recentWindow (7 days). A like, a get or
-- their undoing sets it again for that look (recount); every 15 minutes the Worker's cron lowers the scores whose week
-- has moved on (src/index.js `rescore`).
ALTER TABLE filters ADD COLUMN score INTEGER NOT NULL DEFAULT 0;
CREATE INDEX likes_filter_time ON likes (filter_id, created_at);
CREATE INDEX uses_filter_time ON uses (filter_id, created_at);
UPDATE filters SET score =
  (SELECT COUNT(*) FROM likes WHERE filter_id = filters.id) + (SELECT COUNT(*) FROM uses WHERE filter_id = filters.id)
  + 3 * ((SELECT COUNT(*) FROM likes WHERE filter_id = filters.id AND created_at >= CAST(strftime('%s', 'now') AS INTEGER) - 604800)
       + (SELECT COUNT(*) FROM uses WHERE filter_id = filters.id AND created_at >= CAST(strftime('%s', 'now') AS INTEGER) - 604800));
CREATE INDEX filters_score ON filters (hidden, score DESC, created_at DESC, id);
-- A signed-in person's list leaves out the looks they reported: found by account, not by reading every report.
CREATE INDEX reports_account ON reports (account_id);
