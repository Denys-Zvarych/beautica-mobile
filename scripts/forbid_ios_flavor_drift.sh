#!/usr/bin/env bash
# Phase 630 gate — iOS staging/prod flavor wiring must not drift.
#
# There is no Xcode on the Linux dev VM; the macOS `ios-build.yml` asserts
# (scheme list, bundle id per flavor, Pods xcconfig per flavor) only run on CI.
# This is the Linux-runnable static twin of those asserts (bash + python3
# stdlib only). Assertions:
#   1. every ios/Flutter/<Mode>-<flavor>.xcconfig (Debug/Profile/Release x
#      staging/prod = 6) includes Flavor-<flavor>.xcconfig, the LOWERCASE
#      `#include?` Pods-Runner.<mode>-<flavor>.xcconfig, and Team.xcconfig.
#   2. Flavor-prod sets PRODUCT_BUNDLE_IDENTIFIER = com.beautica.app,
#      Flavor-staging = com.beautica.app.staging.
#   3. project.pbxproj: the Runner target has all 6 flavor configs, each based
#      on its own xcconfig, and sets no PRODUCT_BUNDLE_IDENTIFIER /
#      DEVELOPMENT_TEAM / CODE_SIGN_STYLE at target level (D12: they come from
#      Flavor-*.xcconfig; RunnerTests keeps its own).
#   4. shared schemes staging.xcscheme + prod.xcscheme exist and reference
#      only their own flavor's configs.
#   5. the string `beauticaMobile` appears nowhere under ios/ or in pubspec.yaml.
#   6. Debug configs set APS_ENVIRONMENT = development; Profile/Release
#      set production.
#   7. Debug.xcconfig / Release.xcconfig include Flavor-staging.xcconfig (D11).
#   8. ios/Podfile `project 'Runner'` map lists all 6 flavor configs with the
#      right :debug/:release kind (D9).
#   9. every RunnerTests config sets PRODUCT_BUNDLE_IDENTIFIER =
#      com.beautica.app.RunnerTests (D6).
#  10. the PBXProject-level configs set no PRODUCT_BUNDLE_IDENTIFIER /
#      DEVELOPMENT_TEAM / CODE_SIGN_STYLE (a project-level value would leak
#      into every target).
#
# Usage:
#   ./scripts/forbid_ios_flavor_drift.sh              check the real tree
#   ./scripts/forbid_ios_flavor_drift.sh --root DIR   check DIR/ios + DIR/pubspec.yaml
#   ./scripts/forbid_ios_flavor_drift.sh --self-test  falsify every assertion on
#                                                     scratch copies of the tree
# Phase doc: docs/mobile-phases/phase-630-ios-flavors-schemes-xcconfig.md

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"

