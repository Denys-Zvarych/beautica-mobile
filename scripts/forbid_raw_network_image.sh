#!/usr/bin/env bash
# Phase 076 (10.2, A2) gate — no raw network images in lib/.
#
# Every network image must go through `RemoteImage`
# (`lib/core/media/beautica_image.dart`), which wraps the provider in a
# `ResizeImage` so the decoded bitmap is bounded to the paint size (mobile-perf
# MP2). A raw `Image.network(`, `NetworkImage(` or `CachedNetworkImage(` decodes
# at the SOURCE resolution — a full-size photo per list row — and is exactly the
# jank this phase audits.
#
# Phase 616 (MED-44): the same gate also bans the other raw image providers
# (`FileImage(`, `Image.file(`, `ResizeImage(`) outside lib/core/media/, so every
# user photo decodes through the guarded factories in `decode_guard.dart`
# (`beauticaResizedProvider`, `beauticaCoverResizedProvider`,
# `LocalPreviewImage.providerFor`), which refuse an oversize header before any
# pixel decode. CONTENT-anchored allow-list (not FILE:LINE): a line containing
# `ResizeImage(kFreeHoursBackground` (a BUNDLED asset, never a user photo).
#
# Exempt ONLY the three provider files (FILE allow-list, see EXEMPT_FILES; the
# only per-line allow-list is the content anchor above, matched against the
# comment-stripped code line, so a trailing comment cannot whitelist a call).
# Other files under lib/core/media/ are scanned like the rest of lib/. Also
# banned outside lib/core/media/: `beauticaMediaProvider` (the unbounded shared
# provider — use `beauticaResizedProvider`), tear-offs (`FileImage.new`, ...),
# `typedef X = FileImage` aliases and `extends/implements/with` of a raw
# provider class. `MemoryImage` is not banned (no lib/ use). Comments and string contents are
# ignored, so prose such as `ResizeImage(NetworkImage(url), …)` in a doc comment
# is fine. `lib/api/` is generated and exempt. A bare
# `CachedNetworkImageProvider(` is flagged too (its disk-cached provider decodes
# at source size unless built through the guarded factories).
#
# Usage:
#   ./scripts/forbid_raw_network_image.sh              scan lib/
#   ./scripts/forbid_raw_network_image.sh --self-test  prove it fails on a planted violation

set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/.." && pwd)"

# The provider files that legitimately construct the raw providers.
EXEMPT_FILES="lib/core/media/beautica_image.dart lib/core/media/decode_guard.dart lib/core/media/local_preview_image.dart"
MEDIA_DIR="lib/core/media/"
ALLOW_LINE="ResizeImage(kFreeHoursBackground"

# scan <root> : prints FILE:LINE:text for each raw network-image construction
# under <root>/lib, outside the allowed file and lib/api.
#
# Token-aware (python3): comments (line, doc, NESTED block) and string-literal
# contents (', ", triple-quoted, raw) are blanked first, so a `//` inside a
# string cannot truncate code and block-comment bodies need no leading `*`.
# Matching then runs over the whole file, so `Image.network` / `NetworkImage`
# with the `(` on a later line is caught. Flagged: Image.network(, NetworkImage(,
# NetworkImage.new, CachedNetworkImage(, FadeInImage.network(, FileImage(, Image.file(,
# CachedNetworkImageProvider( and ResizeImage( (bare, outside the allow-lists).
scan() {
  local root="$1" f rel
  [ -d "$root/lib" ] || return 0
  while IFS= read -r -d '' f; do
    rel="${f#"$root"/}"
    case " $EXEMPT_FILES " in *" $rel "*) continue ;; esac
    case "$rel" in lib/api/*) continue ;; esac
    in_media=0
    case "$rel" in "$MEDIA_DIR"*) in_media=1 ;; esac
    python3 - "$rel" "$f" "$ALLOW_LINE" "$in_media" <<'PY'
import re, sys

rel, path, allow_line, in_media = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4] == "1"
raw = open(path, encoding="utf-8", errors="replace").read().replace("\r\n", "\n")


def blank(src):
    out, i, n = [], 0, len(src)
    keep = lambda c: c if c == "\n" else " "
    while i < n:
        c = src[i]
        if src.startswith("//", i):
            while i < n and src[i] != "\n":
                out.append(" "); i += 1
        elif src.startswith("/*", i):
            depth = 0
            while i < n:
                if src.startswith("/*", i):
                    depth += 1; out.append("  "); i += 2
                elif src.startswith("*/", i):
                    depth -= 1; out.append("  "); i += 2
                    if depth == 0:
                        break
                else:
                    out.append(keep(src[i])); i += 1
        elif c in "'\"":
            is_raw = i > 0 and src[i - 1] == "r" and (i < 2 or not (src[i - 2].isalnum() or src[i - 2] in "_$"))
            q = src[i:i + 3] if src.startswith(c * 3, i) else c
            out.append(" " * len(q)); i += len(q)
            while i < n and not src.startswith(q, i):
                if src[i] == "\\" and not is_raw and i + 1 < n:
                    out.append(keep(src[i]) + keep(src[i + 1])); i += 2
                elif len(q) == 1 and src[i] == "\n":
                    break  # unterminated single-line string: resync at EOL
                else:
                    out.append(keep(src[i])); i += 1
            if src.startswith(q, i):
                out.append(" " * len(q)); i += len(q)
        else:
            out.append(c); i += 1
    return "".join(out)


