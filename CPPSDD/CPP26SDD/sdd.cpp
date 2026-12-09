
#ifndef __cplusplus
#error "This file requires C++"
#endif

#include "sdd.hpp"

#include <charconv>
#include <cctype>
#include <fstream>
#include <iterator>
#include <system_error>
#include <utility>

namespace sdd {
namespace {

struct Token {
    std::string type;
    std::string value;
    std::size_t line;
    std::size_t column;
};

class Lexer {
public:
    explicit Lexer(const std::string& source) : source_(source) {
        if (source_.size() >= 3 &&
            static_cast<unsigned char>(source_[0]) == 0xef &&
            static_cast<unsigned char>(source_[1]) == 0xbb &&
            static_cast<unsigned char>(source_[2]) == 0xbf)
            throw Error(ErrorCode::syntax, "UTF-8 BOM is not permitted");
    }

    std::vector<Token> tokenize() {
        while (!at_end()) {
            const char character = current();
            if (character == ' ' || character == '\t') {
                advance();
            } else if (character == '\r' || character == '\n') {
                const std::size_t line = line_;
                const std::size_t column = column_;
                if (character == '\r') {
                    advance();
                    if (!at_end() && current() == '\n')
                        advance();
                } else {
                    advance();
                }
                add("NEWLINE", "\n", line, column);
            } else if (character == '#') {
                while (!at_end() && current() != '\n' && current() != '\r')
                    advance();
            } else if (character == '"') {
                read_string();
            } else if (character == '-' || is_digit(character)) {
                read_number();
            } else if (is_alpha(character) || character == '_') {
                read_identifier();
            } else {
                throw Error(
                    ErrorCode::syntax,
                    "Unexpected character '" + std::string(1, character) +
                        "' at " + location(line_, column_)
                );
            }
        }
        add("EOF", "", line_, column_);
        return tokens_;
    }

private:
    const std::string& source_;
    std::size_t position_ = 0;
    std::size_t line_ = 1;
    std::size_t column_ = 1;
    std::vector<Token> tokens_;

    bool at_end() const {
        return position_ >= source_.size();
    }

    char current() const {
        return source_[position_];
    }

    char advance() {
        const char character = current();
        ++position_;
        if (character == '\n') {
            ++line_;
            column_ = 1;
        } else {
            ++column_;
        }
        return character;
    }

    static bool is_digit(char character) {
        return std::isdigit(static_cast<unsigned char>(character)) != 0;
    }

    static bool is_alpha(char character) {
        return std::isalpha(static_cast<unsigned char>(character)) != 0;
    }

    static std::string location(std::size_t line, std::size_t column) {
        return std::to_string(line) + ":" + std::to_string(column);
    }

    void add(
        std::string type,
        std::string value,
        std::size_t line,
        std::size_t column
    ) {
        tokens_.push_back(
            Token{std::move(type), std::move(value), line, column}
        );
    }

    void read_string() {
        const std::size_t line = line_;
        const std::size_t column = column_;
        advance();
        std::string value;

        while (!at_end()) {
            const char character = advance();
            if (character == '"') {
                add("STRING", std::move(value), line, column);
                return;
            }
            if (character == '\n' || character == '\r')
                throw Error(
                    ErrorCode::syntax,
                    "Multiline strings are forbidden at " +
                        location(line, column)
                );
            if (character == '\\') {
                if (at_end())
                    throw Error(
                        ErrorCode::syntax,
                        "Unterminated escape at " + location(line_, column_)
                    );
                const char escaped = current();
                switch (escaped) {
                    case '"': value.push_back('"'); break;
                    case '\\': value.push_back('\\'); break;
                    case 'n': value.push_back('\n'); break;
                    case 't': value.push_back('\t'); break;
                    default:
                        throw Error(
                            ErrorCode::syntax,
                            "Invalid escape sequence at " +
                                location(line_, column_)
                        );
                }
                advance();
            } else {
                value.push_back(character);
            }
        }

        throw Error(
            ErrorCode::syntax,
            "Unterminated string at " + location(line, column)
        );
    }

