-- Push notifications for confirmed traffic:
--   second "still there" vote -> trigger -> Edge Function -> Firebase -> phones
--
-- Phones subscribe to Firebase topics for the map squares around them, so
-- this database never learns who is where.

-- Values that differ between the test and the real project. After creating a
-- project, run once (without a "/" at the end):
--   insert into private.settings values ('project_url', 'https://<ref>.supabase.co');
-- Without it no notifications are sent.
create table private.settings (
  key   text primary key,
  value text not null
);
alter table private.settings enable row level security;

-- One row per notified report, so nobody is notified twice.
create table private.push_outbox (
  id          uuid primary key default gen_random_uuid(),
  incident_id uuid not null unique references public.incidents (id) on delete cascade,
  created_at  timestamptz not null default now(),
  claimed_at  timestamptz
);
alter table private.push_outbox enable row level security;
revoke all on private.settings, private.push_outbox from public, anon, authenticated;

create function private.after_confirmation()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  v_url text;
  v_id  uuid;
begin
  if not new.still_there then
    return null;
  end if;
  select s.value into v_url from private.settings s where s.key = 'project_url';
  if v_url is null then
    return null;
  end if;

  insert into private.push_outbox (incident_id)
  select l.id from private.live_incidents l
  where l.id = new.incident_id and l.type = 'traffic' and l.yes_votes >= 2
  on conflict (incident_id) do nothing
  returning id into v_id;
  if v_id is null then
    return null; -- Not confirmed enough, or already sent.
  end if;

  -- Only the random id is sent. It works once, so it also proves to the
  -- function that the call came from here, without a stored password.
  begin
    perform net.http_post(
      url := v_url || '/functions/v1/notify-traffic',
      body := jsonb_build_object('id', v_id));
  exception when others then
    raise warning 'Notification not sent: %', sqlerrm; -- The vote still counts.
  end;
  return null;
end;
$$;
create trigger after_confirmation
  after insert or update on private.confirmations
  for each row execute function private.after_confirmation();

-- Called by the Edge Function: returns what to send, the first time only.
-- The squares are 0.03 degrees, about 3 km. lib/utils/traffic_area.dart must
-- calculate them in the same way.
create function public.claim_push(p_id uuid)
returns table (topic text, severity text, place_name text, expires_at timestamptz)
language sql volatile security definer set search_path = ''
as $$
  with claimed as (
    update private.push_outbox o set claimed_at = now()
    where o.id = p_id and o.claimed_at is null
      and o.created_at > now() - interval '10 minutes'
    returning o.incident_id
  )
  select 'traffic_' || floor(l.latitude / 0.03)::integer
             || '_' || floor(l.longitude / 0.03)::integer,
         l.severity, l.place_name, l.expires_at
  from claimed join private.live_incidents l on l.id = claimed.incident_id
$$;

revoke all on function public.claim_push(uuid) from public, anon, authenticated;
grant execute on function public.claim_push(uuid) to service_role;
revoke all on function private.after_confirmation() from public, anon, authenticated;
