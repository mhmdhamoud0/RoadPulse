-- RoadPulse database: reports, permissions, rate limits and nearby search.
--
-- Security model (the app is NOT trusted; every rule is enforced here):
--   * You can read, edit and delete only your own rows (Row Level Security).
--   * Other people's reports come only from nearby_incidents(), which leaves
--     out who made them, their speed, and the exact time of bumps/potholes.
--   * The server fills in user_id, so nobody can report as someone else.
--   * Values are validated and each user is rate limited.


-- Not exposed by the Supabase API: apps cannot reach anything in here.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

-- ---------------------------------------------------------------- table

create table public.incidents (
  id          uuid primary key,
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  type        text not null check (type in ('pothole', 'bump', 'traffic')),
  source      text not null check (source in ('sensor', 'manual')),
  severity    text check (severity in ('slow', 'heavy', 'blocked')),
  -- No control characters, and no invisible characters that reorder or
  -- hide text: other drivers will see this name.
  place_name  text check (
    char_length(place_name) between 1 and 80
    and place_name !~ '[\u0001-\u001F\u007F-\u009F\u200B\u200E\u200F\u202A-\u202E\u2066-\u2069\uFEFF]'
  ),
  latitude    double precision check (latitude between -90 and 90),
  longitude   double precision check (longitude between -180 and 180),
  intensity   double precision check (intensity between 0 and 1000),
  speed_kmh   double precision check (speed_kmh between 0 and 500),
  recorded_at timestamptz not null default now(),
  constraint severity_only_for_traffic check ((type = 'traffic') = (severity is not null)),
  constraint full_position_or_none check ((latitude is null) = (longitude is null))
);

create index incidents_position_idx on public.incidents (latitude, longitude);
create index incidents_owner_idx on public.incidents (user_id, recorded_at desc);

-- ---------------------------------------------------------- permissions

-- Supabase grants everything on new tables by default. Take it all back,
-- then allow only what the app needs.
revoke all on public.incidents from public, anon, authenticated;
grant select, delete on public.incidents to authenticated;
grant insert (id, type, source, severity, place_name, latitude, longitude,
              intensity, speed_kmh, recorded_at) on public.incidents to authenticated;
grant update (type, place_name) on public.incidents to authenticated;

alter table public.incidents enable row level security;

create policy "read own" on public.incidents
  for select to authenticated using (user_id = (select auth.uid()));
create policy "insert own" on public.incidents
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy "update own" on public.incidents
  for update to authenticated using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
create policy "delete own" on public.incidents
  for delete to authenticated using (user_id = (select auth.uid()));

-- ---------------------------------------------------------- rate limits

create table private.rate_limits (
  user_id      uuid not null references auth.users (id) on delete cascade,
  action       text not null,
  minute_start timestamptz not null,
  minute_count integer not null,
  day_start    timestamptz not null,
  day_count    integer not null,
  primary key (user_id, action)
);
alter table private.rate_limits enable row level security;

-- Counts one use of an action. Counters are separate from the incidents, so
-- deleting reports does not reset them.
create function private.check_rate(p_action text, p_per_minute integer, p_per_day integer)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_user   uuid := auth.uid();
  v_minute timestamptz := date_trunc('minute', now());
  v_day    timestamptz := date_trunc('day', now());
  v_row    private.rate_limits;
begin
  if v_user is null then
    raise exception 'Not signed in' using errcode = '42501';
  end if;

  insert into private.rate_limits as r
  values (v_user, p_action, v_minute, 1, v_day, 1)
  on conflict (user_id, action) do update set
    minute_count = case when r.minute_start = v_minute then r.minute_count + 1 else 1 end,
    day_count    = case when r.day_start = v_day then r.day_count + 1 else 1 end,
    minute_start = v_minute,
    day_start    = v_day
  returning * into v_row;

  if v_row.minute_count > p_per_minute or v_row.day_count > p_per_day then
    raise exception 'Too many requests' using errcode = 'PT429';
  end if;
end;
$$;

create function private.before_incident_insert()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  perform private.check_rate('insert', 60, 1000);
  -- The phone sends the time (it may have been offline), but it cannot be in
  -- the future, which would keep a traffic report alive forever.
  new.recorded_at := greatest(least(new.recorded_at, now()), now() - interval '30 days');
  return new;
end;
$$;

create trigger before_incident_insert
  before insert on public.incidents
  for each row execute function private.before_incident_insert();

-- ------------------------------------------------- other drivers' reports

-- Reports by OTHER users within about 2 km, nearest first. Traffic
-- disappears after 1 hour. The radius is fixed here so it cannot be raised to
-- download the whole map in one call.
create function public.nearby_incidents(p_latitude double precision, p_longitude double precision)
returns table (
  id uuid, type text, severity text, place_name text,
  latitude double precision, longitude double precision, recorded_at timestamptz
)
language plpgsql volatile security definer set search_path = ''
as $$
#variable_conflict use_column
declare
  c_radius_m constant double precision := 2100;
  v_lat_range double precision := c_radius_m / 111000;
  v_lng_range double precision;
begin
  perform private.check_rate('nearby', 10, 3000);

  if p_latitude is null or p_longitude is null
     or p_latitude not between -90 and 90
     or p_longitude not between -180 and 180 then
    raise exception 'Invalid position' using errcode = '22023';
  end if;
  v_lng_range := v_lat_range / greatest(cos(radians(p_latitude)), 0.01);

  return query
  select c.id, c.type, c.severity, c.place_name, c.latitude, c.longitude,
         -- Exact times would let someone rebuild a driver's route.
         case when c.type = 'traffic' then c.recorded_at
              else date_trunc('day', c.recorded_at, 'UTC') end
  from (
    select i.*,
      2 * 6371000 * asin(least(1, sqrt(
        power(sin(radians(i.latitude - p_latitude) / 2), 2)
        + cos(radians(p_latitude)) * cos(radians(i.latitude))
          * power(sin(radians(i.longitude - p_longitude) / 2), 2)))) as meters
    from public.incidents i
    where i.latitude between p_latitude - v_lat_range and p_latitude + v_lat_range
      and i.longitude between p_longitude - v_lng_range and p_longitude + v_lng_range
      and i.user_id <> auth.uid()
      and (i.type <> 'traffic' or i.recorded_at > now() - interval '1 hour')
  ) c
  where c.meters <= c_radius_m
  order by c.meters
  limit 200;
end;
$$;

revoke all on function public.nearby_incidents(double precision, double precision)
  from public, anon, authenticated;
grant execute on function public.nearby_incidents(double precision, double precision)
  to authenticated;
revoke all on all functions in schema private from public, anon, authenticated;

