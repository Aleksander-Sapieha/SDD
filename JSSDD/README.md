# JSSDD

JSSDD is the JavaScript implementation of SDD 1.0. It provides parsing and
serialization from strings, as well as file loading and saving. It has no
runtime dependencies and requires Node.js 18 or newer.

## Usage

```js
const SDD = require("./JSSDD");

const source = `SDD 1.0
name is string "Source"
age is integer 17
version is decimal 1.5
active is boolean true
`;

const document = SDD.loads(source);
console.log(document.values.name);

const encoded = SDD.dumps({
    name: "Source",
    age: 17,
    version: new SDD.Decimal("1.5"),
});
SDD.dump(document.values, "output.sdd");
const loaded = SDD.load("output.sdd");
```

`loads` and `load` return an object with `version` and `values` properties.
Values map to JavaScript strings, booleans, `null`, arrays, and objects. Safe
integers are returned as `number`; larger integers are returned as `BigInt`.
Decimals are represented by `SDD.Decimal`, which preserves their exact text.
Use `new SDD.Decimal("1.25")` when serializing decimal values. JavaScript
numbers that are integers are serialized as SDD integers; other finite numbers
are serialized as decimals.

`load` and `dump` require a `.sdd` file extension (case-insensitive). Errors
are available as `SDDError`, `SDDSyntaxError`, `SDDTypeError`,
`SDDDuplicateKeyError`, `SDDVersionError`, and `SDDFileError`.

## Tests

From this directory, run:

```sh
npm test
```
