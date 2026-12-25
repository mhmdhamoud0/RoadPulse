-- Removing data: old rows, and everything about one user on request.

-- Run every day by the scheduled job in the next migration.
create function private.cleanup()
returns void
language sql security definer set search_path = ''
as $$
  -- Traffic is only shown for a few hours; its owner keeps it in the road log
  -- for 30 days. Bumps and potholes are kept.
  delete from public.incidents
    where type = 'traffic' and recorded_at < now() - interval '30 days';
  -- Votes stop counting after 30 days (see live_incidents).
  delete from private.confirmations where voted_at < now() - interval '30 days';
  -- Counters are only needed for the current day.
  delete from private.rate_limits where day_start < now() - interval '2 days';
$$;

-- Deletes the signed-in user. Their reports, votes and counters go too,
-- because those tables reference auth.users with "on delete cascade".
-- No rate limit: after one call there is no account left to call it again.
create function public.delete_my_account()
returns void
language plpgsql volatile security definer set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;
  delete from auth.users where id = auth.uid();
end;
$$;

revoke all on function public.delete_my_account() from public, anon, authenticated;
grant execute on function public.delete_my_account() to authenticated;
revoke all on function private.cleanup() from public, anon, authenticated;
