"use strict";

const fs = require("node:fs");
const path = require("node:path");
const { fileURLToPath } = require("node:url");

class SDDError extends Error {}
class SDDSyntaxError extends SDDError {}
class SDDTypeError extends SDDError {}
class SDDDuplicateKeyError extends SDDError {}
class SDDVersionError extends SDDError {}
class SDDFileError extends SDDError {}

class Decimal {
    constructor(value) {
        const text = String(value);
        if (!/^-?\d+\.\d+$/.test(text)) {
            throw new SDDTypeError(`Invalid decimal value: ${text}`);
        }
        this.value = text;
        Object.freeze(this);
    }

    toString() {
        return this.value;
    }
}

const KEYWORDS = new Map([
    ["SDD", "SDD"],
    ["is", "IS"],
    ["contains", "CONTAINS"],
    ["end", "END"],
    ["type", "TYPE"],
    ["string", "STRING_TYPE"],
    ["integer", "INTEGER_TYPE"],
    ["decimal", "DECIMAL_TYPE"],
    ["boolean", "BOOLEAN_TYPE"],
    ["null", "NULL_TYPE"],
    ["array", "ARRAY_TYPE"],
    ["true", "BOOLEAN"],
    ["false", "BOOLEAN"],
]);

class Lexer {
    constructor(source) {
        if (typeof source !== "string") {
            throw new SDDSyntaxError("SDD source must be a string");
        }
        if (source.startsWith("\uFEFF")) {
            throw new SDDSyntaxError("UTF-8 BOM is not permitted");
        }

        this.source = source;
        this.position = 0;
        this.line = 1;
        this.column = 1;
        this.tokens = [];
    }

    current() {
        return this.source[this.position] ?? null;
    }

    advance() {
        const char = this.current();
        if (char === null) return null;

        this.position += 1;
        if (char === "\n") {
            this.line += 1;
            this.column = 1;
        } else {
            this.column += 1;
        }
        return char;
    }

    add(type, value, line, column) {
        this.tokens.push({ type, value, line, column });
    }

    error(message, line = this.line, column = this.column) {
        throw new SDDSyntaxError(`${message} at ${line}:${column}`);
    }

    readString() {
        const line = this.line;
        const column = this.column;
        this.advance();
        let value = "";
        const escapes = new Map([['"', '"'], ["\\", "\\"], ["n", "\n"], ["t", "\t"]]);

        while (this.current() !== null) {
            const char = this.advance();
            if (char === '"') {
                this.add("STRING", value, line, column);
                return;
            }
            if (char === "\n" || char === "\r") {
                this.error("Multiline strings are forbidden", line, column);
            }
            if (char === "\\") {
                const escaped = this.current();
                if (escaped === null) {
                    this.error("Unterminated escape");
                }
                if (!escapes.has(escaped)) {
                    this.error("Invalid escape sequence");
                }
                this.advance();
                value += escapes.get(escaped);
            } else {
                value += char;
            }
        }

        this.error("Unterminated string", line, column);
    }

    readNumber() {
        const line = this.line;
        const column = this.column;
        let value = "";

        if (this.current() === "-") value += this.advance();
        if (this.current() === null || !/[0-9]/.test(this.current())) {
            this.error("Invalid number", line, column);
        }
        while (this.current() !== null && /[0-9]/.test(this.current())) {
            value += this.advance();
        }

        if (this.current() === ".") {
            value += this.advance();
            if (this.current() === null || !/[0-9]/.test(this.current())) {
                this.error("Invalid decimal", line, column);
            }
            while (this.current() !== null && /[0-9]/.test(this.current())) {
                value += this.advance();
            }
            this.add("DECIMAL", value, line, column);
        } else {
            this.add("INTEGER", value, line, column);
        }
    }

    readIdentifier() {
        const line = this.line;
        const column = this.column;
        let value = "";
        while (this.current() !== null && /[\p{L}\p{N}_]/u.test(this.current())) {
            value += this.advance();
        }
        this.add(KEYWORDS.get(value) ?? "IDENTIFIER", value, line, column);
    }

    tokenize() {
        while (this.current() !== null) {
            const char = this.current();
            if (char === " " || char === "\t") {
                this.advance();
            } else if (char === "\r" || char === "\n") {
                const line = this.line;
                const column = this.column;
                if (char === "\r") {
                    this.advance();
                    if (this.current() === "\n") this.advance();
                } else {
                    this.advance();
                }
                this.add("NEWLINE", "\n", line, column);
            } else if (char === "#") {
                while (this.current() !== null && this.current() !== "\n" && this.current() !== "\r") {
                    this.advance();
                }
            } else if (char === '"') {
                this.readString();
            } else if (char === "-" || /[0-9]/.test(char)) {
                this.readNumber();
            } else if (/[\p{L}_]/u.test(char)) {
                this.readIdentifier();
            } else {
                this.error(`Unexpected character ${JSON.stringify(char)}`);
            }
        }

        this.add("EOF", null, this.line, this.column);
        return this.tokens;
    }
}

