-- "Still there?" votes, hiding false reports, longer-lived traffic reports,
-- and showing one pin for many reports of the same bump.

-- One vote per user per report. It lives in the private schema, so apps can
-- only reach it through vote_on_incident() and nearby_incidents() below.
create table private.confirmations (
  incident_id uuid not null references public.incidents (id) on delete cascade,
  user_id     uuid not null references auth.users (id) on delete cascade,
  still_there boolean not null,
  voted_at    timestamptz not null default now(),
  primary key (incident_id, user_id)
);
create index confirmations_user_idx on private.confirmations (user_id);
alter table private.confirmations enable row level security;
revoke all on private.confirmations from public, anon, authenticated;

-- Distance in metres between two positions (haversine formula).
-- No "set search_path" on purpose: that would stop Postgres from inlining it,
-- which makes the nearby search about two thirds slower. It only uses built-in maths.
create function private.distance_m(
  lat1 double precision, lng1 double precision,
  lat2 double precision, lng2 double precision)
returns double precision
language sql immutable
as $$
  select 2 * 6371000 * asin(least(1, sqrt(
    power(sin(radians(lat2 - lat1) / 2), 2)
    + cos(radians(lat1)) * cos(radians(lat2))
      * power(sin(radians(lng2 - lng1) / 2), 2))))
$$;

-- Reports that should still be shown, with their votes.
--   * Hidden when at least 3 people say "gone" and they outnumber "still there".
--   * Only votes from the last 30 days count, so a repaired pothole is not
--     kept alive by old votes.
--   * Traffic lasts 1 hour after the report or the latest "still there",
--     but never more than 6 hours in total.
create view private.live_incidents as
select i.id, i.user_id, i.type, i.severity, i.place_name,
       i.latitude, i.longitude, i.recorded_at,
       v.yes_votes, v.no_votes, e.expires_at
from public.incidents i
cross join lateral (
  select count(*) filter (where c.still_there)::integer     as yes_votes,
         count(*) filter (where not c.still_there)::integer as no_votes,
         max(c.voted_at) filter (where c.still_there)       as last_yes
  from private.confirmations c
  where c.incident_id = i.id and c.voted_at > now() - interval '30 days'
) v
cross join lateral (
  select case when i.type = 'traffic' then
    least(greatest(i.recorded_at, v.last_yes) + interval '1 hour',
          i.recorded_at + interval '6 hours') end as expires_at
) e
where not (v.no_votes >= 3 and v.no_votes > v.yes_votes)
  and (e.expires_at is null or e.expires_at > now());
revoke all on private.live_incidents from public, anon, authenticated;

-- Saves or changes your vote on someone else's report.
create function public.vote_on_incident(p_incident_id uuid, p_still_there boolean)
returns void
language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_target private.live_incidents;
begin
  perform private.check_rate('vote', 20, 300);

  if p_still_there is null then
    raise exception 'Missing vote' using errcode = '22023';
  end if;
  -- The same answer for "does not exist" and "is yours".
  select * into v_target from private.live_incidents l
  where l.id = p_incident_id and l.user_id <> auth.uid() and l.latitude is not null;
  if not found then
    raise exception 'Report not available' using errcode = 'PT404';
  end if;

  -- Several reports of one bump are shown as one pin, so the vote counts for
  -- all of them. Otherwise the next one would take the place of a hidden one.
  insert into private.confirmations as c (incident_id, user_id, still_there, voted_at)
  select i.id, auth.uid(), p_still_there, now()
  from public.incidents i
  where i.id = v_target.id
     or (v_target.type <> 'traffic'
         and i.type = v_target.type
         and i.user_id <> auth.uid()
         and abs(i.latitude - v_target.latitude) < 0.0002
         and private.distance_m(i.latitude, i.longitude,
                                v_target.latitude, v_target.longitude) <= 15)
  on conflict (incident_id, user_id) do update
    set still_there = excluded.still_there, voted_at = excluded.voted_at;
end;
$$;

-- New version: adds votes and expiry, and merges bumps/potholes of the same
-- type within 15 m into one (the newest). The result columns change, so the
-- old function has to be dropped first.
drop function public.nearby_incidents(double precision, double precision);

