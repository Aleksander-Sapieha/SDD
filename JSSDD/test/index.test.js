"use strict";

const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const test = require("node:test");
const SDD = require("../index");

test("parses primitive values and preserves exact decimal values", () => {
    const document = SDD.loads(`SDD 1.0
name is string "Source"
age is integer 17
large is integer 9007199254740993
version is decimal 1.500
active is boolean true
description is null
`);

    assert.equal(document.version, "1.0");
    assert.deepEqual(document.values, {
        name: "Source",
        age: 17,
        large: 9007199254740993n,
        version: new SDD.Decimal("1.500"),
        active: true,
        description: null,
    });
});

test("parses nested objects and arrays without changing SDD syntax", () => {
    const source = `SDD 1.0
players is array
    contains
        name is string "Source"
        inventory is array
            string "Sword"
        end
    end
    array
        integer 1
    end
end
`;
    const document = SDD.loads(source);

    assert.deepEqual(document.values.players, [
        { name: "Source", inventory: ["Sword"] },
        [1],
    ]);
});

test("dumps and parses nested data, escaped strings, and UTF-8", () => {
    const original = {
        title: 'Source "Data"\\Document\n✓',
        amount: new SDD.Decimal("1.25"),
        precise: new SDD.Decimal("0.100"),
        users: [{ name: "Zoë", active: true }, [null, 2]],
    };

    const encoded = SDD.dumps(original);
    assert.match(encoded, /^SDD 1\.0\n/);
    assert.deepEqual(SDD.loads(encoded).values, original);
    assert.match(SDD.dumps({ amount: 1.25 }), /amount is decimal 1\.25/);
});

test("rejects duplicate keys, unsupported versions, and invalid syntax", () => {
    assert.throws(
        () => SDD.loads("SDD 1.0\nvalue is integer 1\nvalue is integer 2"),
        SDD.SDDDuplicateKeyError,
    );
    assert.throws(() => SDD.loads("SDD 2.0\n"), SDD.SDDVersionError);
    assert.throws(() => SDD.loads('SDD 1.0\nvalue is string "unfinished'), SDD.SDDSyntaxError);
});

test("treats __proto__ as an ordinary object key", () => {
    const values = SDD.loads('SDD 1.0\n__proto__ is string "safe"\n').values;

    assert.equal(Object.getPrototypeOf(values), Object.prototype);
    assert.equal(Object.hasOwn(values, "__proto__"), true);
    assert.equal(values.__proto__, "safe");
});

test("rejects unsafe values and invalid object keys during serialization", () => {
    assert.throws(() => SDD.dumps({ value: Number.NaN }), SDD.SDDTypeError);
    assert.throws(() => SDD.dumps({ "not a key": 1 }), SDD.SDDTypeError);
    assert.throws(() => SDD.dumps({ value: 9007199254740992 }), SDD.SDDTypeError);
});

test("loads and dumps .sdd files case-insensitively", (t) => {
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), "jssdd-"));
    t.after(() => fs.rmSync(directory, { recursive: true, force: true }));

    for (const filename of ["data.sdd", "data.SDD"]) {
        const filepath = path.join(directory, filename);
        SDD.dump({ greeting: "hello" }, filepath);
        assert.deepEqual(SDD.load(filepath).values, { greeting: "hello" });
    }
});

test("rejects invalid file extensions before opening files", () => {
    assert.throws(() => SDD.load("missing.txt"), SDD.SDDFileError);
    assert.throws(() => SDD.dump({ value: 1 }, "missing.txt"), SDD.SDDFileError);
});