code = blank(raw)
code_lines = code.split("\n")
lines = raw.split("\n")
B = r"(?<![A-Za-z0-9_$])"
RAW = r"(?:NetworkImage|CachedNetworkImageProvider|FileImage|ResizeImage)"
banned = [re.compile(
    B + r"(?:Image\s*\.\s*(?:network|file)|NetworkImage|CachedNetworkImage|CachedNetworkImageProvider|FadeInImage\s*\.\s*network|FileImage|ResizeImage)\s*(?:\.\s*new\s*)?\("),
    # tear-offs: FileImage.new, ResizeImage.new, ...
    re.compile(B + RAW + r"\s*\.\s*new\b"),
    # aliasing / subclassing a raw provider
    re.compile(r"\btypedef\s+[A-Za-z0-9_$]+\s*(?:<[^>=]*>)?\s*=\s*" + RAW + r"(?![A-Za-z0-9_$])"),
    re.compile(r"\b(?:extends|implements|with)\s+" + RAW + r"(?![A-Za-z0-9_$])"),
]
if not in_media:
    banned.append(re.compile(B + r"beauticaMediaProvider(?![A-Za-z0-9_$])"))
hits = set()
for rx in banned:
    for m in rx.finditer(code):
        ln = code.count("\n", 0, m.start()) + 1
        if allow_line in code_lines[ln - 1]:
            continue
        hits.add(ln)
for ln in sorted(hits):
    print("%s:%d:%s" % (rel, ln, lines[ln - 1].rstrip()))
PY
  done < <(find "$root/lib" -type f -name '*.dart' -print0 | sort -z)
}

if [ "${1:-}" = "--self-test" ]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  mkdir -p "$tmp/lib/core/media" "$tmp/lib/f"
  # Clean: allowed dir, comments, content-anchored asset line.
  printf '%s\n' 'final a = Image.network(u); final b = FileImage(f); typedef T = FileImage; final c = beauticaMediaProvider(u);' > "$tmp/lib/core/media/beautica_image.dart"
  printf '%s\n' 'final c = beauticaMediaProvider(u);' > "$tmp/lib/core/media/other_ok.dart"
  printf '%s\n' '/// builds ResizeImage(NetworkImage(url), …) here' \
    '// CachedNetworkImage(x) is banned' \
    '/*' ' Image.network(u) in a block body' '*/' \
    'final p = ResizeImage(kFreeHoursBackground, width: 4); // not NetworkImage(u)' > "$tmp/lib/f/clean.dart"
  if [ -n "$(scan "$tmp")" ]; then
    echo "SELF-TEST FAIL: allowed file / comments / provider flagged" >&2; exit 1
  fi
  printf '%s\n' 'Widget w() => Image.network(u);' > "$tmp/lib/f/bad1.dart"
  printf '%s\n' 'final p = NetworkImage(u);' > "$tmp/lib/f/bad2.dart"
  printf '%s\n' 'Widget w() => CachedNetworkImage(imageUrl: u);' > "$tmp/lib/f/bad3.dart"
  printf '%s\n' 'final p = FileImage(f);' > "$tmp/lib/f/bad4.dart"
  printf '%s\n' 'final p = ResizeImage(CachedNetworkImageProvider(u), width: 4);' > "$tmp/lib/f/bad5.dart"
  printf '%s\n' 'Widget w() => Image.file(f);' > "$tmp/lib/f/bad6.dart"
  printf '%s\n' 'final p = ResizeImage(CachedNetworkImageProvider(u), width: 4);' > "$tmp/lib/f/bad7.dart"
  printf '%s\n' 'final p = NetworkImage(u); // ResizeImage(kFreeHoursBackground' > "$tmp/lib/f/bad8.dart"
  printf '%s\n' 'final p = ResizeImage(kFreeHoursBackground, width: 1); // ok' > "$tmp/lib/f/ok_allow.dart"
  printf '%s\n' 'final f = FileImage.new;' > "$tmp/lib/f/bad9.dart"
  printf '%s\n' 'final f = ResizeImage.new;' > "$tmp/lib/f/bad10.dart"
  printf '%s\n' 'final f = CachedNetworkImageProvider.new;' > "$tmp/lib/f/bad11.dart"
  printf '%s\n' 'final f = NetworkImage.new;' > "$tmp/lib/f/bad12.dart"
  printf '%s\n' 'typedef Alias = FileImage;' > "$tmp/lib/f/bad13.dart"
  printf '%s\n' 'class Sneaky extends NetworkImage { Sneaky(super.u); }' > "$tmp/lib/f/bad14.dart"
  printf '%s\n' 'final p = beauticaMediaProvider(u);' > "$tmp/lib/f/bad15.dart"
  printf '%s\n' 'final p = FileImage(f);' > "$tmp/lib/core/media/bad16.dart"
  n="$(scan "$tmp" | wc -l)"
  if [ "$n" -ne 16 ]; then
    echo "SELF-TEST FAIL: expected 16 planted violations detected, got $n" >&2; exit 1
  fi
  echo "SELF-TEST OK: $(basename "$0")"
  exit 0
fi

hits="$(scan "$repo")"
if [ -n "$hits" ]; then
  echo "FORBIDDEN: raw/unguarded image provider in lib/ (decodes at source resolution):" >&2
  printf '  %s\n' "$hits" >&2
  echo "Use RemoteImage / beauticaResizedProvider / LocalPreviewImage (lib/core/media/) — they bound and guard the decode (MP2, MED-44)." >&2
  exit 1
fi
echo "forbid_raw_network_image: OK"
