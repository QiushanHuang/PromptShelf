#!/usr/bin/env python3
"""Check actual compiler inputs without constraining Xcode to an upstream CI image."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
derived = root / (sys.argv[1] if len(sys.argv) > 1 else 'build/integration')
for target in ['Promptly', 'PromptlyTests', 'PromptlyUITests']:
    lists = list(derived.glob(f'Build/Intermediates.noindex/Promptly.build/*/{target}.build/Objects-normal/arm64/{target}.SwiftFileList'))
    if not lists:
        raise SystemExit(f'No compiled source list: {target}')
    actual = {Path(line.strip().strip('"')).resolve() for line in lists[0].read_text().splitlines()}
    expected = {p.resolve() for p in (root / target).rglob('*.swift')}
    missing = expected - actual
    if missing:
        raise SystemExit(f'Missing compiler inputs for {target}: {sorted(map(str, missing))}')
    print(f'{target}: all {len(expected)} source files present in compiler inputs')