class Parser {
    constructor(source) {
        this.tokens = new Lexer(source).tokenize();
        this.position = 0;
    }

    current() {
        return this.tokens[this.position];
    }

    advance() {
        return this.tokens[this.position++];
    }

    error(message) {
        const token = this.current();
        throw new SDDSyntaxError(`${message} at ${token.line}:${token.column}`);
    }

    expect(type) {
        if (this.current().type !== type) {
            this.error(`Expected ${type}, got ${this.current().type}`);
        }
        return this.advance();
    }

    skipNewlines() {
        while (this.current().type === "NEWLINE") this.advance();
    }

    parse() {
        this.skipNewlines();
        this.expect("SDD");
        const version = this.expect("DECIMAL").value;
        if (version !== "1.0") {
            throw new SDDVersionError(`Unsupported SDD version: ${version}`);
        }
        this.skipNewlines();
        const values = this.parseStatements();
        this.expect("EOF");
        return { version, values };
    }

    parseStatements(nested = false) {
        const values = {};
        while (true) {
            this.skipNewlines();
            const token = this.current();
            if (token.type === "EOF") {
                if (nested) this.error("Expected 'end'");
                break;
            }
            if (token.type === "END") {
                if (!nested) this.error("Unexpected 'end'");
                this.advance();
                break;
            }

            const name = this.expect("IDENTIFIER").value;
            if (Object.hasOwn(values, name)) {
                throw new SDDDuplicateKeyError(`Duplicate key: ${name}`);
            }
            this.skipNewlines();
            if (this.current().type === "CONTAINS") {
                this.advance();
                Object.defineProperty(values, name, {
                    value: this.parseStatements(true),
                    enumerable: true,
                    configurable: true,
                    writable: true,
                });
            } else if (this.current().type === "IS") {
                this.advance();
                Object.defineProperty(values, name, {
                    value: this.parseAssignment(),
                    enumerable: true,
                    configurable: true,
                    writable: true,
                });
            } else {
                this.error("Expected 'is' or 'contains'");
            }
        }
        return values;
    }

    parseAssignment() {
        const type = this.advance();
        if (type.type === "ARRAY_TYPE") return this.parseArray();
        return this.parseTypedValue(type);
    }

    parseTypedValue(type) {
        switch (type.type) {
            case "STRING_TYPE":
                return this.expect("STRING").value;
            case "INTEGER_TYPE": {
                const value = this.expect("INTEGER").value;
                const integer = BigInt(value);
                return integer >= BigInt(Number.MIN_SAFE_INTEGER) &&
                    integer <= BigInt(Number.MAX_SAFE_INTEGER)
                    ? Number(value)
                    : integer;
            }
            case "DECIMAL_TYPE":
                return new Decimal(this.expect("DECIMAL").value);
            case "BOOLEAN_TYPE":
                return this.expect("BOOLEAN").value === "true";
            case "NULL_TYPE":
                return null;
            default:
                this.error("Unknown or unsupported type");
        }
    }

    parseArray() {
        const values = [];
        this.skipNewlines();
        while (this.current().type !== "END") {
            if (this.current().type === "EOF") {
                this.error("Expected 'end' to close array");
            }

            const token = this.current();
            if (token.type === "CONTAINS") {
                this.advance();
                values.push(this.parseStatements(true));
            } else if (token.type === "ARRAY_TYPE") {
                this.advance();
                values.push(this.parseArray());
            } else {
                values.push(this.parseTypedValue(this.advance()));
            }

            if (this.current().type !== "NEWLINE" && this.current().type !== "END") {
                this.error("Expected a new line or 'end' after array item");
            }
            this.skipNewlines();
        }
        this.expect("END");
        return values;
    }
}

function loads(source) {
    return new Parser(source).parse();
}

function filePath(filepath) {
    try {
        const filename = filepath instanceof URL ? fileURLToPath(filepath) : filepath;
        if (typeof filename !== "string" || path.extname(filename).toLowerCase() !== ".sdd") {
            throw new SDDFileError("Please use a .sdd file extension");
        }
        return filename;
    } catch (error) {
        if (error instanceof SDDError) throw error;
        throw new SDDFileError("Please provide a valid .sdd file path");
    }
}

function load(filepath) {
    return loads(fs.readFileSync(filePath(filepath), "utf8"));
}

