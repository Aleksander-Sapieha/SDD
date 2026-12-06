import shutil
import subprocess
import tempfile
import unittest
from decimal import Decimal
from pathlib import Path

import PYSDD


ROOT = Path(__file__).resolve().parent
TOOLS_AVAILABLE = shutil.which("nasm") and shutil.which("gcc")


@unittest.skipUnless(TOOLS_AVAILABLE, "NASM and GCC are required")
class NasMIntegrationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.directory = Path(cls.temp.name)
        assembly = cls.directory / "sdd.o"
        cls.assembly = assembly
        cls.executable = cls.directory / "sdd-nasm"
        subprocess.run(
            ["nasm", "-f", "elf64", "-I", "NASMSDD/", "NASMSDD/sdd.asm",
             "-o", str(assembly)], check=True, cwd=ROOT,
        )
        subprocess.run(["gcc", str(assembly), "-o", str(cls.executable)],
                       check=True, cwd=ROOT)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def run_source(self, source, name="input.sdd"):
        path = self.directory / name
        path.write_bytes(source if isinstance(source, bytes) else source.encode())
        return subprocess.run([str(self.executable), str(path)],
                              capture_output=True, text=True)

    def assert_invalid(self, source, diagnostic):
        result = self.run_source(source)
        self.assertEqual(result.returncode, 1, (source, result.stderr))
        self.assertEqual(result.stdout, "")
        self.assertIn(diagnostic, result.stderr)

    def test_round_trip_all_types_and_canonical_output(self):
        source = (
            '# comment\r\nSDD 1.0\r\n'
            'name is string "hello\\n\\t\\\\\\\"world" # comment\r\n'
            'number is integer -00042\r\n'
            'amount is decimal -001.2300\r\n'
            'yes is boolean true\r\nno is boolean false\r\n'
            'empty is null\r\n'
            'child contains\r\n    name is string "local"\r\nend\r\n'
            'items is array\r\n integer 1\r\n array\r\n null\r\n end\r\n'
            ' contains\r\n active is boolean true\r\n end\r\nend\r\n'
        )
        result = self.run_source(source, "upper.SDD")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stderr, "")
        self.assertEqual(result.stdout, (
            'SDD 1.0\nname is string "hello\\n\\t\\\\\\\"world"\n'
            'number is integer -42\namount is decimal -001.2300\n'
            'yes is boolean true\nno is boolean false\nempty is null\n'
            'child contains\n    name is string "local"\nend\n'
            'items is array\n        integer 1\n        array\n'
            '                null\n    end\n        contains\n'
            '        active is boolean true\n    end\nend\n'
        ))
        self.assertEqual(PYSDD.loads(result.stdout)["values"], {
            "name": 'hello\n\t\\"world', "number": -42,
            "amount": Decimal("-001.2300"), "yes": True, "no": False,
            "empty": None, "child": {"name": "local"},
            "items": [1, [None], {"active": True}],
        })
        again = self.run_source(result.stdout)
        self.assertEqual(again.stdout, result.stdout)
        self.assertEqual(again.returncode, 0, again.stderr)

    def test_empty_and_compact_forms(self):
        for source, expected in (
            ("SDD 1.0", "SDD 1.0\n"),
            ("\nSDD 1.0 a contains end b is array end",
             "SDD 1.0\na contains\nend\nb is array\nend\n"),
            ("SDD 1.0\nx\n is integer 000\ny is string \"a\tb\"",
             'SDD 1.0\nx is integer 0\ny is string "a\\tb"\n'),
            ("SDD 1.0 a is integer -9223372036854775808 "
             "b is integer 9223372036854775807",
             "SDD 1.0\na is integer -9223372036854775808\n"
             "b is integer 9223372036854775807\n"),
        ):
            with self.subTest(source=source):
                result = self.run_source(source)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout, expected)
                self.assertEqual(result.stderr, "")

    def test_duplicate_keys_are_scoped_to_each_object(self):
        valid = "SDD 1.0\na is null\nb contains a is null end\n"
        self.assertEqual(self.run_source(valid).returncode, 0)
        for source in (
            "SDD 1.0\na is null\na is null\n",
            "SDD 1.0\na contains x is null x is null end\n",
            "SDD 1.0\na is array contains x is null x is null end end\n",
        ):
            with self.subTest(source=source):
                self.assert_invalid(source, "Duplicate key:")

    def test_errors_never_write_partial_output(self):
        cases = (
            ("SDD 2.0\n", "Unsupported SDD version"),
            ("SDD 1\n", "Expected DECIMAL"),
            ("SDD 1.0\na is integer 9223372036854775808", "Invalid integer"),
            ("SDD 1.0\na is integer -", "Invalid integer"),
            ("SDD 1.0\na is decimal 1.", "Invalid decimal"),
            ("SDD 1.0\na is boolean 1", "Expected BOOLEAN"),
            ("SDD 1.0\na is", "Unknown or unsupported type"),
            ("SDD 1.0\na is type", "Unknown or unsupported type"),
            ("SDD 1.0\na contains", "Expected 'end'"),
            ("SDD 1.0\na is array\ninteger 1", "new line or 'end'"),
            ("SDD 1.0\na is array", "Expected 'end' to close array"),
            ("SDD 1.0\na is array integer 1 integer 2 end", "new line or 'end'"),
            ("SDD 1.0\nend", "Unexpected 'end'"),
            ("SDD 1.0\na is string \"bad\\q\"", "Invalid escape"),
            ("SDD 1.0\na is string \"bad\n\"", "Multiline strings"),
            ("SDD 1.0\na is string \"bad", "Unterminated string"),
            ("SDD 1.0\na is string \"bad\\", "Unterminated escape"),
            ("SDD 1.0\na is null\n@", "Unexpected character"),
            (b"\xef\xbb\xbfSDD 1.0", "UTF-8 BOM"),
        )
        for source, diagnostic in cases:
            with self.subTest(source=source):
                self.assert_invalid(source, diagnostic)

    def test_nesting_limit_is_handled(self):
        source = "SDD 1.0\na contains\n" + "x contains\n" * 520 + "end\n" * 521
        self.assert_invalid(source, "Nesting limit exceeded")
        source = "SDD 1.0\na is array\n" + "array\n" * 520 + "end\n" * 521
        self.assert_invalid(source, "Nesting limit exceeded")

    def test_embedded_nul_is_rejected(self):
        for source in (
            b"SDD 1.0\nsafe is null\n\x00@",
            b"\x00SDD 1.0",
            b"SDD 1.0\nsafe is null\x00",
            b'SDD 1.0\ntext is string "a\x00b"\n',
            b"SDD 1.0\n# comment \x00hidden\n",
        ):
            with self.subTest(source=source):
                self.assert_invalid(source, "Embedded NUL byte")

    def test_invalid_deep_array_is_validated_before_output_allocation(self):
        # Refuse the output stream: invalid input must still reach its syntax
        # diagnostic, while valid input proves that the wrapper is active.
        wrapper_source = self.directory / "no-stream.asm"
        wrapper_object = self.directory / "no-stream.o"
        executable = self.directory / "no-stream-sdd"
        wrapper_source.write_text(
            "bits 64\n"
            "global __wrap_open_memstream\n"
            "section .text\n"
            "__wrap_open_memstream:\n"
            "    xor eax, eax\n"
            "    ret\n"
            "section .note.GNU-stack noalloc noexec nowrite progbits\n"
        )
        subprocess.run(["nasm", "-f", "elf64", str(wrapper_source),
                        "-o", str(wrapper_object)], check=True)
        subprocess.run(["gcc", str(self.assembly), str(wrapper_object),
                        "-Wl,--wrap=open_memstream", "-o", str(executable)],
                       check=True)
        path = self.directory / "large-invalid.sdd"
        path.write_text("SDD 1.0\nx is array\n" + "array\n" * 400 +
                        "null\n" * 20000)
        for binary in (self.executable, executable):
            with self.subTest(binary=binary):
                result = subprocess.run([str(binary), str(path)],
                                        capture_output=True, text=True, timeout=10)
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stdout, "")
                self.assertIn("Expected 'end' to close array", result.stderr)

        path.write_text("SDD 1.0\nx is null\n")
        result = subprocess.run([str(executable), str(path)], capture_output=True,
                                text=True, timeout=10)
        self.assertEqual(result.returncode, 1)
        self.assertEqual(result.stdout, "")
        self.assertIn("Out of memory", result.stderr)

    def test_large_input_and_string_escaping(self):
        long_text = "é" * 8192
        source = ("SDD 1.0\ntext is string \"" + long_text + "\"\n" +
                  "".join(f"key_{i} is integer {i:04d}\n" for i in range(300)))
        result = self.run_source(source)
        self.assertEqual(result.returncode, 0, result.stderr)
        values = PYSDD.loads(result.stdout)["values"]
        self.assertEqual(values["text"], long_text)
        self.assertEqual(values["key_299"], 299)
        self.assertEqual(len(values), 301)

    def test_cli_and_file_errors(self):
        for args in ([], ["one", "two"]):
            result = subprocess.run([str(self.executable), *args],
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout, "")
            self.assertIn("Usage:", result.stderr)
        for name, message in (("missing.txt", ".sdd file extension"),
                              ("missing.sdd", "Could not open file")):
            result = subprocess.run([str(self.executable), str(self.directory / name)],
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)
            self.assertEqual(result.stdout, "")
            self.assertIn(message, result.stderr)


if __name__ == "__main__":
    unittest.main()
