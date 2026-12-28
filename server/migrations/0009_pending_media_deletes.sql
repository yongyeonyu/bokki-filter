-- Removed accounts have no metadata left to locate their R2 objects.
CREATE TABLE pending_media_deletes (
  object_key TEXT PRIMARY KEY,
  batch_id TEXT NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX media_delete_batch ON pending_media_deletes(batch_id);
CREATE INDEX media_delete_retry ON pending_media_deletes(attempts);
