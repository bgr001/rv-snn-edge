#!/usr/bin/env python3
"""Ensemble the prediction dumps written by --dump-preds.

Each dump is a text table with a header `index label s0 ... s10 pred`.
The script sums the integer spike counts across models and takes the argmax,
matching the runtime tie-break (first maximum). It reports single-model and
ensemble accuracy on the same samples, plus a paired comparison against the
first model.
"""
import argparse
from pathlib import Path


def read_dump(path):
    rows = []
    for line in Path(path).read_text().splitlines():
        parts = line.split()
        if not parts or parts[0] == 'index':
            continue
        idx = int(parts[0])
        label = int(parts[1])
        counts = [int(v) for v in parts[2:-1]]
        pred = int(parts[-1])
        rows.append((idx, label, counts, pred))
    return rows


def accuracy(rows, preds):
    return sum(int(p == r[1]) for r, p in zip(rows, preds)) / max(len(rows), 1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('dumps', nargs='+')
    ap.add_argument('--majority', action='store_true',
                    help='also report a majority vote over the per-model predictions')
    args = ap.parse_args()

    tables = [read_dump(p) for p in args.dumps]
    first = tables[0]
    for name, rows in zip(args.dumps, tables):
        if len(rows) != len(first) or any(a[0] != b[0] for a, b in zip(rows, first)):
            raise SystemExit(f'{name}: sample indices differ from {args.dumps[0]}')
        if any(a[1] != b[1] for a, b in zip(rows, first)):
            raise SystemExit(f'{name}: labels differ from {args.dumps[0]}')
        preds = [r[3] for r in rows]
        print(f'{name}: {accuracy(rows, preds):.4f}')

    n = len(first)
    labels = [r[1] for r in first]
    ensemble_preds = []
    for i in range(n):
        total = [0] * len(first[i][2])
        for t in tables:
            for j, v in enumerate(t[i][2]):
                total[j] += v
        ensemble_preds.append(max(range(len(total)), key=lambda j: (total[j], -j)))
    ens = accuracy(first, ensemble_preds)
    print(f'count ensemble ({len(tables)} models): {ens:.4f}')

    if args.majority:
        maj = []
        for i in range(n):
            votes = [0] * len(first[i][2])
            for t in tables:
                votes[t[i][3]] += 1
            maj.append(max(range(len(votes)), key=lambda j: (votes[j], -j)))
        print(f'majority vote ({len(tables)} models): {accuracy(first, maj):.4f}')

    base = accuracy(first, [r[3] for r in first])
    ens_errors = sum(int(p != y) for p, y in zip(ensemble_preds, labels))
    base_errors = sum(int(r[3] != r[1]) for r in first)
    print(f'paired: ensemble errors {ens_errors}, first model errors {base_errors}, samples {n}')


if __name__ == '__main__':
    main()
