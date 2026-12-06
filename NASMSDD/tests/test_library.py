import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
TOOLS_AVAILABLE = shutil.which("nasm") and shutil.which("ld")


@unittest.skipUnless(TOOLS_AVAILABLE, "NASM and ld are required")
class NASMLibraryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.directory = Path(cls.temp.name)
        obj = cls.directory / "library_harness.o"
        cls.executable = cls.directory / "library_harness"
        subprocess.run(
            [
                "nasm", "-f", "elf64", "-I", "NASMSDD/",
                "NASMSDD/tests/library_harness.asm", "-o", str(obj),
            ],
            check=True,
            cwd=ROOT,
        )
        subprocess.run(
            ["ld", str(obj), "-o", str(cls.executable)],
            check=True,
            cwd=ROOT,
        )

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def test_reads_tree_and_serializes_sdd(self):
        source = (
            b'SDD 1.0\n'
            b'title is string "hello\\nworld"\n'
            b'count is integer -42\n'
            b'ratio is decimal 1.250\n'
            b'enabled is boolean true\n'
            b'empty is null\n'
            b'escaped is string "quote: \\" slash: \\\\ tab: \\t"\n'
            b'limits is array\n'
            b'    integer -9223372036854775808\n'
            b'    integer 9223372036854775807\n'
            b'end\n'
            b'\xc3\xa9 is string "\xc3\xa9"\n'
            b'child contains\n'
            b'    key is string "value"\n'
            b'end\n'
            b'items is array\n'
            b'    integer 1\n'
            b'    array\n'
            b'        null\n'
            b'    end\n'
            b'    contains\n'
            b'        active is boolean false\n'
            b'    end\n'
            b'end\n'
        )
        input_path = self.directory / "input.SDD"
        output_path = self.directory / "output.sdd"
        input_path.write_bytes(source)
        result = subprocess.run(
            [str(self.executable), str(input_path), str(output_path)],
            capture_output=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(output_path.read_bytes(), source)

    def test_rejects_malformed_and_duplicate_documents(self):
        cases = [
            b"SDD 2.0\n",
            b"SDD 1.0\nx is string \"bad\\q\"\n",
            b'SDD 1.0\nx is string "bad\n"\n',
            b'SDD 1.0\nx is string "unterminated\n',
            b"SDD 1.0\nx is integer 9223372036854775808\n",
            b"SDD 1.0\nx is integer -9223372036854775809\n",
            b"SDD 1.0\nx is decimal 1.\n",
            b"SDD 1.0\nx is boolean 1\n",
            b"SDD 1.0\nx is null\nx is null\n",
            b"SDD 1.0\nx is array\ninteger 1 integer 2 end\n",
            b"SDD 1.0\nx contains\n",
            b"SDD 1.0\nend\n",
            b"\xef\xbb\xbfSDD 1.0\n",
            b"SDD 1.0\nx is null\x00\n",
        ]
        cases.append(
            ("SDD 1.0\nroot contains\n" + "nested contains\n" * 520
             + "end\n" * 521).encode()
        )
        for source in cases:
            with self.subTest(source=source):
                input_path = self.directory / "invalid.sdd"
                output_path = self.directory / "invalid-output.sdd"
                input_path.write_bytes(source)
                result = subprocess.run(
                    [str(self.executable), str(input_path), str(output_path)],
                    capture_output=True,
                )
                self.assertEqual(result.returncode, 21)
                self.assertFalse(output_path.exists())

    def test_rejects_non_sdd_file_extensions(self):
        input_path = self.directory / "input.txt"
        input_path.write_text("SDD 1.0\n")
        result = subprocess.run(
            [str(self.executable), str(input_path), str(self.directory / "out.sdd")],
            capture_output=True,
        )
        self.assertEqual(result.returncode, 21)


if __name__ == "__main__":
    unittest.main()
