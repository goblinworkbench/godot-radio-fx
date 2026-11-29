# SPDX-License-Identifier: MIT
"""Validate the offline draft against the release files."""
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_metadata


class MetadataTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.data = json.loads((check_metadata.ROOT / 'asset-store.json').read_text())
        for name in ['README.md', 'addons/radio_fx/README.md', 'CHANGELOG.md',
                     'project.godot']:
            target = self.root / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes((check_metadata.ROOT / name).read_bytes())

    def check(self):
        (self.root / 'asset-store.json').write_text(json.dumps(self.data))
        with redirect_stdout(io.StringIO()):
            return check_metadata.check(self.root)

    def test_current_listing_is_valid(self):
        self.assertEqual(self.check()['author'], 'Goblin Workbench')

    def test_ai_disclosure_is_required(self):
        self.data['ai_usage_disclosure'] = ' '
        with self.assertRaisesRegex(ValueError, 'ai_usage_disclosure'):
            self.check()

    def test_only_crew_authorship_is_accepted(self):
        self.data['author'] = 'Synthetic fixture author'
        with self.assertRaisesRegex(ValueError, 'author'):
            self.check()

    def test_versions_must_match_project_docs_and_changelog(self):
        for name in ['README.md', 'addons/radio_fx/README.md', 'CHANGELOG.md', 'project.godot']:
            with self.subTest(name=name):
                path = self.root / name
                original = path.read_text()
                path.write_text('Synthetic file with no version')
                with self.assertRaises(ValueError):
                    self.check()
                path.write_text(original)

    def test_invalid_semantic_versions_are_rejected(self):
        for version in ['../escape', 'latest', '0.1', None]:
            self.data['version'] = version
            with self.subTest(version=version), self.assertRaisesRegex(ValueError, 'semantic version'):
                self.check()


if __name__ == '__main__':
    unittest.main()
