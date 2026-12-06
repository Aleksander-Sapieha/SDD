import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

import PYSDD


ROOT = Path(__file__).resolve().parent
TOOLS_AVAILABLE = shutil.which("nasm") and shutil.which("gcc")


@unittest.skipUnless(TOOLS_AVAILABLE, "NASM and GCC are required")
class NasMIntegrationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        temp = Path(cls.temp.name)
        assembly = temp / "sdd.o"
        cls.executable = temp / "sdd-nasm"
        subprocess.run(
            ["nasm", "-f", "elf64", str(ROOT / "NASMSDD/sdd.asm"),
             "-o", str(assembly)],
            check=True,
            cwd=ROOT,
        )
        subprocess.run(
            [
                "gcc", "-std=c99", "-I", str(ROOT / "CSDD"),
                str(ROOT / "CSDD/sdd.c"),
                str(ROOT / "CSDD/sdd_lexer.c"),
                str(ROOT / "CSDD/sdd_parser.c"),
                str(assembly), "-o", str(cls.executable),
            ],
            check=True,
            cwd=ROOT,
        )

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def test_round_trip_and_errors(self):
        source = (
            "SDD 1.0\n"
            "name is string \"Source\"\n"
            "items is array\n"
            "    integer 1\n"
            "    contains\n"
            "        active is boolean true\n"
            "    end\n"
            "end\n"
        )
        with tempfile.TemporaryDirectory() as directory:
            valid = Path(directory) / "valid.sdd"
            invalid = Path(directory) / "invalid.sdd"
            valid.write_text(source, encoding="utf-8")
            invalid.write_text("SDD 2.0\n", encoding="utf-8")

            result = subprocess.run(
                [str(self.executable), str(valid)],
                check=True,
                capture_output=True,
                text=True,
            )
            self.assertEqual(
                PYSDD.loads(result.stdout)["values"],
                {"name": "Source", "items": [1, {"active": True}]},
            )
            self.assertEqual(result.stderr, "")

            result = subprocess.run(
                [str(self.executable), str(invalid)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(result.returncode, 1)
            self.assertIn("Unsupported SDD version", result.stderr)

            result = subprocess.run(
                [str(self.executable)],
                capture_output=True,
                text=True,
            )
            self.assertEqual(result.returncode, 2)
            self.assertIn("Usage:", result.stderr)


if __name__ == "__main__":
    unittest.main()
