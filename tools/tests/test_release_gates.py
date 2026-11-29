# SPDX-License-Identifier: MIT
"""Exercise publication and result gates against malformed synthetic fixtures."""
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import check_junit
import check_license
import check_logs


class LicenseGateTests(unittest.TestCase):
    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory()
        self.addCleanup(self.scratch.cleanup)
        self.root = Path(self.scratch.name)
        self.write('LICENSE', 'MIT License\nSynthetic contributors\n')
        self.write('addons/radio_fx/LICENSE', 'MIT License\nSynthetic contributors\n')
        self.write('addons/radio_fx/core/example.gd', '# SPDX-License-Identifier: MIT\nextends Node\n')
        self.write(check_license.AUDIT, '')
        self.write(check_license.MANIFEST, '{}')
        entries = {name: {'license': 'MIT'} for name in check_license.files(self.root)}
        self.write(check_license.MANIFEST, json.dumps({'files': entries}))
        with redirect_stdout(io.StringIO()):
            check_license.check(self.root, write=True)

    def write(self, name, text):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)

    def reject(self, pattern):
        with self.assertRaisesRegex(ValueError, pattern):
            check_license.check(self.root)

    def test_complete_original_inventory_passes(self):
        with redirect_stdout(io.StringIO()):
            self.assertEqual(check_license.check(self.root), 5)

    def test_unaudited_file_is_rejected(self):
        self.write('unknown.gd', '# SPDX-License-Identifier: MIT\n')
        self.reject('unaudited=.*unknown.gd')

    def test_missing_file_is_rejected(self):
        (self.root / 'addons/radio_fx/core/example.gd').unlink()
        self.reject('missing=.*example.gd')

    def test_license_notice_changes_are_rejected(self):
        self.write('addons/radio_fx/LICENSE', 'Other licence\n')
        self.reject('licences differ')

    def test_both_imported_notices_cannot_be_silently_rewritten(self):
        import hashlib
        data = json.loads((self.root / check_license.MANIFEST).read_text())
        for name in ['LICENSE', 'addons/radio_fx/LICENSE']:
            data['files'][name].update(source_path='addons/radio_fx/LICENSE',
                source_sha256=hashlib.sha256((self.root / name).read_bytes()).hexdigest())
            self.write(name, 'MIT License\nChanged fixture notice\n')
        self.write(check_license.MANIFEST, json.dumps(data))
        self.reject('Preserved MIT notice changed')

    def test_missing_spdx_header_is_rejected(self):
        self.write('addons/radio_fx/core/example.gd', 'extends Node\n')
        self.reject('SPDX')

    def test_stale_audit_table_is_rejected(self):
        self.write(check_license.AUDIT, 'Stale table\n')
        self.reject('table is stale')

    def test_game_text_case_and_separator_variants_are_rejected(self):
        for banned in ['DEAD' + ' AIR', 'dead' + '_air', 'dead' + '-air', 'Cold' + 'water', 'Co' + 'dy']:
            self.write('addons/radio_fx/core/example.gd', '# SPDX-License-Identifier: MIT\n# ' + banned)
            self.reject('Host-specific')

    def test_binary_asset_is_rejected(self):
        (self.root / 'addons/radio_fx/core/example.gd').write_bytes(b'\xff')
        self.reject('binary asset')

    def test_symlink_is_rejected(self):
        (self.root / 'linked').symlink_to(self.root / 'LICENSE')
        self.reject('symlink')

    def test_generated_and_fetched_dependencies_are_excluded(self):
        for name in ['.godot/cache', 'artifacts/run.log', 'addons/gut/third-party.gd', 'tools/downloads/tool.zip']:
            self.write(name, 'Generated fixture')
        with redirect_stdout(io.StringIO()):
            self.assertEqual(check_license.check(self.root), 5)

    def test_imported_file_requires_source_hash(self):
        data = json.loads((self.root / check_license.MANIFEST).read_text())
        data['files']['LICENSE']['source_path'] = 'LICENSE'
        self.write(check_license.MANIFEST, json.dumps(data))
        self.reject('source hash')

    def test_unreviewed_license_is_rejected(self):
        data = json.loads((self.root / check_license.MANIFEST).read_text())
        data['files']['LICENSE']['license'] = 'Unknown'
        self.write(check_license.MANIFEST, json.dumps(data))
        self.reject('Unreviewed licence')