create function public.nearby_incidents(p_latitude double precision, p_longitude double precision)
returns table (
  id uuid, type text, severity text, place_name text,
  latitude double precision, longitude double precision, recorded_at timestamptz,
  expires_at timestamptz, yes_votes integer, no_votes integer, my_vote boolean
)
language plpgsql volatile security definer set search_path = ''
as $$
#variable_conflict use_column
declare
  c_radius_m constant double precision := 2100;
  c_merge_m  constant double precision := 15;
  v_lat_range double precision := c_radius_m / 111000;
  v_lng_range double precision;
  v_ids   uuid[] := '{}';
  -- Positions already represented by a pin.
  v_types text[];
  v_lats  double precision[];
  v_lngs  double precision[];
  r record;
begin
  perform private.check_rate('nearby', 10, 3000);

  if p_latitude is null or p_longitude is null
     or p_latitude not between -90 and 90
     or p_longitude not between -180 and 180 then
    raise exception 'Invalid position' using errcode = '22023';
  end if;
  v_lng_range := v_lat_range / greatest(cos(radians(p_latitude)), 0.01);

  -- Start with your own bumps: the app already shows those.
  select coalesce(array_agg(m.type), '{}'), coalesce(array_agg(m.latitude), '{}'),
         coalesce(array_agg(m.longitude), '{}')
  into v_types, v_lats, v_lngs
  from (
    select i.type, i.latitude, i.longitude
    from public.incidents i
    where i.user_id = auth.uid() and i.type <> 'traffic'
      and i.latitude between p_latitude - v_lat_range and p_latitude + v_lat_range
      and i.longitude between p_longitude - v_lng_range and p_longitude + v_lng_range
    order by i.recorded_at desc
    limit 500
  ) m;

  for r in
    select n.* from (
      select l.id, l.type, l.latitude, l.longitude, l.recorded_at
      from private.live_incidents l
      where l.latitude between p_latitude - v_lat_range and p_latitude + v_lat_range
        and l.longitude between p_longitude - v_lng_range and p_longitude + v_lng_range
        and l.user_id <> auth.uid()
        and private.distance_m(p_latitude, p_longitude, l.latitude, l.longitude) <= c_radius_m
      order by private.distance_m(p_latitude, p_longitude, l.latitude, l.longitude)
      limit 500
    ) n
    order by n.recorded_at desc, n.id
  loop
    if r.type <> 'traffic' then
      continue when exists (
        select 1 from unnest(v_types, v_lats, v_lngs) as k (t, lat, lng)
        where k.t = r.type
          and abs(k.lat - r.latitude) < 0.0002
          and private.distance_m(k.lat, k.lng, r.latitude, r.longitude) <= c_merge_m
      );
      v_types := v_types || r.type;
      v_lats  := v_lats || r.latitude;
      v_lngs  := v_lngs || r.longitude;
    end if;
    v_ids := v_ids || r.id;
  end loop;

  return query
  select l.id, l.type, l.severity, l.place_name, l.latitude, l.longitude,
         -- Exact times would let someone rebuild a driver's route.
         case when l.type = 'traffic' then l.recorded_at
              else date_trunc('day', l.recorded_at, 'UTC') end,
         l.expires_at, l.yes_votes, l.no_votes,
         (select c.still_there from private.confirmations c
          where c.incident_id = l.id and c.user_id = auth.uid()
            and c.voted_at > now() - interval '30 days')
  from private.live_incidents l
  where l.id = any (v_ids)
  order by private.distance_m(p_latitude, p_longitude, l.latitude, l.longitude)
  limit 200;
end;
$$;

-- Edits had no limit yet. Changes made in the Supabase dashboard have no
-- signed-in app user, so they are not counted.
create function private.before_incident_update()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.check_rate('update', 60, 1000);
  return new;
end;
$$;
create trigger before_incident_update
  before update on public.incidents
  for each row when (auth.uid() is not null)
  execute function private.before_incident_update();

revoke all on function public.vote_on_incident(uuid, boolean) from public, anon, authenticated;
grant execute on function public.vote_on_incident(uuid, boolean) to authenticated;
revoke all on function public.nearby_incidents(double precision, double precision)
  from public, anon, authenticated;
grant execute on function public.nearby_incidents(double precision, double precision)
  to authenticated;
revoke all on all functions in schema private from public, anon, authenticated;
