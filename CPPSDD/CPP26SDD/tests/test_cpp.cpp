#include "../sdd.hpp"

#include <cassert>
#include <cstdio>
#include <string>

int main() {
    const std::string source =
        "SDD 1.0\n"
        "name is string \"Source\"\n"
        "escaped is string \"quote: \\\" slash: \\\\ newline: \\n tab: \\t\"\n"
        "version is decimal 1.50\n"
        "empty is null\n"
        "items is array\n"
        "    integer 1\n"
        "    contains\n"
        "        active is boolean true\n"
        "    end\n"
        "end\n";

    const sdd::Object parsed = sdd::loads(source);
    assert(std::get<std::string>(parsed.at("name").storage) == "Source");
    assert(
        std::get<std::string>(parsed.at("escaped").storage) ==
        "quote: \" slash: \\ newline: \n tab: \t"
    );
    assert(std::holds_alternative<std::nullptr_t>(parsed.at("empty").storage));
    assert(std::get<sdd::Decimal>(parsed.at("version").storage).value == "1.50");

    const sdd::Object round_trip = sdd::loads(sdd::dumps(parsed));
    assert(round_trip == parsed);

    const std::string filepath = "cpp_sdd_test_output.SDD";
    sdd::dump(parsed, filepath);
    assert(sdd::load(filepath) == parsed);
    std::remove(filepath.c_str());

    try {
        sdd::loads("SDD 2.0\n");
        assert(false);
    } catch (const sdd::Error& error) {
        assert(error.code() == sdd::ErrorCode::version);
    }

    try {
        sdd::loads("SDD 1.0\nvalue is integer 1\nvalue is integer 2\n");
        assert(false);
    } catch (const sdd::Error& error) {
        assert(error.code() == sdd::ErrorCode::duplicate_key);
    }

    try {
        sdd::dump(parsed, "cpp_sdd_test_output.txt");
        assert(false);
    } catch (const sdd::Error& error) {
        assert(error.code() == sdd::ErrorCode::file);
    }

    try {
        sdd::loads(std::string("SDD 1.0\n\0ignored", 15));
        assert(false);
    } catch (const sdd::Error& error) {
        assert(error.code() == sdd::ErrorCode::syntax);
    }

    try {
        sdd::loads(std::string("\xef\xbb\xbfSDD 1.0\n"));
        assert(false);
    } catch (const sdd::Error& error) {
        assert(error.code() == sdd::ErrorCode::syntax);
    }

    try {
        sdd::dumps({{"value", std::string("a\0b", 3)}});
        assert(false);
    } catch (const sdd::Error& error) {
        assert(error.code() == sdd::ErrorCode::type);
    }

    try {
        sdd::dumps({{"nested", sdd::Object{{std::string("key\0", 4), 1}}}});
        assert(false);
    } catch (const sdd::Error& error) {
        assert(error.code() == sdd::ErrorCode::type);
    }
}