check() {
  python3 -I - "$1" <<'PY'
import os, re, sys

root = sys.argv[1]
errs = []
FLAVORS = ("staging", "prod")
MODES = ("Debug", "Profile", "Release")
BUNDLE = {"prod": "com.beautica.app", "staging": "com.beautica.app.staging"}
APS = {"Debug": "development", "Profile": "production", "Release": "production"}


def read(rel):
    try:
        with open(os.path.join(root, rel), encoding="utf-8") as f:
            return f.read()
    except OSError:
        errs.append("%s: missing" % rel)
        return ""


def lines(txt):
    return [l.strip() for l in txt.splitlines()]


# 1 + 6: per-config xcconfigs
for fl in FLAVORS:
    for mode in MODES:
        rel = "ios/Flutter/%s-%s.xcconfig" % (mode, fl)
        L = lines(read(rel))
        want = [
            '#include "Flavor-%s.xcconfig"' % fl,
            '#include? "Pods/Target Support Files/Pods-Runner/Pods-Runner.%s-%s.xcconfig"'
            % (mode.lower(), fl),
            '#include? "Team.xcconfig"',
        ]
        for w in want:
            if w not in L:
                errs.append("%s: missing line `%s`" % (rel, w))
        aps = [l for l in L if l.startswith("APS_ENVIRONMENT")]
        if aps != ["APS_ENVIRONMENT = %s" % APS[mode]]:
            errs.append("%s: APS_ENVIRONMENT must be exactly `%s`, got %s"
                        % (rel, APS[mode], aps))

# 2: bundle ids
for fl in FLAVORS:
    rel = "ios/Flutter/Flavor-%s.xcconfig" % fl
    L = lines(read(rel))
    ids = [l for l in L if l.startswith("PRODUCT_BUNDLE_IDENTIFIER")]
    if ids != ["PRODUCT_BUNDLE_IDENTIFIER = %s" % BUNDLE[fl]]:
        errs.append("%s: PRODUCT_BUNDLE_IDENTIFIER must be exactly `%s`, got %s"
                    % (rel, BUNDLE[fl], ids))

# 3: pbxproj Runner target
KEYS = ("PRODUCT_BUNDLE_IDENTIFIER", "DEVELOPMENT_TEAM", "CODE_SIGN_STYLE")
pbx_rel = "ios/Runner.xcodeproj/project.pbxproj"
pbx = read(pbx_rel)
lst = re.search(
    r'/\* Build configuration list for PBXNativeTarget "Runner" \*/ = \{.*?'
    r'buildConfigurations = \((.*?)\);', pbx, re.S)
if not lst:
    errs.append("%s: Runner target configuration list not found" % pbx_rel)
else:
    ids = dict((n, i) for i, n in
               re.findall(r'(\w{24}) /\* (.+?) \*/,', lst.group(1)))
    blocks = {}
    for bid, name, body in re.findall(
            r'\n\t\t(\w{24}) /\* ([^\n]+?) \*/ = \{\n\t\t\tisa = XCBuildConfiguration;'
            r'(.*?)\n\t\t\};', pbx, re.S):
        blocks[bid] = body
    for fl in FLAVORS:
        for mode in MODES:
            cfg = "%s-%s" % (mode, fl)
            if cfg not in ids:
                errs.append("%s: Runner target lacks config %s" % (pbx_rel, cfg))
                continue
            body = blocks.get(ids[cfg], "")
            m = re.search(r'baseConfigurationReference = \w{24} /\* (.+?) \*/', body)
            if not m or m.group(1) != cfg + ".xcconfig":
                errs.append("%s: Runner %s must be based on %s.xcconfig, got %s"
                            % (pbx_rel, cfg, cfg, m.group(1) if m else None))
    for name, bid in ids.items():
        for key in KEYS:
            if re.search(r'\b%s\s*=' % key, blocks.get(bid, "")):
                errs.append("%s: Runner target config %s sets %s (D12: Flavor-*.xcconfig owns it)"
                            % (pbx_rel, name, key))

    # 10: PBXProject-level configs
    def cfg_ids(label):
        m = re.search(r'/\* Build configuration list for %s \*/ = \{.*?'
                      r'buildConfigurations = \((.*?)\);' % label, pbx, re.S)
        return re.findall(r'(\w{24}) /\* (.+?) \*/,', m.group(1)) if m else None

    proj = cfg_ids(r'PBXProject "Runner"')
    if proj is None:
        errs.append("%s: PBXProject configuration list not found" % pbx_rel)
    else:
        for bid, name in proj:
            for key in KEYS:
                if re.search(r'\b%s\s*=' % key, blocks.get(bid, "")):
                    errs.append("%s: PBXProject config %s sets %s" % (pbx_rel, name, key))

    # 9: RunnerTests keeps its own bundle id
    rt = cfg_ids(r'PBXNativeTarget "RunnerTests"')
    if not rt:
        errs.append("%s: RunnerTests configuration list not found" % pbx_rel)
    else:
        for bid, name in rt:
            if not re.search(r'\bPRODUCT_BUNDLE_IDENTIFIER = com\.beautica\.app\.RunnerTests;',
                             blocks.get(bid, "")):
                errs.append("%s: RunnerTests config %s must set PRODUCT_BUNDLE_IDENTIFIER = com.beautica.app.RunnerTests"
                            % (pbx_rel, name))

# 4: schemes
for fl in FLAVORS:
    rel = "ios/Runner.xcodeproj/xcshareddata/xcschemes/%s.xcscheme" % fl
    txt = read(rel)
    got = set(re.findall(r'buildConfiguration\s*=\s*"([^"]+)"', txt))
    own = set("%s-%s" % (m, fl) for m in MODES)
    if txt and not got:
        errs.append("%s: no buildConfiguration references" % rel)
    foreign = sorted(got - own)
    if foreign:
        errs.append("%s: references foreign configs %s" % (rel, foreign))

# 5: beauticaMobile
needle = "beauticaMobile"
targets = [os.path.join(root, "pubspec.yaml")]
for d, _, fs in os.walk(os.path.join(root, "ios")):
    targets += [os.path.join(d, f) for f in fs]
for p in targets:
    try:
        with open(p, "rb") as f:
            if needle.encode() in f.read():
                errs.append("%s: contains forbidden `%s`" % (os.path.relpath(p, root), needle))
    except OSError:
        pass

# 7: default Runner scheme configs (D11)
for rel in ("ios/Flutter/Debug.xcconfig", "ios/Flutter/Release.xcconfig"):
    if '#include "Flavor-staging.xcconfig"' not in lines(read(rel)):
        errs.append('%s: missing line `#include "Flavor-staging.xcconfig"` (D11)' % rel)

# 8: Podfile config map (D9)
pod = read("ios/Podfile")
mp = re.search(r"project 'Runner', \{(.*?)\}", pod, re.S)
got = dict(re.findall(r"'([^']+)'\s*=>\s*:(\w+)", mp.group(1))) if mp else {}
if not mp:
    errs.append("ios/Podfile: `project 'Runner'` map not found")
for fl in FLAVORS:
    for mode in MODES:
        cfg = "%s-%s" % (mode, fl)
        want = "debug" if mode == "Debug" else "release"
        if got.get(cfg) != want:
            errs.append("ios/Podfile: project map `%s` must be :%s, got %s" % (cfg, want, got.get(cfg)))

for e in errs:
    print("FORBIDDEN: " + e, file=sys.stderr)
sys.exit(1 if errs else 0)
PY
}

