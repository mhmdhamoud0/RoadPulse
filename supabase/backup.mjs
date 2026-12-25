// Saves all accounts and records to a file, or restores them into an EMPTY
// project that already has the migrations. See docs/RELEASE.md.
//   node backup.mjs save
//   node backup.mjs restore backups/<file>.json
import fs from 'node:fs';
import { pathToFileURL } from 'node:url';

// Parents before children, because of the foreign keys.
const tables = ['auth.users', 'auth.identities', 'public.incidents', 'private.confirmations'];

export async function save(query) {
  const data = {};
  for (const table of tables) {
    const { rows } = await query(`select to_jsonb(t) as row from ${table} t`);
    data[table] = rows.map((r) => r.row);
  }
  return data;
}

export async function restore(query, data) {
  await query('begin');
  try {
    const { rows } = await query('select 1 from auth.users limit 1');
    if (rows.length) throw new Error('This project already has users. Restore only into an empty one.');
    // These would count rate limits, change times and send notifications.
    await query('alter table public.incidents disable trigger before_incident_insert');
    await query('alter table private.confirmations disable trigger after_confirmation');
    for (const table of tables) {
      const [schema, name] = table.split('.');
      // Generated columns are filled in by the database itself.
      const columns = await query(`select string_agg(quote_ident(column_name), ', ') as list
        from information_schema.columns
        where table_schema = '${schema}' and table_name = '${name}' and is_generated = 'NEVER'`);
      const list = columns.rows[0].list;
      await query(`insert into ${table} (${list})
        select ${list} from jsonb_populate_recordset(null::${table}, $1::jsonb)`,
        [JSON.stringify(data[table])]);
    }
    await query('alter table public.incidents enable trigger before_incident_insert');
    await query('alter table private.confirmations enable trigger after_confirmation');
    await query('commit');
  } catch (e) {
    await query('rollback');
    throw e;
  }
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const [, , command, file] = process.argv;
  const { DATABASE_URL, DATABASE_CA } = process.env;
  if (!DATABASE_URL || !DATABASE_CA || !(command === 'save' || (command === 'restore' && file))) {
    console.error('Set DATABASE_URL and DATABASE_CA, then run: node backup.mjs save | restore <file>');
    process.exit(1);
  }
  const { default: pg } = await import('pg');
  const client = new pg.Client({
    connectionString: DATABASE_URL,
    // Checks that we really talk to Supabase before sending anything.
    ssl: { ca: fs.readFileSync(DATABASE_CA, 'utf8') },
  });
  await client.connect();
  const query = (sql, values) => client.query(sql, values);
  try {
    if (command === 'save') {
      const data = await save(query);
      fs.mkdirSync('backups', { recursive: true });
      const name = `backups/${new Date().toISOString().replaceAll(':', '-')}.json`;
      fs.writeFileSync(name, JSON.stringify(data));
      console.log(`Saved ${name}:`, tables.map((t) => `${t} ${data[t].length}`).join(', '));
    } else {
      await restore(query, JSON.parse(fs.readFileSync(file, 'utf8')));
      console.log('Restored.');
    }
  } finally {
    await client.end();
  }
}
