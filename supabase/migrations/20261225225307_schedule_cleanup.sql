-- Runs the cleanup every day at 03:00 UTC. Kept in its own file because
-- pg_cron only exists on a real Supabase server, not in the local tests.
create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule('roadpulse-cleanup', '0 3 * * *', 'select private.cleanup()');
