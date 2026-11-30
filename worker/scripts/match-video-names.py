#!/usr/bin/env python3
"""Match encoded exercise clip filenames to catalog exercise keys.

Usage (from the repository root):
  python3 worker/scripts/match-video-names.py plan  <clip-folder> <plan.csv>
  python3 worker/scripts/match-video-names.py apply <clip-folder> <plan.csv>

`plan` never touches files. It writes a CSV with one row per clip whose name
is not already an exact catalog key: the proposed key, a score, a confidence
label and the next-best alternatives. Labels: `same` means identical words in
a different order or number (safe), `check` means a guess, `duplicate` means
a clip with that exercise's exact name already exists (key left blank). Each
key is proposed for at most one clip. It also writes the catalog keys that have no
clip, next to the plan. Edit the `key` column where the guess is wrong, or
clear it to skip that clip. `apply` renames clips using the reviewed CSV and
refuses duplicates, unknown keys and existing targets.
"""

import csv
import difflib
import re
import sys
from pathlib import Path

CATALOG = Path("worker/catalog/exercises.yaml")
MIN_SCORE = 0.4  # below this a guess is noise; the row is left blank for a person to fill

NUMBER_WORDS = {
    "one": "1", "two": "2", "three": "3", "four": "4", "five": "5",
    "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10",
}
SYNONYMS = {"db": "dumbbell", "bb": "barbell", "kb": "kettlebell", "bw": "bodyweight",
            "pushup": "push-up", "pullup": "pull-up", "chinup": "chin-up", "situp": "sit-up"}


def catalog_keys():
    keys = []
    for line in CATALOG.read_text().splitlines():
        if line.startswith("  - key: "):
            keys.append(line[len("  - key: "):].strip())
    return keys


def tokens(name):
    out = []
    for raw in re.split(r"[-_\s]+", name.lower()):
        word = SYNONYMS.get(raw, raw)
        for part in word.split("-"):
            part = NUMBER_WORDS.get(part, part)
            if len(part) >= 3 and part.endswith("s") and not part.endswith("ss"):
                part = part[:-1]
            if part:
                out.append(part)
    return out


def score(file_stem, key):
    a, b = tokens(file_stem), tokens(key)
    sa, sb = set(a), set(b)
    if not sa or not sb:
        return 0.0
    overlap = len(sa & sb) / len(sa | sb)
    order = difflib.SequenceMatcher(None, " ".join(sorted(a)), " ".join(sorted(b))).ratio()
    return round(0.6 * overlap + 0.4 * order, 3)


def plan(folder, out_csv):
    keys = catalog_keys()
    key_set = set(keys)
    clips = sorted(p for p in Path(folder).glob("*.mp4"))
    taken = {p.stem for p in clips if p.stem in key_set}
    free_keys = [k for k in keys if k not in taken]
    def same_words(a, b):
        # Identical words after plural/synonym folding; only order or number differs.
        return sorted(tokens(a)) == sorted(tokens(b))

    rows, pending = [], []
    for clip in clips:
        if clip.stem in key_set:
            continue
        twin = next((k for k in taken if same_words(clip.stem, k)), None)
        if twin:
            rows.append({"file": clip.name, "key": "", "score": "", "confidence": "duplicate",
                         "alternatives": f"{twin}.mp4 already exists; keep one of the two"})
        else:
            pending.append(clip)

    # Greedy one-to-one assignment: the strongest clip/key pair claims the key first.
    scores = {c.name: sorted(((score(c.stem, k), k) for k in free_keys), reverse=True) for c in pending}
    pairs = sorted(((s, c.name, k) for c in pending for s, k in scores[c.name][:8]), reverse=True)
    assigned, used = {}, set()
    for s, name, key in pairs:
        if s >= MIN_SCORE and name not in assigned and key not in used:
            assigned[name] = (s, key)
            used.add(key)
    for clip in pending:
        s, key = assigned.get(clip.name, (0.0, ""))
        others = [f"{k} ({v})" for v, k in scores[clip.name] if k != key][:3]
        rows.append({
            "file": clip.name,
            "key": key,
            "score": s,
            "confidence": "same" if key and same_words(clip.stem, key) else "check",
            "alternatives": " | ".join(others),
        })
    order = {"duplicate": 0, "check": 1, "same": 2}
    rows.sort(key=lambda r: (order[r["confidence"]], r["score"] or 0))
    with open(out_csv, "w", newline="") as fh:
        writer = csv.DictWriter(fh, fieldnames=["file", "key", "score", "confidence", "alternatives"])
        writer.writeheader()
        writer.writerows(rows)

    proposed = {r["key"] for r in rows}
    unused = [k for k in free_keys if k not in proposed]
    unused_path = Path(out_csv).with_suffix(".keys-without-clip.txt")
    unused_path.write_text("\n".join(unused) + "\n")

    print(f"{len(clips)} clips: {len(taken)} already match, {len(rows)} need a key")
    for label in ("same", "check", "duplicate"):
        print(f"  {label:6} {sum(r['confidence'] == label for r in rows)}")
    print(f"plan written to {out_csv}")
    print(f"{len(unused)} catalog keys have no clip and no proposal: {unused_path}")


def apply(folder, plan_csv):
    folder = Path(folder)
    key_set = set(catalog_keys())
    with open(plan_csv, newline="") as fh:
        rows = [r for r in csv.DictReader(fh) if r["key"].strip()]
    targets = [r["key"].strip() for r in rows]
    problems = []
    for r, key in zip(rows, targets):
        if key not in key_set:
            problems.append(f"{r['file']}: '{key}' is not a catalog key")
        if targets.count(key) > 1:
            problems.append(f"{r['file']}: '{key}' is used by more than one row")
        if (folder / f"{key}.mp4").exists():
            problems.append(f"{r['file']}: {key}.mp4 already exists")
        if not (folder / r["file"]).exists():
            problems.append(f"{r['file']}: file not found")
    if problems:
        print("Nothing renamed. Fix these rows first:")
        print("\n".join(f"  {p}" for p in sorted(set(problems))))
        sys.exit(1)
    for r, key in zip(rows, targets):
        (folder / r["file"]).rename(folder / f"{key}.mp4")
    print(f"renamed {len(rows)} clips")


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] not in ("plan", "apply"):
        sys.exit(__doc__)
    (plan if sys.argv[1] == "plan" else apply)(sys.argv[2], sys.argv[3])
