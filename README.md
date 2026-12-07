# ENSNormalize.swift
0-dependency [ENSIP-15](https://docs.ens.domains/ensip/15) in Swift

* Spec: [adraffy/ens-normalize-derive](https://github.com/adraffy/ens-normalize-derive) ([`derive/source.json`](./derive/source.json))
	* Unicode: `18.0.0`
	* Spec Hash: `b7fd265461b6d4a560fb68387aa6211252a4ac17fe65e3d1475571417e39461a`
* ✅️ Passes **100%** [ENSIP-15 Validation Tests](https://github.com/adraffy/ens-normalize-derive/blob/main/output/tests.json)
* ✅️ Passes **100%** [Unicode Normalization Tests](https://github.com/adraffy/ens-normalize-derive/blob/main/output/nf-tests.json)
* ✅️ Error messages match the [reference implementation](https://github.com/adraffy/ens-normalize-derive/blob/main/src/ensip15.ts)

```swift
import ENSNormalize
ENSIP15.shared // Main Library (global instance)
```

### Primary API [ENSIP15](./Sources/ENSNormalize/ENSIP15.swift)

```swift
// String -> String
// throws on invalid names
try "RaFFY🚴‍♂️.eTh".ensNormalized() // "raffy🚴‍♂.eth"

// works like ensNormalized()
try "1⃣2⃣.eth".ensBeautified() // "1️⃣2️⃣.eth"

// label type: "ASCII", "Emoji", "Common", "Latin", "Restricted[Bopo]", ...
try ENSIP15.shared.group(ofLabel: "€100").description // "Common"

// normalize without validation
try ENSIP15.normalizeFragment("AB--") // "ab--"
```

### Normalization Properties

* [Group](./Sources/ENSNormalize/Group.swift) — `.groups: [Group]` (in priority order)
* [EmojiSequence](./Sources/ENSNormalize/EmojiSequence.swift) — `.emojis: [EmojiSequence]`
* [Whole](./Sources/ENSNormalize/Whole.swift) — `.wholes: [Whole]`

### Error Handling

All errors are safe to print. [NormError](./Sources/ENSNormalize/NormError.swift) is the error enum.

```swift
do {
    try "x\u{302}".ensNormalized()
} catch {
    error.message // illegal placement: unsupported combining mark: "x + ◌̂"
}
```

### Unicode [Normalization Forms](./Sources/ENSNormalize/NF.swift)

```swift
import ENSNormalize

// [Cp] -> [Cp]
ENSIP15.shared.nf.C([0x65, 0x300]) // [0xE8]
ENSIP15.shared.nf.D([0xE8])        // [0x65, 0x300]
```

## Updating the Spec

The spec is derived in [ens-normalize-derive](https://github.com/adraffy/ens-normalize-derive) and stored in [`derive/`](./derive/) as JSON. [`compress`](./Sources/compress/) packs it into [`Sources/ENSNormalize/data/`](./Sources/ENSNormalize/data/) (`spec.bin`, `nf.bin`), picks the smallest encoding, and checks that the library decodes it back to the JSON.

```sh
swift run compress --download [ref]   # fetch spec + tests from ens-normalize-derive (default: main), then compress
swift run compress                    # derive/*.json => Sources/ENSNormalize/data/*.bin
swift run compress --check            # exit 1 if the payloads are stale (CI)
swift test
```

If the error messages changed, regenerate [`messages.json`](./Tests/ENSNormalizeTests/tests/messages.json) from the reference with [Bun](https://bun.sh): `bun scripts/messages.ts <path to an ens-normalize-derive checkout>`