    void read_number() {
        const std::size_t line = line_;
        const std::size_t column = column_;
        std::string value;
        if (current() == '-')
            value.push_back(advance());
        while (!at_end() && is_digit(current()))
            value.push_back(advance());

        std::string type = "INTEGER";
        if (!at_end() && current() == '.') {
            value.push_back(advance());
            if (at_end() || !is_digit(current()))
                throw Error(
                    ErrorCode::syntax,
                    "Invalid decimal at " + location(line, column)
                );
            while (!at_end() && is_digit(current()))
                value.push_back(advance());
            type = "DECIMAL";
        }
        add(std::move(type), std::move(value), line, column);
    }

    void read_identifier() {
        const std::size_t line = line_;
        const std::size_t column = column_;
        std::string value;
        while (!at_end()) {
            const char character = current();
            if (!is_alpha(character) && !is_digit(character) &&
                character != '_')
                break;
            value.push_back(advance());
        }

        std::string type = "IDENTIFIER";
        if (value == "SDD") type = "SDD";
        else if (value == "is") type = "IS";
        else if (value == "contains") type = "CONTAINS";
        else if (value == "end") type = "END";
        else if (value == "type") type = "TYPE";
        else if (value == "string") type = "STRING_TYPE";
        else if (value == "integer") type = "INTEGER_TYPE";
        else if (value == "decimal") type = "DECIMAL_TYPE";
        else if (value == "boolean") type = "BOOLEAN_TYPE";
        else if (value == "null") type = "NULL_TYPE";
        else if (value == "array") type = "ARRAY_TYPE";
        else if (value == "true" || value == "false") type = "BOOLEAN";
        add(std::move(type), std::move(value), line, column);
    }
};

class Parser {
public:
    explicit Parser(const std::string& source) : tokens_(Lexer(source).tokenize()) {}

    Object parse() {
        skip_newlines();
        expect("SDD");
        const Token& version = expect("DECIMAL");
        if (version.value != "1.0")
            throw Error(
                ErrorCode::version,
                "Unsupported SDD version: " + version.value
            );
        skip_newlines();
        Object result = parse_statements(false);
        expect("EOF");
        return result;
    }

private:
    std::vector<Token> tokens_;
    std::size_t position_ = 0;

    const Token& current() const {
        return tokens_[position_];
    }

    const Token& advance() {
        const Token& token = current();
        if (position_ + 1 < tokens_.size())
            ++position_;
        return token;
    }

    [[noreturn]] void error(ErrorCode code, const std::string& message) const {
        throw Error(
            code,
            message + " at " + std::to_string(current().line) + ":" +
                std::to_string(current().column)
        );
    }

    const Token& expect(const std::string& type) {
        if (current().type != type)
            error(
                ErrorCode::syntax,
                "Expected " + type + ", got " + current().type
            );
        return advance();
    }

    void skip_newlines() {
        while (current().type == "NEWLINE")
            advance();
    }

    Object parse_statements(bool nested) {
        Object values;
        while (true) {
            skip_newlines();
            if (current().type == "EOF") {
                if (nested)
                    error(ErrorCode::syntax, "Expected 'end'");
                return values;
            }
            if (current().type == "END") {
                if (!nested)
                    error(ErrorCode::syntax, "Unexpected 'end'");
                advance();
                return values;
            }

            const std::string name = expect("IDENTIFIER").value;
            if (values.find(name) != values.end())
                error(ErrorCode::duplicate_key, "Duplicate key: " + name);
            skip_newlines();

            Value value;
            if (current().type == "CONTAINS") {
                advance();
                value = Value(parse_statements(true));
            } else if (current().type == "IS") {
                advance();
                value = parse_assignment();
            } else {
                error(ErrorCode::syntax, "Expected 'is' or 'contains'");
            }
            values.emplace(name, std::move(value));
        }
    }

