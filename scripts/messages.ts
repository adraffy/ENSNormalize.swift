// Regenerates Tests/ENSNormalizeTests/tests/messages.json: error messages from the reference
// implementation (ens-normalize-derive/src/ensip15.ts), a few examples of each kind of message.
//
// usage: bun scripts/messages.ts <path to an ens-normalize-derive checkout>

const derive = process.argv[2];
if (!derive) throw new Error('usage: bun scripts/messages.ts <ens-normalize-derive>');
const root = new URL('../', import.meta.url).pathname;
const {loadENSIP15} = await import(`${derive}/src/ensip15.ts`);
const ens = await loadENSIP15(new URL(`file://${derive}/output/`));
const tests: {name: string}[] = await Bun.file(`${root}/Tests/ENSNormalizeTests/tests/tests.json`).json();

const kinds = new Map<string, {name: string; error: string}[]>();
for (const {name} of tests) {
	if (name === 'version') continue;
	if (/[\uD800-\uDFFF]/.test(name.replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, ''))) continue; // lone surrogates aren't Swift strings
	const error = ens.split(name).find((x: {error?: Error}) => x.error)?.error?.message;
	if (!error) continue;
	const kind = error
		.replace(/"[^"]*"/g, '"_"')
		.replace(/\{[0-9A-F]+\}/g, '{_}')
		.replace(/\(\d+\/\d+\)/, '')
		.replace(/(Restricted\[\w+\]|[A-Z][a-z]+)/g, 'G');
	let v = kinds.get(kind);
	if (!v) kinds.set(kind, (v = []));
	if (v.length < 10) v.push({name, error});
}
const out = [...kinds.values()].flat();
await Bun.write(`${root}/Tests/ENSNormalizeTests/tests/messages.json`, `${JSON.stringify(out, null, '\t')}\n`);
console.log(`${out.length} messages (${kinds.size} kinds)`);
