#include "sdd.hpp"

#include <cctype>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <memory>
#include <utility>

extern "C" {
#include "../CSDD/sdd.h"
}

namespace sdd {
namespace {

ErrorCode error_code(SDDErrorType type) {
    switch (type) {
        case SDD_SYNTAX_ERROR:
            return ErrorCode::syntax;
        case SDD_TYPE_ERROR:
            return ErrorCode::type;
        case SDD_DUPLICATE_KEY_ERROR:
            return ErrorCode::duplicate_key;
        case SDD_VERSION_ERROR:
            return ErrorCode::version;
        case SDD_MEMORY_ERROR:
            return ErrorCode::memory;
        case SDD_FILE_ERROR:
            return ErrorCode::file;
        case SDD_ERROR_NONE:
        default:
            return ErrorCode::syntax;
    }
}

[[noreturn]] void throw_error(const SDDError& error) {
    throw Error(error_code(error.type), error.message);
}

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

Value from_c_value(const ::Value& value) {
    switch (value.type) {
        case VALUE_STRING:
            return Value(value.data.string);
        case VALUE_INTEGER:
            return Value(value.data.integer);
        case VALUE_DECIMAL:
            return Value(Decimal{value.data.decimal});
        case VALUE_BOOLEAN:
            return Value(value.data.boolean != 0);
        case VALUE_NULL:
            return Value(nullptr);
        case VALUE_ARRAY: {
            Array array;
            array.reserve(value.data.array.count);
            for (std::size_t i = 0; i < value.data.array.count; ++i)
                array.push_back(from_c_value(value.data.array.items[i]));
            return Value(std::move(array));
        }
        case VALUE_OBJECT: {
            Object object;
            for (std::size_t i = 0; i < value.data.object.count; ++i) {
                const ObjectEntry& entry = value.data.object.entries[i];
                object.emplace(entry.key, from_c_value(*entry.value));
            }
            return Value(std::move(object));
        }
    }

    throw std::runtime_error("Invalid value returned by the SDD parser");
}

::Value to_c_value(const Value& value) {
    if (std::holds_alternative<std::nullptr_t>(value.storage))
        return value_null();

    if (const auto* item = std::get_if<bool>(&value.storage))
        return value_boolean(*item);

    if (const auto* item = std::get_if<std::int64_t>(&value.storage))
        return value_integer(*item);

    if (const auto* item = std::get_if<Decimal>(&value.storage)) {
        if (item->value.find('\0') != std::string::npos)
            throw Error(ErrorCode::type, "Decimal values cannot contain NUL");
        ::Value result = value_decimal(item->value.c_str());
        if (result.data.decimal == nullptr)
            throw std::bad_alloc();
        return result;
    }

    if (const auto* item = std::get_if<std::string>(&value.storage)) {
        if (item->find('\0') != std::string::npos)
            throw Error(ErrorCode::type, "String values cannot contain NUL");
        ::Value result = value_string(item->c_str());
        if (result.data.string == nullptr)
            throw std::bad_alloc();
        return result;
    }

    if (const auto* items = std::get_if<Array>(&value.storage)) {
        ::Value result = value_array();
        try {
            for (const Value& item : *items) {
                ::Value child = to_c_value(item);
                if (!array_append(&result.data.array, child)) {
                    value_destroy(&child);
                    throw std::bad_alloc();
                }
            }
        } catch (...) {
            value_destroy(&result);
            throw;
        }
        return result;
    }

    const Object& items = std::get<Object>(value.storage);
    ::Value result = value_object();
    try {
        for (const auto& item : items) {
            if (item.first.find('\0') != std::string::npos)
                throw Error(ErrorCode::type, "Object keys cannot contain NUL");
            ::Value child = to_c_value(item.second);
            if (!object_set(&result.data.object, item.first.c_str(), child)) {
                value_destroy(&child);
                throw std::bad_alloc();
            }
        }
    } catch (...) {
        value_destroy(&result);
        throw;
    }
    return result;
}

Object document_values(SDDDocument& document) {
    Value root = from_c_value(document.values);
    if (const auto* values = std::get_if<Object>(&root.storage))
        return *values;
    throw Error(ErrorCode::type, "SDD root data must be an object");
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

    SDDDocument document{};
    SDDError error{};
    if (!sdd_loads(source.c_str(), &document, &error))
        throw_error(error);

    try {
        Object values = document_values(document);
        sdd_document_destroy(&document);
        return values;
    } catch (...) {
        sdd_document_destroy(&document);
        throw;
    }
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
    ::Value root = value_object();
    try {
        for (const auto& item : data) {
            if (item.first.find('\0') != std::string::npos)
                throw Error(ErrorCode::type, "Object keys cannot contain NUL");
            ::Value child = to_c_value(item.second);
            if (!object_set(&root.data.object, item.first.c_str(), child)) {
                value_destroy(&child);
                throw std::bad_alloc();
            }
        }

        char* output = nullptr;
        SDDError error{};
        if (!sdd_dumps(&root, &output, &error))
            throw_error(error);

        std::unique_ptr<char, decltype(&std::free)> output_guard(
            output,
            &std::free
        );
        std::string result(output);
        value_destroy(&root);
        return result;
    } catch (...) {
        value_destroy(&root);
        throw;
    }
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
