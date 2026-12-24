// Prints what lookup really answers for one title, for the database tests.  node tests/lookup/details.mjs film 700
import { KEYS } from './sources.mjs'; import { handle } from '../../supabase/functions/lookup/index.ts';
const [kind, id] = process.argv.slice(2);
console.log(await (await handle(new Request('http://x/', { method: 'POST', headers: { authorization: 'Bearer a.b.c' }, body: JSON.stringify({ kind, id }) }), k => KEYS[k])).text());
