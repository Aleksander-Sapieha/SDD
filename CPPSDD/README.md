# CPPSDD

CPPSDD is the C++17 interface for SDD. It uses the parser and serializer in
`CSDD`, so it reads and writes the same SDD 1.0 syntax.

## Build

Compile the C sources as C, then link them with the C++ wrapper:

```sh
gcc -std=c99 -I CSDD -c CSDD/sdd.c CSDD/sdd_lexer.c CSDD/sdd_parser.c
g++ -std=c++17 -I CPPSDD -c CPPSDD/sdd.cpp -o cpp_sdd.o
g++ -std=c++17 -I CPPSDD app.cpp sdd.o sdd_lexer.o sdd_parser.o cpp_sdd.o -o app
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

    std::cout << std::get<std::string>(
        sdd::load("output.sdd").at("name").storage
    );
}
```

`sdd::Value` supports `nullptr`, `bool`, `std::int64_t`, `sdd::Decimal`,
`std::string`, `sdd::Array`, and `sdd::Object`. Decimal values retain their
text representation. `load`, `loads`, `dump`, and `dumps` throw `sdd::Error`
on failure; `Error::code()` provides the error category.

## Test

From the repository root, build and run the focused integration test:

```sh
gcc -std=c99 -I CSDD -c CSDD/sdd.c CSDD/sdd_lexer.c CSDD/sdd_parser.c
g++ -std=c++17 -I CPPSDD CPPSDD/sdd.cpp CPPSDD/tests/test_cpp.cpp \
    sdd.o sdd_lexer.o sdd_parser.o -o cpp_sdd_test
./cpp_sdd_test
```