if [ "${1:-}" = "--root" ]; then
  check "${2:?--root needs a directory}"
  echo "forbid_ios_flavor_drift: OK"
  exit 0
fi

if [ "${1:-}" = "--self-test" ]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  fresh() {
    rm -rf "$tmp/t"; mkdir -p "$tmp/t"
    cp -r "$repo/ios" "$tmp/t/ios"
    cp "$repo/pubspec.yaml" "$tmp/t/pubspec.yaml"
  }
  fresh
  if ! check "$tmp/t" 2>"$tmp/err"; then
    echo "SELF-TEST FAIL: real tree copy is not clean" >&2; cat "$tmp/err" >&2; exit 1
  fi
  F="ios/Flutter"
  P="ios/Runner.xcodeproj/project.pbxproj"
  S="ios/Runner.xcodeproj/xcshareddata/xcschemes"
  # mutate <label> <cmd run inside $tmp/t>: must turn the check red.
  mutate() {
    fresh
    ( cd "$tmp/t" && eval "$2" )
    if check "$tmp/t" 2>"$tmp/err"; then
      echo "SELF-TEST FAIL: mutation '$1' not detected" >&2; exit 1
    fi
    if [ -n "${SELF_TEST_VERBOSE:-}" ]; then echo "[$1]"; sed 's/^/    /' "$tmp/err"; fi
  }
  # BSD-safe editors for the eval'd mutation strings (phase 659): `sed -i` without a suffix, `0,/re/` addresses and `\n` in a
  # replacement are GNU-only, so the single-edit cases go through sedi (suffix + cleanup) and the first-match / multi-line
  # ones through perl, which behaves the same on Ubuntu and macOS.
  sedi() { sed -i.bak -e "$1" "$2" && rm -f "$2.bak"; }
  # first_sub <file> <perl-regex> <replacement>: replace the FIRST match in the whole file (sed `0,/re/s//new/`)
  first_sub() { RE="$2" NEW="$3" perl -0pi -e 's/$ENV{RE}/$ENV{NEW}/' "$1"; }
  # add_setting <file> <config-id-comment> <line>: add `<line>;` right after the first `buildSettings = {` of that configuration
  add_setting() { CFG="$2" LINE="$3" perl -0pi -e 's{(\Q$ENV{CFG}\E.*?buildSettings = \{)}{$1\n\t\t\t\t$ENV{LINE};}s' "$1"; }
  mutate "1 drop Flavor include"      "sedi '/Flavor-prod.xcconfig/d' $F/Debug-prod.xcconfig"
  mutate "1 uppercase Pods include"   "sedi 's/Pods-Runner.debug-prod/Pods-Runner.Debug-prod/' $F/Debug-prod.xcconfig"
  mutate "1 Pods #include? -> #include" "sedi 's/^#include? \"Pods/#include \"Pods/' $F/Release-staging.xcconfig"
  mutate "1 drop Team include"        "sedi '/Team.xcconfig/d' $F/Profile-staging.xcconfig"
  mutate "1 missing xcconfig"         "rm $F/Release-prod.xcconfig"
  mutate "2 prod bundle id"           "sedi 's/= com.beautica.app\$/= com.beautica.app.staging/' $F/Flavor-prod.xcconfig"
  mutate "2 staging bundle id"        "sedi 's/= com.beautica.app.staging\$/= com.beautica.app/' $F/Flavor-staging.xcconfig"
  mutate "3 Runner lacks Release-prod" "python3 -I -c \"import re;p='$P';s=open(p).read();s=re.sub(r'\\t\\t\\t\\t3D97366C12C206DB7B4C2E5B /\\* Release-prod \\*/,\\n','',s);open(p,'w').write(s)\""
  mutate "3 Runner wrong base xcconfig" "python3 -I -c \"p='$P';s=open(p).read();i=s.index('2137351A9E98183FFE537878 /* Debug-prod */ = {');j=s.index('Debug-prod.xcconfig */;',i);s=s[:j]+'Debug-staging.xcconfig */;'+s[j+len('Debug-prod.xcconfig */;'):];open(p,'w').write(s)\""
  for key in "PRODUCT_BUNDLE_IDENTIFIER = com.beautica.app" "DEVELOPMENT_TEAM = ABC123" "CODE_SIGN_STYLE = Automatic"; do
    mutate "3 Runner target sets ${key%% *}" "add_setting $P '2137351A9E98183FFE537878 /* Debug-prod */ = {' '$key'"
  done
  mutate "4 staging scheme missing"   "rm $S/staging.xcscheme"
  mutate "4 prod scheme foreign cfg"  "first_sub $S/prod.xcscheme 'Debug-prod' 'Debug-staging'"
  mutate "5 beauticaMobile in ios"    "echo beauticaMobile >> ios/Runner/Info.plist"
  mutate "5 beauticaMobile in pubspec" "echo '# beauticaMobile' >> pubspec.yaml"
  mutate "6 Debug APS production"     "sedi 's/APS_ENVIRONMENT = development/APS_ENVIRONMENT = production/' $F/Debug-staging.xcconfig"
  mutate "6 Release APS development"  "sedi 's/APS_ENVIRONMENT = production/APS_ENVIRONMENT = development/' $F/Release-prod.xcconfig"
  mutate "6 Profile APS development"  "sedi 's/APS_ENVIRONMENT = production/APS_ENVIRONMENT = development/' $F/Profile-staging.xcconfig"
  mutate "7 Debug.xcconfig drops Flavor-staging" "sedi '/Flavor-staging.xcconfig/d' $F/Debug.xcconfig"
  mutate "7 Release.xcconfig points at prod"    "sedi 's/Flavor-staging/Flavor-prod/' $F/Release.xcconfig"
  mutate "8 Podfile map lacks Release-prod"     "sedi \"/'Release-prod' =>/d\" ios/Podfile"
  mutate "8 Podfile map Debug-prod wrong kind"  "sedi \"s/'Debug-prod' => :debug/'Debug-prod' => :release/\" ios/Podfile"
  mutate "9 RunnerTests bundle id changed"      "first_sub $P 'PRODUCT_BUNDLE_IDENTIFIER = com.beautica.app.RunnerTests' 'PRODUCT_BUNDLE_IDENTIFIER = com.beautica.app'"
  mutate "9 RunnerTests bundle id removed"      "first_sub $P '[^\\n]*PRODUCT_BUNDLE_IDENTIFIER = com.beautica.app.RunnerTests;[^\\n]*\\n' ''"
  for key in "PRODUCT_BUNDLE_IDENTIFIER = com.beautica.app" "DEVELOPMENT_TEAM = ABC123" "CODE_SIGN_STYLE = Automatic"; do
    mutate "10 PBXProject config sets ${key%% *}" "add_setting $P '878F29CC6C9DFC0499450264 /* Debug-staging */ = {' '$key'"
  done
  echo "SELF-TEST OK: $(basename "$0")"
  exit 0
fi

check "$repo"
echo "forbid_ios_flavor_drift: OK"