class ResultGateTests(unittest.TestCase):
    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory()
        self.addCleanup(self.scratch.cleanup)
        self.path = Path(self.scratch.name) / 'report'

    def test_green_junit_is_accepted(self):
        self.path.write_text('<testsuites tests="2" failures="0"><testsuite><testcase name="a"/><testcase name="b"/></testsuite></testsuites>')
        with redirect_stdout(io.StringIO()):
            self.assertEqual(check_junit.check(self.path), 2)

    def test_empty_junit_is_rejected(self):
        self.path.write_text('<testsuites tests="0"/>')
        with self.assertRaises(ValueError):
            check_junit.check(self.path)

    def test_failed_error_and_skipped_junit_are_rejected(self):
        for tag in ['failure', 'error', 'skipped']:
            self.path.write_text(f'<testsuite><testcase><{tag}/></testcase></testsuite>')
            with self.assertRaises(ValueError):
                check_junit.check(self.path)

    def test_report_totals_cannot_hide_failure(self):
        self.path.write_text('<testsuites failures="1"><testsuite><testcase/></testsuite></testsuites>')
        with self.assertRaises(ValueError):
            check_junit.check(self.path)

    def test_incomplete_xml_and_suite_discovery_are_rejected(self):
        self.path.write_text('<testsuites tests="2"><testsuite><testcase/></testsuite></testsuites>')
        with self.assertRaises(ValueError):
            check_junit.check(self.path)
        self.path.write_text('<testsuite tests="1"><testcase/></testsuite>')
        with self.assertRaises(ValueError):
            check_junit.check(self.path, minimum_tests=77)

    def test_clean_log_requires_success_marker(self):
        self.path.write_text('Ordinary output\nPASS\n')
        with redirect_stdout(io.StringIO()):
            check_logs.check([self.path], 'PASS')
        with self.assertRaises(ValueError):
            check_logs.check([self.path], 'MISSING')

    def test_engine_errors_and_leaks_fail_even_with_success_marker(self):
        for bad in check_logs.BAD:
            self.path.write_text('PASS\n' + bad)
            with self.assertRaises(ValueError):
                check_logs.check([self.path], 'PASS')

# Packaging uses the same reviewed inventory, rather than trusting ignore rules.
class PackagingTests(unittest.TestCase):
    setUp = LicenseGateTests.setUp
    write = LicenseGateTests.write
    def test_source_archive_is_deterministic_and_excludes_generated_files(self):
        import package_release
        import tarfile
        self.write('artifacts/run.log', 'Generated output')
        first = self.root / 'artifacts/first.tar.gz'
        second = self.root / 'artifacts/second.tar.gz'
        with redirect_stdout(io.StringIO()):
            digest = package_release.package(self.root, first, '0.1.0')
            self.assertEqual(digest, package_release.package(self.root, second, '0.1.0'))
        with tarfile.open(first) as archive:
            members = archive.getmembers()
            self.assertEqual(len(members), 5)
            self.assertTrue(all(item.name.startswith('godot-radio-fx-0.1.0/') for item in members))
            self.assertTrue(all(item.uid == 0 and item.gid == 0 and item.mtime == 0 for item in members))
            self.assertFalse(any('artifacts' in item.name for item in members))

    def test_archive_version_cannot_escape_prefix(self):
        import package_release
        with self.assertRaises(ValueError):
            package_release.package(self.root, self.root / 'artifacts/invalid.tar.gz', '../escape')

    def test_addon_zip_is_deterministic_and_installs_only_the_addon(self):
        import package_release
        import zipfile
        self.write('artifacts/run.log', 'Generated output')
        test_path = 'addons/radio_fx/tests/test_example.gd'
        self.write(test_path, '# SPDX-License-Identifier: MIT\nextends GutTest\n')
        manifest = json.loads((self.root / check_license.MANIFEST).read_text())
        manifest['files'][test_path] = {'license': 'MIT'}
        self.write(check_license.MANIFEST, json.dumps(manifest))
        with redirect_stdout(io.StringIO()):
            check_license.check(self.root, write=True)
        first = self.root / 'artifacts/first.zip'
        second = self.root / 'artifacts/second.zip'
        with redirect_stdout(io.StringIO()):
            digest = package_release.package_addon(self.root, first, '0.1.0')
            self.assertEqual(digest, package_release.package_addon(self.root, second, '0.1.0'))
        with zipfile.ZipFile(first) as archive:
            self.assertEqual(set(archive.namelist()),
                             {'addons/radio_fx/LICENSE', 'addons/radio_fx/core/example.gd'})
            self.assertTrue(all(item.date_time == (1980, 1, 1, 0, 0, 0) for item in archive.infolist()))
            self.assertTrue(all(item.create_system == 3 for item in archive.infolist()))
            self.assertEqual(archive.read('addons/radio_fx/LICENSE'), (self.root / 'LICENSE').read_bytes())

    def test_packages_cannot_overwrite_a_reviewed_source_file(self):
        import package_release
        for packager in [package_release.package, package_release.package_addon]:
            with self.subTest(packager=packager.__name__), redirect_stdout(io.StringIO()):
                with self.assertRaisesRegex(ValueError, 'overwrite a source file'):
                    packager(self.root, self.root / 'LICENSE', '0.1.0')

    def test_addon_archive_rejects_path_escape_version(self):
        import package_release
        with self.assertRaises(ValueError):
            package_release.package_addon(self.root, self.root / 'artifacts/invalid.zip', '../escape')


