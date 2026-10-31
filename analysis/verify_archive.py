"""Standard-library archive gate; --write refreshes the inventory only.
Git exports without .git use all source files. Results are reproducible caches.
"""
import argparse
import csv
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / 'SOURCE_SHA256.json'

def read(path):
    return json.loads(path.read_text(encoding='utf-8-sig'))

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def tracked_files():
    # A source tarball has no index; do not accidentally use a parent repository.
    if (ROOT / '.git').exists():
        result = subprocess.run(['git', '-C', str(ROOT), 'ls-files', '-z'], check=True, capture_output=True)
        return [ROOT / p.decode('utf-8') for p in result.stdout.split(b'\0') if p]
    return [p for p in ROOT.rglob('*') if p.is_file() and not any(
        part in {'.git', '__pycache__', '.edge-profile'} for part in p.relative_to(ROOT).parts)]

def source_files():
    return [p for p in tracked_files() if p != MANIFEST and
            p.relative_to(ROOT).parts[0] not in {'results', 'cache'} and
            '__pycache__' not in p.parts and '.edge-profile' not in p.parts]

def inventory():
    return {p.relative_to(ROOT).as_posix(): sha(p) for p in sorted(source_files())}

def require(ok, message):
    if not ok:
        raise ValueError(message)

def check_inventory():
    expected, actual = read(MANIFEST), inventory()
    missing = sorted(expected.keys() - actual.keys())
    extra = sorted(actual.keys() - expected.keys())
    changed = sorted(k for k in expected.keys() & actual.keys() if expected[k] != actual[k])
    require(not (missing or extra or changed), f'inventory missing={missing}, extra={extra}, changed={changed}')

def apply_patch(original, patch):
    """Strict single-file unified diff, including no-newline markers and byte EOLs."""
    lines = patch.splitlines(keepends=True)
    require(lines[:3] == [b'diff --git a/app/metavoi.html b/app/metavoi.html\n',
                            b'--- a/app/metavoi.html\n', b'+++ b/app/metavoi.html\n'], 'patch headers')
    src = original.splitlines(keepends=True)
    out, cursor, i, hunks = [], 0, 3, 0
    while i < len(lines):
        match = re.fullmatch(rb'@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@\n', lines[i])
        require(match is not None, 'invalid patch hunk header')
        old, old_n, new, new_n = [int(v) if v is not None else 1 for v in match.groups()]
        start = old - 1 if old_n else old
        require(cursor <= start <= len(src), 'patch hunk order/range')
        out.extend(src[cursor:start]); cursor = start
        require(len(out) == (new - 1 if new_n else new), 'patch new-line offset')
        i += 1; removed = added = 0
        while i < len(lines) and not lines[i].startswith(b'@@ '):
            line = lines[i]; i += 1
            require(line[:1] in (b' ', b'+', b'-'), 'invalid patch operation')
            op, payload = line[:1], line[1:]
            if i < len(lines) and lines[i] == b'\\ No newline at end of file\n':
                require(payload.endswith(b'\n'), 'invalid no-newline marker')
                payload = payload[:-1]; i += 1
            if op in (b' ', b'-'):
                require(cursor < len(src) and src[cursor] == payload, 'patch context/deletion differs')
                cursor += 1; removed += 1
            if op in (b' ', b'+'):
                out.append(payload); added += 1
        require((removed, added) == (old_n, new_n), 'patch hunk length')
        hunks += 1
    require(hunks > 0, 'empty patch')
    out.extend(src[cursor:])
    return b''.join(out)

def check_pages():
    original, fixed = ROOT / 'app/original/metavoi.html', ROOT / 'app/fixed/metavoi.html'
    require(sha(original) == 'ef79562033dae8d4830c40307ab6863dcb3e13200f7988bc90739a4e6b0a5b23', 'original page SHA256')
    with (ROOT / 'R/page_versions.csv').open(encoding='utf-8-sig', newline='') as stream:
        rows = [row for row in csv.DictReader(stream) if row['label'] == 'fixed']
    require(len(rows) == 1 and sha(fixed) == rows[0]['sha256'], 'fixed page SHA256')
    require(apply_patch(original.read_bytes(), (ROOT / 'app/fix.patch').read_bytes()) == fixed.read_bytes(), 'patch replay is not byte-identical')

def check_counts():
    expected = read(ROOT / 'expected/paper_values.json')
    require('TO_FILL' not in json.dumps(expected), 'paper values contain TO_FILL')
    require(set(expected) == {'original', 'fixed'}, 'paper value variants')
    for variant, tiers in expected.items():
        candidates = [p for p in (ROOT / 'results').glob('*/summary.csv')
                      if re.search(r'(^|[_-])' + variant + r'($|[_-])', p.parent.name)]
        require(bool(candidates), 'missing summary.csv for ' + variant)
        latest = max(candidates, key=lambda p: (p.stat().st_mtime_ns, p.as_posix()))
        with latest.open(encoding='utf-8-sig', newline='') as stream:
            rows = list(csv.DictReader(stream))
        totals, seen = {}, set()
        for row in rows:
            key = (row['tier'], row.get('quantity', ''))
            require(key not in seen, 'duplicate summary row: ' + repr(key)); seen.add(key)
            counts = {k: int(row[k]) for k in ('checks', 'passed')}
            require(0 <= counts['passed'] <= counts['checks'], 'invalid summary counts')
            target = totals.setdefault(row['tier'], dict(checks=0, passed=0))
            for k in target:
                target[k] += counts[k]
        require(set(tiers) == set(totals), 'paper/summary tier coverage: ' + variant)
        for tier, counts in tiers.items():
            require(set(counts) == {'checks', 'passed'} and all(type(v) is int for v in counts.values()), 'invalid paper counts: ' + tier)
            require(counts == totals[tier], f'paper counts differ: {variant}/{tier}')

def check_hygiene():
    # Assemble the forbidden patterns so the checker does not flag its own source.
    forbidden = re.compile(r'(?:[A-Za-z]:' + r'[\\/]+Users\b|/c/' + r'Users\b)', re.I)
    bad = []
    for p in tracked_files():
        if not p.is_file():
            continue  # The inventory gate reports missing tracked files.
        raw = p.read_bytes()
        if b'\0' in raw:
            continue
        try:
            content = raw.decode('utf-8-sig')
        except UnicodeDecodeError:
            continue
        if forbidden.search(content):
            bad.append(p.relative_to(ROOT).as_posix())
    require(not bad, 'absolute user paths (replace log paths with <LANE>): ' + ', '.join(bad))

def check_metadata():
    for name in ('CITATION.cff', '.zenodo.json'):
        content = (ROOT / name).read_text(encoding='utf-8')
        require(all(token in content for token in ('<ALLMETA_RELEASE>', '<ALLMETA_RELEASE_DOI>')), 'missing release placeholders: ' + name)
    read(ROOT / '.zenodo.json')

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write', action='store_true')
    args = parser.parse_args()
    if args.write:
        MANIFEST.write_text(json.dumps(inventory(), indent=2) + '\n', encoding='utf-8')
        print('WROTE SOURCE_SHA256.json')
        return 0
    errors = []
    for check in (check_inventory, check_pages, check_counts, check_hygiene, check_metadata):
        try:
            check()
        except (OSError, ValueError, KeyError, TypeError, subprocess.SubprocessError) as error:
            errors.append(f'{check.__name__}: {error}')
    print('ARCHIVE FAIL: ' + '; '.join(errors) if errors else 'ARCHIVE PASS')
    return int(bool(errors))

if __name__ == '__main__':
    sys.exit(main())
