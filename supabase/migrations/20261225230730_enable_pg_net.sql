-- Lets the database call an Edge Function. In its own file because, like
-- pg_cron, it does not exist in the local tests.
create extension if not exists pg_net with schema extensions;