class ConsumerStagingTests(unittest.TestCase):
    def setUp(self):
        # The container deliberately sets TMPDIR under the project; staging
        # must use a separate root to exercise successful copies safely.
        self.scratch = tempfile.TemporaryDirectory(dir="/tmp")
        self.addCleanup(self.scratch.cleanup)
        self.root = Path(self.scratch.name)
        self.source = self.root / 'source'
        self.source.mkdir()
        (self.source / 'project.godot').write_text('config_version=5\n')

    def test_staged_runtime_link_resolves_to_vendored_source(self):
        import stage_consumer
        destination = self.root / 'copy'
        with redirect_stdout(io.StringIO()):
            stage_consumer.stage(self.source, destination, check_license.ROOT)
        runtime = destination / 'addons/radio_fx'
        self.assertTrue(runtime.is_symlink())
        self.assertTrue(runtime.is_dir())
        self.assertEqual(runtime.resolve(), destination / 'vendor/godot-radio-fx/addons/radio_fx')
        self.assertTrue((runtime / 'core/radio_receiver.gd').is_file())
        self.assertTrue((destination / 'vendor/.gdignore').is_file())
        self.assertEqual((self.source / 'project.godot').read_text(), 'config_version=5\n')

    def test_existing_destination_is_never_overwritten(self):
        import stage_consumer
        destination = self.root / 'existing'
        destination.mkdir()
        marker = destination / 'marker'
        marker.write_text('synthetic fixture')
        with self.assertRaisesRegex(ValueError, 'must not exist'):
            stage_consumer.stage(self.source, destination, check_license.ROOT)
        self.assertEqual(marker.read_text(), 'synthetic fixture')

    def test_source_and_addon_destination_overlap_is_rejected(self):
        import stage_consumer
        for destination in [self.source / 'nested', check_license.ROOT / 'nested-consumer']:
            with self.assertRaisesRegex(ValueError, 'must not overlap'):
                stage_consumer.stage(self.source, destination, check_license.ROOT)

    def test_source_links_are_never_followed(self):
        import stage_consumer
        (self.source / 'link').symlink_to(self.root / 'nonexistent')
        destination = self.root / 'copy'
        with redirect_stdout(io.StringIO()):
            with self.assertRaisesRegex(ValueError, 'contains a symlink'):
                stage_consumer.stage(self.source, destination, check_license.ROOT)
        self.assertFalse(destination.exists())


if __name__ == '__main__':
    unittest.main()