function isObject(value) {
    if (value === null || Array.isArray(value) || typeof value !== "object" || value instanceof Decimal) {
        return false;
    }
    const prototype = Object.getPrototypeOf(value);
    return prototype === Object.prototype || prototype === null;
}

function formatNumber(value) {
    let text = String(value);
    if (!/[eE]/.test(text)) return text;
    const [coefficient, exponentText] = text.toLowerCase().split("e");
    const exponent = Number(exponentText);
    const negative = coefficient.startsWith("-");
    const unsigned = negative ? coefficient.slice(1) : coefficient;
    const [whole, fraction = ""] = unsigned.split(".");
    const digits = whole + fraction;
    const decimalPosition = whole.length + exponent;
    let expanded;
    if (decimalPosition <= 0) {
        expanded = `0.${"0".repeat(-decimalPosition)}${digits}`;
    } else if (decimalPosition >= digits.length) {
        expanded = `${digits}${"0".repeat(decimalPosition - digits.length)}`;
    } else {
        expanded = `${digits.slice(0, decimalPosition)}.${digits.slice(decimalPosition)}`;
    }
    return `${negative ? "-" : ""}${expanded}`;
}

function serializePrimitive(value) {
    if (value instanceof Decimal) return `decimal ${value}`;
    if (value === null) return "null";
    if (typeof value === "boolean") return `boolean ${value}`;
    if (typeof value === "string") {
        if (value.includes("\r")) {
            throw new SDDTypeError("SDD strings cannot contain carriage returns");
        }
        const escaped = value
            .replace(/\\/g, "\\\\")
            .replace(/"/g, '\\"')
            .replace(/\n/g, "\\n")
            .replace(/\t/g, "\\t");
        return `string "${escaped}"`;
    }
    if (typeof value === "bigint") return `integer ${value}`;
    if (typeof value === "number") {
        if (!Number.isFinite(value)) throw new SDDTypeError("SDD does not support non-finite numbers");
        if (Number.isInteger(value)) {
            if (!Number.isSafeInteger(value)) {
                throw new SDDTypeError("Use BigInt for integers outside the safe integer range");
            }
            return `integer ${value}`;
        }
        const decimal = formatNumber(value);
        if (!/^-?\d+\.\d+$/.test(decimal)) {
            throw new SDDTypeError(`Unsupported decimal value: ${decimal}`);
        }
        return `decimal ${decimal}`;
    }
    throw new SDDTypeError(`Unsupported JavaScript type: ${typeof value}`);
}

const RESERVED_IDENTIFIERS = new Set(KEYWORDS.keys());
function entriesOf(value) {
    for (const key of Object.keys(value)) {
        if (!/^[\p{L}_][\p{L}\p{N}_]*$/u.test(key) || RESERVED_IDENTIFIERS.has(key)) {
            throw new SDDTypeError(`Invalid SDD object key: ${key}`);
        }
    }
    return Object.entries(value);
}

function serializeAssignment(name, value, indent = 0) {
    const prefix = " ".repeat(indent);
    if (isObject(value)) {
        return [
            `${prefix}${name} contains`,
            ...entriesOf(value).flatMap(([key, item]) => serializeAssignment(key, item, indent + 4)),
            `${prefix}end`,
        ];
    }
    if (Array.isArray(value)) {
        return [
            `${prefix}${name} is array`,
            ...value.flatMap((item) => serializeArrayItem(item, indent + 4)),
            `${prefix}end`,
        ];
    }
    return [`${prefix}${name} is ${serializePrimitive(value)}`];
}

function serializeArrayItem(value, indent) {
    const prefix = " ".repeat(indent);
    if (isObject(value)) {
        return [
            `${prefix}contains`,
            ...entriesOf(value).flatMap(([key, item]) => serializeAssignment(key, item, indent + 4)),
            `${prefix}end`,
        ];
    }
    if (Array.isArray(value)) {
        return [
            `${prefix}array`,
            ...value.flatMap((item) => serializeArrayItem(item, indent + 4)),
            `${prefix}end`,
        ];
    }
    return [`${prefix}${serializePrimitive(value)}`];
}

function dumps(data) {
    if (!isObject(data)) {
        throw new SDDTypeError("SDD root data must be an object");
    }
    return ["SDD 1.0", ...entriesOf(data).flatMap(([key, value]) => serializeAssignment(key, value)), ""].join("\n");
}

function dump(data, filepath) {
    const filename = filePath(filepath);
    fs.writeFileSync(filename, dumps(data), "utf8");
}

module.exports = {
    Decimal,
    SDDError,
    SDDSyntaxError,
    SDDTypeError,
    SDDDuplicateKeyError,
    SDDVersionError,
    SDDFileError,
    load,
    loads,
    dump,
    dumps,
};
