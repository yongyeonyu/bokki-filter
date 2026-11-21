-- 2026-11-21 (대표): a look shared by the BOKKI team is free to get; anyone else's costs points (RULES.getPrice), of which
-- the maker gets RULES.makerShare. `staff` marks the team's accounts ("bokki" is a reserved nickname nobody else can take).
ALTER TABLE accounts ADD COLUMN staff INTEGER NOT NULL DEFAULT 0;
UPDATE accounts SET staff = 1 WHERE nickname_key = 'bokki';
