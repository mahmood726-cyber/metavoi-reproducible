"""Compare W_summary browser report and card text with the Node harness."""
import argparse
import hashlib
import json
import math
import sys
from html.parser import HTMLParser
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

def read(p):
    return json.loads(p.read_text(encoding='utf-8-sig'))

def require(ok, message):
    if not ok:
        raise ValueError(message)

def compare(a, b, where='report'):
    if type(a) in (int, float) and type(b) in (int, float):
        require(math.isfinite(a) and math.isfinite(b) and abs(a-b) <= 1e-9, 'numeric mismatch: ' + where)
    elif isinstance(a, dict) and isinstance(b, dict):
        require(a.keys() == b.keys(), 'key mismatch: ' + where)
        for k in a:
            compare(a[k], b[k], where + '.' + k)
    elif isinstance(a, list) and isinstance(b, list):
        require(len(a) == len(b), 'length mismatch: ' + where)
        for i, (x, y) in enumerate(zip(a, b)):
            compare(x, y, where + f'[{i}]')
    else:
        require(type(a) is type(b) and a == b, 'exact mismatch: ' + where)

def plant(value):
    if isinstance(value, dict):
        keys = value.keys()
    elif isinstance(value, list):
        keys = range(len(value))
    else:
        return False
    for k in keys:
        if type(value[k]) in (int, float):
            value[k] += max(1, abs(value[k]) * 1e-6)
            return True
        if plant(value[k]):
            return True
    return False

class Text(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.parts = []
    def handle_data(self, data):
        self.parts.append(data)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--plant', action='store_true')
    args = parser.parse_args()
    log = read(ROOT / 'figures/capture_log.json')
    require(log['id'] == 'W_summary', 'wrong capture run')
    digest = hashlib.sha256((ROOT / 'app/fixed/metavoi.html').read_bytes()).hexdigest()
    require(log['page_sha256'] == digest, 'browser page hash differs')
    corpus = [r for r in read(ROOT / 'corpus/study_runs.json') if r['id'] == 'W_summary']
    require(len(corpus) == 1 and log['inputs'] == corpus[0]['inputs'], 'worked-example inputs differ')
    matches = []
    for filename in ('fixed_study.json', 'fixed_summary.json'):
        path = ROOT / 'captured' / filename
        if path.exists():
            data = read(path)
            runs = [r for r in data['runs'] if r['id'] == 'W_summary']
            require(len(runs) <= 1, 'duplicate W_summary in ' + filename)
            if runs:
                require(data['page_sha256'] == digest, 'Node page hash differs: ' + filename)
                matches.extend(runs)
    require(bool(matches), 'W_summary missing from Node captures')
    report = json.loads(log['report_json_text'])
    require(isinstance(report, dict) and bool(report), 'empty browser report')
    if args.plant:
        require(plant(report), 'no numeric field available for planted defect')
    for run in matches:
        require(not run.get('error') and not run.get('alerts'), 'Node run failed')
        # A4 (2026-10-31): truthcert.timestamp is the wall-clock time of each run, not a
        # computed value; it is checked for presence and excluded from the equality test.
        browser_report, node_report = json.loads(json.dumps(report)), json.loads(json.dumps(run['report_json']))
        for r in (browser_report, node_report):
            require(isinstance(r.get('truthcert', {}).get('timestamp'), str), 'truthcert timestamp missing')
            r['truthcert'].pop('timestamp')
        compare(browser_report, node_report)
        ids = ['decision-stats','evpi-stats','evsi-stats','evsi-verdict','dominance-stats','entropy-stats','bootstrap-stats']
        require(set(log['card_texts']) == set(ids), 'card coverage differs')
        for key in ids:
            text = Text(); text.feed(run[key]); text.close()
            require(log['card_texts'][key] == ''.join(text.parts), 'card text differs: ' + key)
    require(bool(log['stat_cards']), 'stat-card texts missing')
    require(not args.plant, 'planted numeric defect was not detected')
    print('FIGURE CHECKS PASS')

if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError) as error:
        print('FIGURE CHECKS FAIL: ' + str(error))
        sys.exit(1)
