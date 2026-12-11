#!/usr/bin/env bash
# Phase 631: ITSAppUsesNonExemptEncryption must be <false/>; every NS*UsageDescription key in Info.plist must be non-empty and present
# (non-empty) in uk.lproj + en.lproj InfoPlist.strings; and every key in those .strings must be an NS*UsageDescription key
# present in Info.plist (no orphans, e.g. CFBundleDisplayName). Portable (macOS + Linux), python3 only.
# Usage: scripts/ios/check_usage_strings.sh [RUNNER_DIR]   (default: ios/Runner, run from beautica-mobile/)
set -euo pipefail
RUNNER_DIR="${1:-ios/Runner}"
python3 - "$RUNNER_DIR" <<'PY'
import plistlib, re, sys, os
d = sys.argv[1]
with open(os.path.join(d, 'Info.plist'), 'rb') as f:
    plist = plistlib.load(f)
keys = sorted(k for k in plist if re.fullmatch(r'NS\w*UsageDescription', k))
errors = []
if not keys:
    errors.append('Info.plist has no NS*UsageDescription keys')
if plist.get('ITSAppUsesNonExemptEncryption') is not False:
    errors.append('Info.plist: ITSAppUsesNonExemptEncryption must be present and <false/> (export compliance)')
for k in keys:
    if not str(plist[k]).strip():
        errors.append(f'Info.plist: {k} is empty')
# Whole-file parse: quoted strings are kept verbatim, /* */ and // comments (outside quotes) are blanked,
# then `"key" = "value";` pairs are matched across lines, terminated by `;`.
tok = re.compile(r'"(?:[^"\\]|\\.)*"|/\*.*?\*/|//[^\n]*', re.S)
pair = re.compile(r'"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;')
def strip_comments(text):
    return tok.sub(lambda m: m.group(0) if m.group(0).startswith('"') else ' ', text)
for loc in ('uk', 'en'):
    path = os.path.join(d, f'{loc}.lproj', 'InfoPlist.strings')
    if not os.path.isfile(path):
        errors.append(f'{path}: missing file')
        continue
    with open(path, encoding='utf-8') as f:
        text = strip_comments(f.read())
    found = {m.group(1): m.group(2) for m in pair.finditer(text)}
    for k in keys:
        if not found.get(k, '').strip():
            errors.append(f'{path}: {k} missing or empty')
    for k in sorted(found):
        if k not in keys:
            errors.append(f'{path}: orphan key {k} (not an NS*UsageDescription key in Info.plist)')
if errors:
    print('FAIL check_usage_strings:')
    for e in errors:
        print('  ' + e)
    sys.exit(1)
print(f'OK check_usage_strings: {len(keys)} usage keys present in Info.plist, uk and en')
PY
