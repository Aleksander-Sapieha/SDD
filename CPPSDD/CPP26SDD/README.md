# CPP26SDD

CPP26SDD is a standalone C++26 implementation of the SDD 1.0 parser and
serializer. It does not depend on CSDD.

## Build

Compile and link the C++ source directly:

```sh
g++ -std=c++26 -I CPP26SDD app.cpp CPP26SDD/sdd.cpp -o app
```

## Usage

```cpp
#include "sdd.hpp"

#include <iostream>

int main() {
    sdd::Object data{
        {"name", "Source"},
        {"age", 17},
        {"active", true},
        {"version", sdd::Decimal{"1.5"}}
    };

    const std::string source = sdd::dumps(data);
    const sdd::Object decoded = sdd::loads(source);
    sdd::dump(decoded, "output.sdd");

    std::println(std::get<std::string>(
        sdd::load("output.sdd").at("name").storage
    ));
}
```

`sdd::Value` supports `nullptr`, `bool`, `std::int64_t`, `sdd::Decimal`,
`std::string`, `sdd::Array`, and `sdd::Object`. Decimal values retain their
text representation. `load`, `loads`, `dump`, and `dumps` throw `sdd::Error`
on failure; `Error::code()` provides the error category.

## Test

From the repository root, build and run the focused integration test:

```sh
g++ -std=c++26 -I CPP26SDD CPP26SDD/sdd.cpp CPP26SDD/tests/test_cpp.cpp \
    -o cpp_sdd_test
./cpp_sdd_test
```
