#!/usr/bin/env bash
#
# check-tools.sh — enforce a single source of truth for the supported tool set.
#
# tools.json (repo root) is canonical. This script fails if any of the following
# disagree with it:
#   1. ALL_TOOLS in scripts/install/lib.sh     (exact set — every installable tool)
#   2. valid_tools in scripts/convert.sh      (every converter tool must exist in tools.json)
#   3. Every tools.json entry has id, label, kebab, format, installKind, dest
#      (installKind is one of: per-agent | roster | plugin)
#
# Add a tool: add an entry to tools.json, a convert_<tool> (or reuse a `format`)
# in convert.sh, and an install_<tool> in scripts/install/lib.sh, then run this
# script — it tells you every place that must agree. No deps beyond bash 3.2
# (no jq) so it runs the same on macOS and CI. Mirrors scripts/check-divisions.sh.
#
# Usage: ./scripts/check-tools.sh

set -euo pipefail
cd "$(dirname "$0")/.."

JSON="tools.json"
errors=0
fail() { echo "ERROR $*"; errors=$((errors + 1)); }

# --- helpers ---------------------------------------------------------------

# Canonical tool keys (kebab) from tools.json: the keys at 4-space indent inside
# the "tools" object. One tool per line keeps the nested "scope"/"detect"/…
# objects off the line start, so only tool keys match.
canonical() {
  awk '/"tools"[[:space:]]*:[[:space:]]*\{/{f=1; next} f' "$JSON" \
    | grep -oE '^    "[a-z0-9-]+"' \
    | sed -E 's/.*"([a-z0-9-]+)".*/\1/' | sort -u
}

# Entries of a single-line bash array  NAME=( ... )  (quoted or bare), one per line.
bash_array() {
  grep -oE "$2=\([^)]*\)" "$1" | head -1 | sed -E "s/^$2=\(//; s/\)\$//" \
    | tr -d '"' | tr ' \t' '\n\n' | grep -E '^[a-z0-9-]+$' | sort -u
}

# --- checks ----------------------------------------------------------------

[[ -f "$JSON" ]] || { echo "ERROR $JSON not found at repo root"; exit 1; }

canon="$(canonical)"

# 1. tools.json keys == ALL_TOOLS in install/lib.sh (exact, both directions).
all_tools="$(bash_array scripts/install/lib.sh ALL_TOOLS)"
missing="$(comm -23 <(echo "$canon") <(echo "$all_tools"))"
extra="$(comm -13 <(echo "$canon") <(echo "$all_tools"))"
[[ -n "$missing" ]] && fail "scripts/install/lib.sh ALL_TOOLS is missing tool(s) in $JSON: $(echo $missing)"
[[ -n "$extra"   ]] && fail "scripts/install/lib.sh ALL_TOOLS has tool(s) not in $JSON: $(echo $extra)"

# 2. Every converter in convert.sh must exist in tools.json (subset; identity
#    tools like claude-code/copilot are install-only, so it's a subset not equal).
conv="$(bash_array scripts/convert.sh valid_tools | grep -v '^all$' || true)"
notin="$(comm -13 <(echo "$canon") <(echo "$conv"))"
[[ -n "$notin" ]] && fail "scripts/convert.sh converts tool(s) absent from $JSON: $(echo $notin)"

# 3. Required fields per entry (each tool is one line). aa converts+installs
#    every listed tool, so every entry must carry format + dest — there is no
#    "half-described" tool. (Renderer coverage is a consumer's concern, derived
#    from `format`; the catalog itself carries no such flag.)
while IFS= read -r t; do
  [[ -n "$t" ]] || continue
  line="$(grep -E "^    \"$t\"[[:space:]]*:" "$JSON")"
  for field in id label kebab format installKind dest; do
    echo "$line" | grep -qE "\"$field\":" || fail "tool '$t' in $JSON is missing \"$field\""
  done
  # installKind is the install MECHANISM (upstream truth), not app state: it must
  # be one of the known kinds so every consumer can branch on it deterministically.
  if echo "$line" | grep -qE '"installKind":'; then
    echo "$line" | grep -qE '"installKind":[[:space:]]*"(per-agent|roster|plugin)"' \
      || fail "tool '$t' in $JSON has an invalid installKind (must be per-agent|roster|plugin)"
  fi
done < <(echo "$canon")

# 4. tools.json must validate against schemas/tools.schema.json.
PYBIN="${PYTHON:-}"
if [[ -z "$PYBIN" ]]; then
  for candidate in python3 python; do
    if command -v "$candidate" >/dev/null 2>&1; then
      PYBIN="$candidate"
      break
    fi
  done
fi
if [[ -n "$PYBIN" ]] && "$PYBIN" -c "import jsonschema" >/dev/null 2>&1; then
  if ! "$PYBIN" - "$JSON" "schemas/tools.schema.json" <<'PYEOF'
import json
import sys

import jsonschema

with open(sys.argv[1], encoding="utf-8") as fh:
    data = json.load(fh)
with open(sys.argv[2], encoding="utf-8") as fh:
    schema = json.load(fh)

errors = sorted(
    jsonschema.Draft7Validator(schema).iter_errors(data),
    key=lambda error: list(error.path),
)
for error in errors[:10]:
    print(f"  {list(error.path)}: {error.message}", file=sys.stderr)
if errors:
    print(f"  {len(errors)} schema error(s)", file=sys.stderr)
    sys.exit(1)
PYEOF
  then
    fail "$JSON does not validate against schemas/tools.schema.json"
  fi
else
  echo "WARN jsonschema/Python not available; skipping schema validation" >&2
fi

# 5. Every renderable tool (a format that convert.py renders, i.e. not
#    identity/roster/plugin) must exist in convert.py's CONVERTERS or aggregate
#    set. check-tools otherwise never reads convert.py, so a tool added to
#    tools.json + lib.sh + convert.sh but NOT to convert.py passes silently.
if [[ -n "$PYBIN" ]]; then
  if ! "$PYBIN" - "scripts" <<'PYEOF'
import sys
sys.path.insert(0, sys.argv[1])
import convert
renderable = set(convert.CONVERTERS) | {"aider", "windsurf", "hermes"}
import json
data = json.load(open("tools.json", encoding="utf-8"))
non_render = {"identity", "aider-conventions", "windsurf-rules",
              "hermes-router-plugin", "omc-plugin"}
missing = [k for k, v in data["tools"].items()
           if v.get("format") not in non_render and k not in renderable]
if missing:
    print(f"  convert.py cannot render: {', '.join(sorted(missing))}", file=sys.stderr)
    sys.exit(1)
PYEOF
  then
    fail "convert.py is missing a renderer for tool(s) listed in $JSON"
  fi
fi

# --- result ----------------------------------------------------------------

count="$(echo "$canon" | grep -c .)"
if [[ $errors -gt 0 ]]; then
  echo ""
  echo "FAILED: $errors tool consistency error(s). $JSON is the source of truth."
  exit 1
fi
echo "PASSED: $count tools consistent across $JSON, install/lib.sh, and convert.sh."
