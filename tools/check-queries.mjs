// Controleert alle opdrachten in Queries.swift tegen het schema van de Unraid-API.
// Gebruik: npm i graphql@16 && node tools/check-queries.mjs pad/naar/generated-schema.graphql
import { readFileSync } from 'node:fs';
import { buildSchema, parse, validate } from 'graphql';
const schema = buildSchema(readFileSync(process.argv[2], 'utf8'));
const source = readFileSync(new URL('../Stuurhut/Core/Queries.swift', import.meta.url), 'utf8');
let bad = 0, count = 0;
for (const [, name, text] of source.matchAll(/static let (\w+) = "(.*)"/g)) {
  count++;
  for (const e of validate(schema, parse(text))) { bad++; console.error(`${name}: ${e.message}`); }
}
console.log(`${count} opdrachten gecontroleerd, ${bad} fouten`);
process.exit(bad || !count ? 1 : 0);
