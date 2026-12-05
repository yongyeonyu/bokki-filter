-- 2026-12-05 (대표): the popular list reads filters_score (0007) since 2026-12-04. Nothing orders by likes + uses any
-- more, so the old index only cost an update on every like, get and their undoing.
DROP INDEX IF EXISTS filters_popular;
