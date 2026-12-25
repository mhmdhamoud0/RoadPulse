// Rebuilds the whole database from supabase/migrations in memory and checks
// the security rules. Run with: npm test (inside the supabase folder).
import { PGlite } from '@electric-sql/pglite';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { before, beforeEach, test } from 'node:test';
import { restore, save } from '../backup.mjs';
import { buildMessage } from '../functions/notify-traffic/message.ts';

const dir = new URL('../migrations/', import.meta.url);
const migrations = fs.readdirSync(dir).sort()
  // pg_cron and pg_net are not available here. The cleanup function itself is
  // tested, and net.http_post is replaced by one that writes down the calls.
  .filter((f) => !/_(schedule_cleanup|enable_pg_net)\.sql$/.test(f))
  .map((f) => fs.readFileSync(new URL(f, dir), 'utf8'));

const user = (n) => `00000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
const id = (n) => `10000000-0000-0000-0000-${String(n).padStart(12, '0')}`;
const [A, B, C, D, E] = [1, 2, 3, 4, 5].map(user);
const LAT = 33.9, LNG = 35.5;
const metres = (m) => m / 111195; // Metres north, in degrees of latitude.

let db;

// Building the database takes seconds, so it is built once...
before(async () => {
  db = new PGlite();
  // The parts Supabase normally provides. Like Supabase, new tables and
  // functions are open to apps by default, so forgetting a "revoke" fails here.
  await db.exec(`
    create role anon; create role authenticated; create role service_role;
    create schema net;
    create table net.calls (url text, body jsonb);
    create function net.http_post(url text, body jsonb) returns bigint language sql as
      $$ insert into net.calls values (url, body); select 1::bigint $$;
    create schema auth;
    create table auth.users (id uuid primary key, email text,
      confirmed boolean generated always as (email is not null) stored);
    create table auth.identities (id uuid primary key,
      user_id uuid not null references auth.users (id) on delete cascade);
    create function auth.uid() returns uuid language sql stable as
      $$ select nullif(current_setting('app.uid', true), '')::uuid $$;
    grant usage on schema auth, public to anon, authenticated;
    alter default privileges in schema public grant all on tables to anon, authenticated;
    alter default privileges in schema public grant execute on functions to anon, authenticated;`);
  for (const sql of migrations) await db.exec(sql);
});

// ...and emptied before each test. "cascade" clears every table with users in it.
beforeEach(() => db.exec(`truncate auth.users, net.calls cascade;
  insert into private.settings values ('project_url', 'https://x.test') on conflict do nothing;
  insert into auth.users (id) values ('${A}'), ('${B}'), ('${C}'), ('${D}'), ('${E}');`));

/** Runs SQL as an app user (null = not signed in). */
async function as(uid, sql) {
  await db.exec(`select set_config('app.uid', '${uid ?? ''}', false);
                 set role ${uid ? 'authenticated' : 'anon'}`);
  try {
    return await db.query(sql);
  } finally {
    await admin(`reset role`);
    await admin(`select set_config('app.uid', '', false)`);
  }
}
const admin = (sql) => db.query(sql);
const fails = (promise, code) =>
  assert.rejects(promise, (e) => (assert.equal(e.code, code, e.message), true));

const report = (uid, n, { type = 'pothole', lat = LAT, name = null } = {}) =>
  as(uid, `insert into public.incidents (id, type, source, severity, place_name,
      latitude, longitude, intensity, speed_kmh, recorded_at)
    values ('${id(n)}', '${type}', 'manual', ${type === 'traffic' ? "'heavy'" : 'null'},
      ${name ? `'${name}'` : 'null'}, ${lat}, ${LNG}, 9, 42, now())`);
const nearby = async (uid) =>
  (await as(uid, `select * from public.nearby_incidents(${LAT}, ${LNG})`)).rows;
const vote = (uid, n, yes) =>
  as(uid, `select public.vote_on_incident('${id(n)}', ${yes})`);
const age = (n, interval) => admin(
  `update public.incidents set recorded_at = recorded_at - interval '${interval}' where id = '${id(n)}'`);

// ------------------------------------------------------------- ownership

test('you can only read, change and delete your own reports', async () => {
  await report(A, 1);
  assert.equal((await as(A, 'select * from public.incidents')).rows.length, 1);
  assert.equal((await as(B, 'select * from public.incidents')).rows.length, 0);
  assert.equal((await as(B, `update public.incidents set type = 'bump'`)).affectedRows, 0);
  assert.equal((await as(B, 'delete from public.incidents')).affectedRows, 0);
  assert.equal((await as(A, `update public.incidents set place_name = 'Hamra'`)).affectedRows, 1);
  assert.equal((await as(A, 'delete from public.incidents')).affectedRows, 1);
});

test('nobody can report as someone else or move a report', async () => {
  await fails(as(A, `insert into public.incidents (id, type, source, user_id)
    values ('${id(1)}', 'bump', 'manual', '${B}')`), '42501');
  await report(A, 1);
  await fails(as(A, 'update public.incidents set latitude = 1'), '42501');
});

test('without signing in nothing works', async () => {
  await fails(as(null, 'select * from public.incidents'), '42501');
  await fails(nearby(null), '42501');
  await fails(as(null, `select public.vote_on_incident('${id(1)}', true)`), '42501');
  await fails(as(null, 'select public.delete_my_account()'), '42501');
});

test('apps cannot reach the private schema', async () => {
  for (const sql of [
    'select * from private.confirmations', 'select * from private.rate_limits',
    'select * from private.live_incidents', 'select private.cleanup()',
    `select private.check_rate('vote', 1, 1)`,
    'select * from private.push_outbox', 'select * from private.settings',
    `select * from public.claim_push('${id(1)}')`,
    'select * from private.web_push', 'select public.web_push_keys()',
    `select public.drop_web_push('{}')`,
  ]) await fails(as(A, sql), '42501');
});

test('every table has Row Level Security', async () => {
  const open = await admin(`select relname from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname in ('public', 'private') and relkind = 'r' and not relrowsecurity`);
  assert.deepEqual(open.rows, []);
});

test('bad values are refused', async () => {
  await fails(report(A, 1, { lat: 99 }), '23514');
  await fails(report(A, 1, { name: 'a\u202Eb' }), '23514');
});

// ---------------------------------------------------------- nearby reports

test('nearby reports do not reveal who, how fast or exactly when', async () => {
  await report(A, 1);
  const [row] = await nearby(B);
  assert.deepEqual(Object.keys(row).sort(), ['expires_at', 'id', 'latitude', 'longitude',
    'my_vote', 'no_votes', 'place_name', 'recorded_at', 'severity', 'type', 'yes_votes']);
  assert.match(row.recorded_at.toISOString(), /T00:00:00\.000Z$/);
  assert.equal((await nearby(A)).length, 0); // Your own are not "nearby".
});

test('reports farther than about 2 km are not returned', async () => {
  await report(A, 1, { lat: LAT + metres(1900) });
  await report(A, 2, { lat: LAT + metres(2300) });
  assert.deepEqual((await nearby(B)).map((r) => r.id), [id(1)]);
});

test('one pothole reported by several drivers is one pin', async () => {
  await report(A, 1);
  await report(B, 2, { lat: LAT + metres(10) });
  await report(C, 3, { lat: LAT + metres(12), type: 'bump' }); // Another type.
  await report(C, 4, { lat: LAT + metres(40) });               // Another pothole.
  assert.equal((await nearby(D)).length, 3);
});

test('a long rough road does not shrink to one pin', async () => {
  for (let n = 0; n < 11; n++) await report(A, n, { lat: LAT + metres(n * 10) });
  const pins = (await nearby(B)).length;
  assert.ok(pins >= 5 && pins < 11, `${pins} pins for 100 m`);
});

test('a pothole you already recorded is not shown twice', async () => {
  await report(A, 1);
  await report(B, 2, { lat: LAT + metres(5) });
  assert.equal((await nearby(B)).length, 0);
});

// ------------------------------------------------------------------ votes

test('three "gone" votes hide a report, and its merged copies', async () => {
  await report(A, 1);
  await report(A, 2, { lat: LAT + metres(8) });
  for (const [i, voter] of [B, C, D].entries()) {
    const [pin] = await nearby(E);
    assert.ok(pin, `still visible after ${i} votes`);
    await as(voter, `select public.vote_on_incident('${pin.id}', false)`);
  }
  assert.equal((await nearby(E)).length, 0);
  // The owner still has both in the road log.
  assert.equal((await as(A, 'select * from public.incidents')).rows.length, 2);
});

test('one person has one vote and can change it', async () => {
  await report(A, 1);
  for (let i = 0; i < 4; i++) await vote(B, 1, false);
  let [pin] = await nearby(B);
  assert.deepEqual([pin.yes_votes, pin.no_votes, pin.my_vote], [0, 1, false]);
  await vote(B, 1, true);
  [pin] = await nearby(B);
  assert.deepEqual([pin.yes_votes, pin.no_votes, pin.my_vote], [1, 0, true]);
  assert.equal((await nearby(C))[0].my_vote, null);
});

test('"still there" votes outweigh "gone" votes, but only for 30 days', async () => {
  await report(E, 1);
  const extra = [6, 7, 8].map(user);
  await admin(`insert into auth.users (id) values ${extra.map((u) => `('${u}')`)}`);
  for (const u of extra) await vote(u, 1, true);
  for (const u of [B, C, D]) await vote(u, 1, false);
  assert.equal((await nearby(A)).length, 1);
  await admin(`update private.confirmations set voted_at = now() - interval '31 days' where still_there`);
  assert.equal((await nearby(A)).length, 0);
});

test('you cannot vote on your own, unknown or expired reports', async () => {
  await report(A, 1, { type: 'traffic' });
  await fails(vote(A, 1, true), 'PT404');
  await fails(vote(B, 99, true), 'PT404');
  await age(1, '61 minutes');
  await fails(vote(B, 1, true), 'PT404');
});

test('votes extend traffic by an hour, up to 6 hours in total', async () => {
  await report(A, 1, { type: 'traffic' });
  await age(1, '50 minutes');
  await vote(B, 1, true);
  await age(1, '20 minutes'); // 70 minutes old, confirmed just now.
  assert.equal((await nearby(C)).length, 1);
  await age(1, '5 hours');    // Over 6 hours old.
  assert.equal((await nearby(C)).length, 0);
});

test('traffic without votes disappears after an hour', async () => {
  await report(A, 1, { type: 'traffic' });
  await age(1, '61 minutes');
  assert.equal((await nearby(B)).length, 0);
});

// ------------------------------------------------------------ rate limits

test('every action has a rate limit', async () => {
  // Fixed counters: a real loop could cross into the next minute.
  const full = async (action, count) => admin(`insert into private.rate_limits
    values ('${B}', '${action}', date_trunc('minute', now()), ${count}, date_trunc('day', now()), ${count})
    on conflict (user_id, action) do update set minute_count = excluded.minute_count,
      minute_start = excluded.minute_start`);
  await report(A, 1);
  await report(B, 2);
  const blocked = async (action, limit, run) => {
    await full(action, limit);
    await assert.rejects(run(), (e) => e.code === 'PT429', action);
  };
  // Retried once in case the minute changed between the two statements.
  const check = (...a) => blocked(...a).catch(() => blocked(...a));
  await check('insert', 60, () => report(B, 3));
  await check('update', 60, () => as(B, `update public.incidents set type = 'bump'`));
  await check('nearby', 10, () => nearby(B));
  await check('vote', 20, () => vote(B, 1, true));
});

// ---------------------------------------------------------------- cleanup

test('daily cleanup removes only old data', async () => {
  await report(A, 1, { type: 'traffic' });
  await report(A, 2, { type: 'traffic' });
  await report(A, 3);
  await vote(B, 3, true);
  await vote(C, 3, true);
  await age(1, '31 days');
  await age(3, '400 days');
  await admin(`update private.confirmations set voted_at = now() - interval '31 days' where user_id = '${B}'`);
  await admin(`update private.rate_limits set day_start = now() - interval '3 days' where user_id = '${B}'`);
  await admin('select private.cleanup()');

  const ids = await admin('select id from public.incidents order by id');
  assert.deepEqual(ids.rows.map((r) => r.id), [id(2), id(3)]);
  const voters = await admin('select user_id from private.confirmations');
  assert.deepEqual(voters.rows.map((r) => r.user_id), [C]);
  const counters = await admin(`select count(*)::int as n from private.rate_limits where user_id = '${B}'`);
  assert.equal(counters.rows[0].n, 0);
});

test('deleting your account erases everything of yours and nothing else', async () => {
  await report(A, 1);
  await report(B, 2, { lat: LAT + metres(100) });
  await vote(A, 2, true);
  await as(A, 'select public.delete_my_account()');

  for (const table of ['public.incidents', 'private.confirmations', 'private.rate_limits'])
    assert.equal((await admin(`select * from ${table} where user_id = '${A}'`)).rows.length, 0, table);
  assert.equal((await admin('select * from public.incidents')).rows.length, 1);
  assert.equal((await admin('select * from auth.users')).rows.length, 4);
});

// ---------------------------------------------------------- notifications

const calls = async () => (await admin('select * from net.calls')).rows;
const server = async (sql) => {
  await db.exec('set role service_role');
  try {
    return (await db.query(sql)).rows;
  } finally {
    await admin('reset role');
  }
};

const claim = (pushId) => server(`select * from public.claim_push('${pushId}')`);

test('traffic is announced once, after two confirmations', async () => {
  await report(A, 1, { type: 'traffic', name: 'Hamra' });
  await vote(B, 1, true);
  await vote(B, 1, true); // The same person again does not count.
  await vote(C, 1, false);
  assert.equal((await calls()).length, 0);
  await vote(D, 1, true);
  await vote(E, 1, true);
  const sent = await calls();
  assert.equal(sent.length, 1);
  assert.equal(sent[0].url, 'https://x.test/functions/v1/notify-traffic');
  assert.deepEqual(Object.keys(sent[0].body), ['id']); // No position or name.

  const [push] = await claim(sent[0].body.id);
  // The same square as in test/traffic_area_test.dart.
  assert.equal(push.topic, 'traffic_1130_1183');
  assert.equal(push.place_name, 'Hamra');
  assert.deepEqual(await claim(sent[0].body.id), []); // Works only once.
});

test('potholes are not announced, nor anything without a project address', async () => {
  await report(A, 1);
  for (const u of [B, C, D]) await vote(u, 1, true);
  await admin('delete from private.settings');
  await report(A, 2, { type: 'traffic' });
  for (const u of [B, C]) await vote(u, 2, true);
  assert.equal((await calls()).length, 0);
});

const subscribe = (user, name, { host = 'fcm.googleapis.com', topics = ['traffic_1130_1183'] } = {}) =>
  as(user, `select public.save_web_push('https://${host}/${name}', '${'k'.repeat(87)}',
    '${'a'.repeat(22)}', array['${topics.join("','")}'])`);

test('browsers in the area are notified, except those who know already', async () => {
  await report(A, 1, { type: 'traffic' });
  await subscribe(A, 'reporter');
  await subscribe(B, 'voter');
  await subscribe(D, 'nearby');
  await subscribe(E, 'far', { topics: ['traffic_1_1'] });
  await vote(B, 1, true);
  await vote(C, 1, true);
  const [push] = await claim((await calls())[0].body.id);
  assert.deepEqual(push.browsers.map((b) => b.endpoint), ['https://fcm.googleapis.com/nearby']);
  assert.equal(push.browsers[0].keys.auth, 'a'.repeat(22));
});

test('a browser belongs to one account, and is deleted with it', async () => {
  const owners = async () => (await admin('select user_id from private.web_push')).rows.map((r) => r.user_id);
  await subscribe(A, 'x');
  await subscribe(B, 'x');
  assert.deepEqual(await owners(), [B]);
  await as(A, `select public.delete_web_push('https://fcm.googleapis.com/x')`);
  assert.deepEqual(await owners(), [B]); // Not theirs any more.
  await as(B, `select public.delete_web_push('https://fcm.googleapis.com/x')`);
  assert.deepEqual(await owners(), []);
  await subscribe(B, 'y');
  await as(B, 'select public.delete_my_account()');
  assert.deepEqual(await owners(), []);
});

test('only real push services and map squares are accepted', async () => {
  for (const host of ['evil.example', 'fcm.googleapis.com.evil.example', 'fcm.googleapis.com@evil.example',
    'localhost', '169.254.169.254']) {
    await fails(subscribe(A, 'x', { host }), '23514');
  }
  await fails(subscribe(A, 'x', { topics: ['anything'] }), '22023');
  await fails(subscribe(null, 'x'), '42501');
  for (let i = 0; i < 10; i++) await subscribe(B, `n${i}`);
  await fails(subscribe(B, 'n10'), 'PT429');
});

test('the browser key pair is created once', async () => {
  const keys = async (arg) => (await server(`select public.web_push_keys(${arg}) as k`))[0].k;
  await admin(`delete from private.settings where key = 'web_push_keys'`);
  assert.equal(await keys('null'), null);
  assert.deepEqual(await keys(`'{"publicKey":"1"}'`), { publicKey: '1' });
  assert.deepEqual(await keys(`'{"publicKey":"2"}'`), { publicKey: '1' });
});

test('the notification text and lifetime are right', () => {
  const now = Date.parse('2026-01-01T00:00:00Z');
  const push = { topic: 't', severity: 'blocked', place_name: 'Hamra',
    expires_at: '2026-01-01T00:30:00Z' };
  const { message } = buildMessage(push, now);
  assert.equal(message.notification.title, 'Road blocked nearby');
  assert.equal(message.notification.body, 'Hamra, confirmed by other drivers');
  assert.equal(message.android.ttl, '1800s');
  assert.equal(buildMessage(push, now + 7200_000).message.android.ttl, '0s');
});

// --------------------------------------------------------------- backups

test('a backup can be restored into an empty project', async () => {
  await admin(`update auth.users set email = 'a@example.com' where id = '${A}'`);
  await admin(`insert into auth.identities values ('${id(9)}', '${A}')`);
  await report(A, 1, { name: 'شارع الحمرا' });
  await report(A, 2, { type: 'traffic' });
  await age(1, '90 days');
  await vote(B, 2, true);
  await vote(C, 2, true);
  await admin('truncate net.calls');
  const query = (sql, values) => db.query(sql, values);
  const saved = JSON.parse(JSON.stringify(await save(query)));

  await assert.rejects(restore(query, saved), /already has users/);
  await admin('truncate auth.users cascade');
  await restore(query, saved);
  assert.deepEqual(await save(query), saved);
  assert.equal((await calls()).length, 0); // Restoring notifies nobody.
  await fails(as(null, 'select * from public.incidents'), '42501');
  await report(A, 3);
  assert.equal((await admin(`select * from private.rate_limits where user_id = '${A}'`)).rows.length, 1);
});
