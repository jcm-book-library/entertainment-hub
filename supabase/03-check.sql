-- Check the migration: SQL Editor > New query > paste > Run. Reads only; run it any time.
-- Same summary 02-migrate.sql shows at the end. One row per check:
--   OK ✓    the two columns must match, and do
--   OK ⚠    they must match and don't: stop and look before going further
--   OK info a difference is expected; the last column says why
-- Compare the "Our Library" column with the app today (Library counts, the year's finished
-- count, pages this year) to be sure the source numbers are the ones you know.
select * from hub.mig_summary();
