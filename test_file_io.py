import os
import tempfile
import unittest
from pathlib import Path

import PYSDD
from PYSDD.errors import SDDFileError


class FileIOTests(unittest.TestCase):
    def test_dump_rejects_extension_without_touching_files(self):
        with tempfile.TemporaryDirectory() as directory:
            existing = Path(directory) / "existing.txt"
            existing.write_text("keep this", encoding="utf-8")
            missing = Path(directory) / "missing.txt"

            for path in (existing, missing):
                with self.subTest(path=path):
                    with self.assertRaises(SDDFileError):
                        PYSDD.dump({"value": 1}, path)

            self.assertEqual(existing.read_text(encoding="utf-8"), "keep this")
            self.assertFalse(missing.exists())

    def test_load_rejects_extension_before_opening_file(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "missing.txt"
            for candidate in (str(path), path, os.fsencode(path)):
                with self.subTest(path=candidate):
                    with self.assertRaises(SDDFileError):
                        PYSDD.load(candidate)

            with self.assertRaises(FileNotFoundError):
                PYSDD.load(Path(directory) / "missing.sdd")

    def test_valid_paths_round_trip(self):
        with tempfile.TemporaryDirectory() as directory:
            for name in ("data.sdd", "data.SDD"):
                path = Path(directory) / name
                for candidate in (str(path), path, os.fsencode(path)):
                    with self.subTest(path=candidate):
                        PYSDD.dump({"value": "hello"}, candidate)
                        self.assertEqual(
                            PYSDD.load(candidate)["values"],
                            {"value": "hello"}
                        )

    def test_failed_serialization_does_not_truncate_valid_file(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "data.sdd"
            path.write_text("keep this", encoding="utf-8")

            with self.assertRaises(TypeError):
                PYSDD.dump({"value": 1.5}, path)

            self.assertEqual(path.read_text(encoding="utf-8"), "keep this")


if __name__ == "__main__":
    unittest.main()
