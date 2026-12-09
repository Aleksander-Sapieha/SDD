#ifndef __cplusplus
#error "This file requires C++"
#endif

#pragma once

#include <cstddef>
#include <cstdint>
#include <map>
#include <stdexcept>
#include <string>
#include <variant>
#include <vector>

namespace sdd {

struct Decimal {
    std::string value;

    bool operator==(const Decimal& other) const;
};

struct Value {
    using Array = std::vector<Value>;
    using Object = std::map<std::string, Value>;
    using Storage = std::variant<
        std::nullptr_t,
        bool,
        std::int64_t,
        Decimal,
        std::string,
        Array,
        Object
    >;

    Storage storage;

    Value();
    Value(std::nullptr_t);
    Value(bool value);
    Value(int value);
    Value(std::int64_t value);
    Value(Decimal value);
    Value(std::string value);
    Value(const char* value);
    Value(Array value);
    Value(Object value);
    bool operator==(const Value& other) const;
};

using Array = Value::Array;
using Object = Value::Object;

enum class ErrorCode {
    syntax,
    type,
    duplicate_key,
    version,
    memory,
    file
};

class Error : public std::runtime_error {
public:
    Error(ErrorCode code, const std::string& message);
    ErrorCode code() const noexcept;

private:
    ErrorCode code_;
};

Object loads(const std::string& source);
Object load(const std::string& filepath);
std::string dumps(const Object& data);
void dump(const Object& data, const std::string& filepath);

}
