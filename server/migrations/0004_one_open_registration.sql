-- One open request per filter (waiting, sent back for a new name, approved or shipped). Two requests sent at once both pass
-- the server's check before the slow App Store call; this index makes the second one's batch fail, which also takes back
-- its 200 points. A turned-down request does not count, so the filter can be sent again.
CREATE UNIQUE INDEX registrations_one_open ON registrations (filter_id) WHERE status IN ('pending', 'needs_rename', 'approved', 'shipped');
