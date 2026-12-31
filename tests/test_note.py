"""Checks the format of one-time notes (device/basalt/note) without Android.

The expected values were read back with the original code of Cryptgeon: version 2.9.3 with its
library occulto 2, version 3 with packages/shared of v3.0.0-rc.4.
"""

import hashlib
import pathlib
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
TEXTS = {
    'short': 'x',
    'special': 'Grüße 🔥 "Zitat" \\ \n zweite Zeile',
    'long': 'äb' * 90000,
}
EXPECTED = {
    'short': 'f7c987e8bf834c200969937107828faf218d5b5d1d6594f0d92fc45fddab4299',
    'special': 'f6505513b932040a7281613926e857dacbdc70a6595f7db13d719ddcd2faf84d',
    'long': '73b24d30930b4adde542475ffb6dfc838e2a207a433c64f4e26de75a9ef1281f',
}


class NoteFormat(unittest.TestCase):
    def test_same_as_cryptgeon(self):
        with tempfile.TemporaryDirectory() as directory:
            directory = pathlib.Path(directory)
            subprocess.run([
                'javac', '-encoding', 'UTF-8', '-d', directory,
                ROOT / 'device/basalt/note/src/basalt/note/Cryptgeon.java',
                ROOT / 'tests/note/basalt/note/CryptgeonTest.java',
            ], check=True)
            for name, text in TEXTS.items():
                (directory / name).write_text(text, encoding='utf-8')
            output = subprocess.run(
                ['java', '-cp', directory, 'basalt.note.CryptgeonTest',
                 *(directory / name for name in TEXTS)],
                check=True, stdout=subprocess.PIPE, text=True).stdout
        lines = output.splitlines()
        self.assertEqual(len(lines), len(TEXTS))
        for name, line in zip(TEXTS, lines):
            with self.subTest(name):
                self.assertEqual(hashlib.sha256(line.encode()).hexdigest(), EXPECTED[name])


if __name__ == '__main__':
    unittest.main()
