#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Reject failed, empty, skipped or incomplete GUT reports independently of exit code."""
import argparse
from pathlib import Path
import xml.etree.ElementTree as ET


def check(path: Path, minimum_tests: int = 1) -> int:
    root = ET.parse(path).getroot()
    cases = list(root.iter('testcase'))
    failed = [case for case in cases if any(case.find(tag) is not None for tag in ('failure', 'error', 'skipped'))]
    bad_totals = any(int(node.get(key, '0')) for node in root.iter() for key in ('failures', 'errors', 'skipped', 'pending'))
    declared = root.get('tests')
    incomplete = declared is not None and int(declared) != len(cases)
    if root.tag not in {'testsuite', 'testsuites'} or len(cases) < minimum_tests or failed or bad_totals or incomplete:
        raise ValueError(f'GUT report: cases={len(cases)} rejected={len(failed)} bad_totals={bad_totals}')
    print(f'JUNIT_PASS tests={len(cases)} failures=0 errors=0 skipped=0')
    return len(cases)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--minimum-tests', type=int, default=1)
    parser.add_argument('path', type=Path)
    args = parser.parse_args()
    check(args.path, args.minimum_tests)