    Value parse_assignment() {
        const Token& type = advance();
        if (type.type == "ARRAY_TYPE")
            return parse_array();
        return parse_typed_value(type);
    }

    Value parse_typed_value(const Token& type) {
        if (type.type == "STRING_TYPE")
            return Value(expect("STRING").value);
        if (type.type == "INTEGER_TYPE") {
            const Token& token = expect("INTEGER");
            std::int64_t value;
            const char* begin = token.value.data();
            const char* end = begin + token.value.size();
            const auto result = std::from_chars(begin, end, value);
            if (result.ec != std::errc{} || result.ptr != end)
                error(ErrorCode::type, "Invalid integer value");
            return Value(value);
        }
        if (type.type == "DECIMAL_TYPE")
            return Value(Decimal{expect("DECIMAL").value});
        if (type.type == "BOOLEAN_TYPE")
            return Value(expect("BOOLEAN").value == "true");
        if (type.type == "NULL_TYPE")
            return Value(nullptr);
        error(ErrorCode::type, "Unknown or unsupported type");
    }

    Value parse_array() {
        Array values;
        skip_newlines();
        while (current().type != "END") {
            if (current().type == "EOF")
                error(ErrorCode::syntax, "Expected 'end' to close array");

            Value value;
            if (current().type == "CONTAINS") {
                advance();
                value = Value(parse_statements(true));
            } else if (current().type == "ARRAY_TYPE") {
                advance();
                value = parse_array();
            } else {
                const Token& type = advance();
                value = parse_typed_value(type);
            }
            values.push_back(std::move(value));

            if (current().type != "NEWLINE" && current().type != "END")
                error(
                    ErrorCode::syntax,
                    "Expected a new line or 'end' after array item"
                );
            skip_newlines();
        }
        expect("END");
        return Value(std::move(values));
    }
};

bool has_sdd_extension(const std::string& filepath) {
    if (filepath.size() < 4)
        return false;
    std::string extension = filepath.substr(filepath.size() - 4);
    for (char& character : extension)
        character = static_cast<char>(
            std::tolower(static_cast<unsigned char>(character))
        );
    return extension == ".sdd";
}

void append_indent(std::string& output, std::size_t indent) {
    output.append(indent, ' ');
}

void serialize_value(
    std::string& output,
    const Value& value,
    std::size_t indent
);

void serialize_assignment(
    std::string& output,
    const std::string& name,
    const Value& value,
    std::size_t indent
) {
    if (name.find('\0') != std::string::npos)
        throw Error(ErrorCode::type, "Object keys cannot contain NUL");
    append_indent(output, indent);
    if (const auto* object = std::get_if<Object>(&value.storage)) {
        output += name + " contains\n";
        for (const auto& entry : *object) {
            serialize_assignment(output, entry.first, entry.second, indent + 4);
            output.push_back('\n');
        }
        append_indent(output, indent);
        output += "end";
        return;
    }
    output += name + " is ";
    serialize_value(output, value, 0);
}

void serialize_value(
    std::string& output,
    const Value& value,
    std::size_t indent
) {
    if (std::holds_alternative<std::nullptr_t>(value.storage)) {
        append_indent(output, indent);
        output += "null";
    } else if (const auto* item = std::get_if<bool>(&value.storage)) {
        append_indent(output, indent);
        output += *item ? "boolean true" : "boolean false";
    } else if (const auto* item = std::get_if<std::int64_t>(&value.storage)) {
        append_indent(output, indent);
        output += "integer " + std::to_string(*item);
    } else if (const auto* item = std::get_if<Decimal>(&value.storage)) {
        if (item->value.find('\0') != std::string::npos)
            throw Error(ErrorCode::type, "Decimal values cannot contain NUL");
        append_indent(output, indent);
        output += "decimal " + item->value;
    } else if (const auto* item = std::get_if<std::string>(&value.storage)) {
        if (item->find('\0') != std::string::npos)
            throw Error(ErrorCode::type, "String values cannot contain NUL");
        append_indent(output, indent);
        output += "string \"";
        for (char character : *item) {
            switch (character) {
                case '\\': output += "\\\\"; break;
                case '"': output += "\\\""; break;
                case '\n': output += "\\n"; break;
                case '\t': output += "\\t"; break;
                default: output.push_back(character); break;
            }
        }
        output.push_back('"');
    } else if (const auto* array = std::get_if<Array>(&value.storage)) {
        append_indent(output, indent);
        output += "array\n";
        for (const Value& item : *array) {
            append_indent(output, indent + 4);
            serialize_value(output, item, indent + 4);
            output.push_back('\n');
        }
        append_indent(output, indent);
        output += "end";
    } else {
        const Object& object = std::get<Object>(value.storage);
        append_indent(output, indent);
        output += "contains\n";
        for (const auto& entry : object) {
            serialize_assignment(output, entry.first, entry.second, indent + 4);
            output.push_back('\n');
        }
        append_indent(output, indent);
        output += "end";
    }
}

}

bool Decimal::operator==(const Decimal& other) const {
    return value == other.value;
}

Value::Value() : storage(nullptr) {}
Value::Value(std::nullptr_t) : storage(nullptr) {}
Value::Value(bool value) : storage(value) {}
Value::Value(int value) : storage(static_cast<std::int64_t>(value)) {}
Value::Value(std::int64_t value) : storage(value) {}
Value::Value(Decimal value) : storage(std::move(value)) {}
Value::Value(std::string value) : storage(std::move(value)) {}
Value::Value(const char* value)
    : storage(value == nullptr ? Storage(nullptr) : Storage(std::string(value))) {}
Value::Value(Array value) : storage(std::move(value)) {}
Value::Value(Object value) : storage(std::move(value)) {}

bool Value::operator==(const Value& other) const {
    return storage == other.storage;
}

Error::Error(ErrorCode code, const std::string& message)
    : std::runtime_error(message), code_(code) {}

ErrorCode Error::code() const noexcept {
    return code_;
}

Object loads(const std::string& source) {
    if (source.find('\0') != std::string::npos)
        throw Error(ErrorCode::syntax, "SDD source cannot contain NUL");
    return Parser(source).parse();
}

Object load(const std::string& filepath) {
    if (!has_sdd_extension(filepath))
        throw Error(ErrorCode::file, "Please use a .sdd file extension");
    if (filepath.find('\0') != std::string::npos)
        throw Error(ErrorCode::file, "File path cannot contain NUL");

    std::ifstream file(filepath, std::ios::binary);
    if (!file)
        throw Error(ErrorCode::file, "Could not open input file");
    const std::istreambuf_iterator<char> begin(file);
    const std::istreambuf_iterator<char> end;
    const std::string source(begin, end);
    if (file.bad())
        throw Error(ErrorCode::file, "Could not read input file");
    return loads(source);
}

std::string dumps(const Object& data) {
    std::string output = "SDD 1.0\n";
    for (const auto& entry : data) {
        if (entry.first.find('\0') != std::string::npos)
            throw Error(ErrorCode::type, "Object keys cannot contain NUL");
        serialize_assignment(output, entry.first, entry.second, 0);
        output.push_back('\n');
    }
    return output;
}

void dump(const Object& data, const std::string& filepath) {
    if (!has_sdd_extension(filepath))
        throw Error(ErrorCode::file, "Please use a .sdd file extension");
    if (filepath.find('\0') != std::string::npos)
        throw Error(ErrorCode::file, "File path cannot contain NUL");

    const std::string source = dumps(data);
    std::ofstream file(filepath, std::ios::binary);
    if (!file)
        throw Error(ErrorCode::file, "Could not open output file");
    file.write(source.data(), static_cast<std::streamsize>(source.size()));
    if (!file)
        throw Error(ErrorCode::file, "Could not write output file");
}

}
