-- Notifications for the web version. Browsers have their own push system
-- instead of Firebase topics, so here the server has to know which browser
-- wants which map squares (about 3 km). It is stored only while the user has
-- notifications on, and deleted with the account.

create table private.web_push (
  -- Only the push services of real browsers, because the Edge Function sends
  -- a request to this address.
  endpoint   text primary key check (length(endpoint) <= 1000 and endpoint ~ '^https://(fcm\.googleapis\.com|jmt17\.google\.com|updates\.push\.services\.mozilla\.com|web\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/[!-~]+$'),
  user_id    uuid not null references auth.users (id) on delete cascade,
  p256dh     text not null check (p256dh ~ '^[A-Za-z0-9_-]{80,100}$'),
  auth       text not null check (auth ~ '^[A-Za-z0-9_-]{16,40}$'),
  topics     text[] not null check (cardinality(topics) between 1 and 9),
  updated_at timestamptz not null default now()
);
create index web_push_topics_idx on private.web_push using gin (topics);
create index web_push_user_idx on private.web_push (user_id);
alter table private.web_push enable row level security;
revoke all on private.web_push from public, anon, authenticated;

create function public.save_web_push(p_endpoint text, p_p256dh text, p_auth text, p_topics text[])
returns void
language plpgsql volatile security definer set search_path = ''
as $$
begin
  perform private.check_rate('web_push', 10, 300);
  if exists (select 1 from unnest(p_topics) t
             where t is null or t !~ '^traffic_-?[0-9]{1,5}_-?[0-9]{1,5}$') then
    raise exception 'Invalid topic' using errcode = '22023';
  end if;
  -- Only the browser itself knows its endpoint, so it may move to the account
  -- that is signed in there now.
  insert into private.web_push as w (endpoint, user_id, p256dh, auth, topics)
  values (p_endpoint, auth.uid(), p_p256dh, p_auth, p_topics)
  on conflict (endpoint) do update set
    user_id = excluded.user_id, p256dh = excluded.p256dh, auth = excluded.auth,
    topics = excluded.topics, updated_at = now();
  -- At most 10 browsers per user: forget the oldest.
  delete from private.web_push where endpoint in (
    select w.endpoint from private.web_push w where w.user_id = auth.uid()
    order by w.updated_at desc offset 10);
end;
$$;

create function public.delete_web_push(p_endpoint text)
returns void
language sql volatile security definer set search_path = ''
as $$
  delete from private.web_push where endpoint = p_endpoint and user_id = auth.uid();
$$;

-- ------------------------------------------------ for the Edge Function only

-- The key pair that proves to browsers that a message is from us. The Edge
-- Function creates it once; the first pair wins.
create function public.web_push_keys(p_new jsonb default null)
returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
begin
  if p_new is not null then
    insert into private.settings values ('web_push_keys', p_new::text)
    on conflict (key) do nothing;
  end if;
  return (select s.value::jsonb from private.settings s where s.key = 'web_push_keys');
end;
$$;

-- Browsers that no longer exist (the push service says so).
create function public.drop_web_push(p_endpoints text[])
returns void
language sql volatile security definer set search_path = ''
as $$
  delete from private.web_push where endpoint = any (p_endpoints);
$$;

-- New version: also returns the browsers to notify, except those of the
-- driver who reported it and the drivers who already voted.
drop function public.claim_push(uuid);
create function public.claim_push(p_id uuid)
returns table (topic text, severity text, place_name text, expires_at timestamptz, browsers jsonb)
language sql volatile security definer set search_path = ''
as $$
  with claimed as (
    update private.push_outbox o set claimed_at = now()
    where o.id = p_id and o.claimed_at is null
      and o.created_at > now() - interval '10 minutes'
    returning o.incident_id
  )
  select t.topic, l.severity, l.place_name, l.expires_at,
    (select coalesce(jsonb_agg(jsonb_build_object('endpoint', b.endpoint,
              'keys', jsonb_build_object('p256dh', b.p256dh, 'auth', b.auth))), '[]')
     from (
       select * from private.web_push w
       where w.topics @> array[t.topic]
         and w.user_id <> l.user_id
         and not exists (select 1 from private.confirmations c
                         where c.incident_id = l.id and c.user_id = w.user_id)
       limit 1000
     ) b)
  from claimed
  join private.live_incidents l on l.id = claimed.incident_id
  cross join lateral (select 'traffic_' || floor(l.latitude / 0.03)::integer
                          || '_' || floor(l.longitude / 0.03)::integer as topic) t
$$;

revoke all on function public.save_web_push(text, text, text, text[]),
  public.delete_web_push(text), public.web_push_keys(jsonb),
  public.drop_web_push(text[]), public.claim_push(uuid)
  from public, anon, authenticated;
grant execute on function public.save_web_push(text, text, text, text[]),
  public.delete_web_push(text) to authenticated;
grant execute on function public.web_push_keys(jsonb),
  public.drop_web_push(text[]), public.claim_push(uuid) to service_role;

-- New version: also forgets browsers that did not open the app for 60 days.
create or replace function private.cleanup()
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
  delete from private.web_push where updated_at < now() - interval '60 days';
$$;
