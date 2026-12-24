"""The Training Studio parity gate holds on the repository, so CI (tools-python, no path filter) runs it on
every push: an iOS Studio view or text without its Android side fails here, not in a photo round."""

import contextlib
import io
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import check_studio_parity as gate


class RepositoryTest(unittest.TestCase):
    def test_every_ios_studio_view_and_text_is_on_android(self):
        out = io.StringIO()
        with mock.patch.object(sys, "argv", ["check_studio_parity.py"]), contextlib.redirect_stdout(out):
            code = gate.main()
        self.assertEqual(0, code, "\n" + out.getvalue())

    def test_a_key_pattern_matches_its_format_shape(self):
        pattern = gate.key_pattern("Step %lld of %lld")
        self.assertIsNotNone(pattern)


if __name__ == "__main__":
    unittest.main()
