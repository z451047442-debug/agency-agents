#!/usr/bin/env bash
#
# lib.sh — Shared infrastructure for install.sh and per-tool install modules.
#
# This file is sourced (not executed). It provides:
#   1. Colour / output helpers
#   2. Progress bar + box drawing
#   3. Path resolution (SCRIPT_DIR, REPO_ROOT, INTEGRATIONS)
#   4. Agent directory discovery + selection engine
#   5. Install mechanics (copy, symlink, path override)
#   6. Tool detection
#   7. Interactive wizard (pure-bash TUI)
#   8. Generic uninstall / list-installed / verify-install
#   9. Per-tool dispatch (install_tool, uninstall_tool)
#
# Per-tool install/uninstall functions are defined in separate modules under
# scripts/install/ and are sourced by install.sh after this file.

# ---------------------------------------------------------------------------
# Guard against double-inclusion
# ---------------------------------------------------------------------------
[[ -n "${_AGENCY_INSTALL_LIB_GUARD:-}" ]] && return 0
_AGENCY_INSTALL_LIB_GUARD=1

# ---------------------------------------------------------------------------
# Colours -- only when stdout supports color
# ---------------------------------------------------------------------------
if [[ -t 1 && -z "${NO_COLOR:-}" && "${TERM:-}" != "dumb" ]]; then
  C_GREEN=$'\033[0;32m'
  C_YELLOW=$'\033[1;33m'
  C_RED=$'\033[0;31m'
  C_CYAN=$'\033[0;36m'
  C_BOLD=$'\033[1m'
  C_DIM=$'\033[2m'
  C_RESET=$'\033[0m'
else
  C_GREEN=''; C_YELLOW=''; C_RED=''; C_CYAN=''; C_BOLD=''; C_DIM=''; C_RESET=''
fi

ok()     { printf "${C_GREEN}[OK]${C_RESET}  %s\n" "$*"; }
warn()   { printf "${C_YELLOW}[!!]${C_RESET}  %s\n" "$*"; }
err()    { printf "${C_RED}[ERR]${C_RESET} %s\n" "$*" >&2; }
header() { printf "\n${C_BOLD}%s${C_RESET}\n" "$*"; }
dim()    { printf "${C_DIM}%s${C_RESET}\n" "$*"; }
info()   { printf "[..]  %s\n" "$*"; }

# Progress bar: [=======>    ] 3/8 (tqdm-style)
progress_bar() {
  local current="$1" total="$2" width="${3:-20}" i filled empty
  (( total > 0 )) || return
  filled=$(( width * current / total ))
  empty=$(( width - filled ))
  printf "\r  ["
  for (( i=0; i<filled; i++ )); do printf "="; done
  if (( filled < width )); then printf ">"; (( empty-- )); fi
  for (( i=0; i<empty; i++ )); do printf " "; done
  printf "] %s/%s" "$current" "$total"
  [[ -t 1 ]] || printf "\n"
}

# ---------------------------------------------------------------------------
# Box drawing -- pure ASCII, fixed 52-char wide
#   box_top / box_sep / box_bot -- structural lines
#   box_row <text>             -- content row, right-padded to fit
# ---------------------------------------------------------------------------
BOX_INNER=48   # chars between the two | walls

box_top() { printf "  +"; printf '%0.s-' $(seq 1 $BOX_INNER); printf "+\n"; }
box_bot() { box_top; }
box_sep() { printf "  |"; printf '%0.s-' $(seq 1 $BOX_INNER); printf "|\n"; }
box_row() {
  # Strip ANSI escapes when measuring visible length
  local raw="$1"
  local visible
  visible="$(strip_ansi "$raw")"
  local pad=$(( BOX_INNER - 2 - ${#visible} ))
  if (( pad < 0 )); then pad=0; fi
  printf "  | %s%*s |\n" "$raw" "$pad" ''
}
box_blank() { printf "  |%*s|\n" $BOX_INNER ''; }

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
# _AGENCY_INSTALL_LIB_DIR = scripts/install/
_AGENCY_INSTALL_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# SCRIPT_DIR = scripts/
SCRIPT_DIR="$(cd "$_AGENCY_INSTALL_LIB_DIR/.." && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
INTEGRATIONS="$REPO_ROOT/integrations"

# Shared helpers (get_field, agent_slug, slugify, incr, ANSI + TUI primitives)
# NOTE: scripts/_archive/lib.sh is a runtime dependency of the installer; do not
# delete it without moving these helpers into scripts/_shared or scripts/install.
# shellcheck source=../_archive/lib.sh
. "$SCRIPT_DIR/_archive/lib.sh"

ALL_TOOLS=(claude-code copilot antigravity gemini-cli opencode openclaw cursor aider windsurf qwen kimi codex osaurus hermes oh-my-claudecode dsh)

# Auto-discover all agent category directories (shared logic -- see _discover_dirs.sh)
source "$SCRIPT_DIR/_discover_dirs.sh"
AGENT_DIRS=()
while IFS= read -r d; do
  AGENT_DIRS+=("$d")
done < <(discover_agent_dirs)

# ---------------------------------------------------------------------------
# Selection engine (team / agent / agents-file filtering)
# ---------------------------------------------------------------------------
# Selectable divisions = AGENT_DIRS minus strategy/ (NEXUS docs, not agents).
ALL_DIVISIONS=(
  administration aerospace agriculture automotive beauty construction
  customer-service cybersecurity data-science design education emergency
  energy engineering environmental events fashion finance food-beverage
  forestry game-development gis government healthcare home-lifestyle
  hr infrastructure insurance iot legal libraries
  localization logistics lottery manufacturing marketing media-entertainment
  mining museums nonprofit operations parenting-family
  pets pharma-biotech product project-management publishing quality
  real-estate retail robotics sales spatial-computing
  specialized sports strategy telecom testing thinking-models
  tourism web3
)

FILTER_DIVISIONS=()      # --division
FILTER_AGENTS=()         # --agent
AGENTS_FILE=""           # --agents-file
DRY_RUN=false            # --dry-run
SELECTION_ACTIVE=false   # true once any agent-level filter is applied
_ALLOWED_SLUGS=""        # newline-delimited cache of allowed slugs
_ALLOWED_SLUGS_DSH=""    # normalized (kebab) copy of _ALLOWED_SLUGS for DSH

# division_files <division> -- agent file paths (frontmatter only) in a division.
division_files() {
  local d="$REPO_ROOT/$1" f
  [[ -d "$d" ]] || return 0
  while IFS= read -r -d '' f; do
    is_agent_file "$f" && printf '%s\n' "$f"
  done < <(find "$d" -name "*.md" -type f -print0 2>/dev/null)
}

# division_count <division> -- number of agents in a division.
division_count() { division_files "$1" | grep -c . ; }

# build_selection -- compute the allowed slug set from --division/--agent/--agents-file.
# With no filter flags, SELECTION_ACTIVE stays false (install everything).
build_selection() {
  if [[ ${#FILTER_DIVISIONS[@]} -eq 0 && ${#FILTER_AGENTS[@]} -eq 0 && -z "$AGENTS_FILE" ]]; then
    SELECTION_ACTIVE=false
    return
  fi
  SELECTION_ACTIVE=true
  local slugs="" div f s line
  for div in ${FILTER_DIVISIONS[@]+"${FILTER_DIVISIONS[@]}"}; do
    while IFS= read -r f; do
      s="$(basename "$f" .md)"; [[ -n "$s" ]] && slugs+="$s"$'\n'
    done < <(division_files "$div")
  done
  for s in ${FILTER_AGENTS[@]+"${FILTER_AGENTS[@]}"}; do
    s="${s#agency-}"; slugs+="$(slugify "$s")"$'\n'
  done
  if [[ -n "$AGENTS_FILE" ]]; then
    [[ -f "$AGENTS_FILE" ]] || { err "agents-file not found: $AGENTS_FILE"; exit 1; }
    while IFS= read -r line || [[ -n "$line" ]]; do
      line="${line%%#*}"                              # strip trailing comment
      line="${line#"${line%%[![:space:]]*}"}"; line="${line%"${line##*[![:space:]]}"}"  # trim
      [[ -z "$line" ]] && continue
      line="${line#agency-}"
      slugs+="$(slugify "$line")"$'\n'
    done < "$AGENTS_FILE"
  fi
  _ALLOWED_SLUGS="$(printf '%s' "$slugs" | sort -u | sed '/^$/d')"
  # DSH matches against normalized (kebab) ids, not raw ids.
  _ALLOWED_SLUGS_DSH="$(printf '%s' "$_ALLOWED_SLUGS" | tr '[:upper:]' '[:lower:]' \
    | sed -E 's/[^a-z0-9]+/-/g; s/-{2,}/-/g; s/^-+//; s/-+$//' | sed '/^$/d' | sort -u)"
}

# slug_allowed_dsh <dir-or-name> -- DSH install filter under an active selection.
# Directory basenames are "agency-<norm>"; selection ids are normalized too.
slug_allowed_dsh() {
  $SELECTION_ACTIVE || return 0
  local s="${1#agency-}"
  [[ $'\n'"$_ALLOWED_SLUGS_DSH"$'\n' == *$'\n'"$s"$'\n'* ]]
}

# slug_allowed <slug> -- true if installable under the active selection
# (always true when no filter). Tolerates the antigravity "agency-" prefix.
slug_allowed() {
  $SELECTION_ACTIVE || return 0
  local s="${1#agency-}"
  printf '%s\n' "$_ALLOWED_SLUGS" | grep -qxF "$s"
}

# selected_agent_count -- how many agents the current selection installs.
selected_agent_count() {
  if ! $SELECTION_ACTIVE; then
    local d n=0; for d in "${ALL_DIVISIONS[@]}"; do incr_by n "$(division_count "$d")"; done; echo "$n"
  else
    printf '%s\n' "$_ALLOWED_SLUGS" | grep -c .
  fi
}
incr_by() { printf -v "$1" '%d' "$(( ${!1:-0} + ${2:-0} ))"; }

# selected_agent_count_all -- total agents across all divisions (ignores filter).
selected_agent_count_all() {
  local d n=0; for d in "${ALL_DIVISIONS[@]}"; do incr_by n "$(division_count "$d")"; done; echo "$n"
}

# worker_flags -- re-emit the active selection/mode flags for parallel workers.
worker_flags() {
  local out="" d a
  $USE_LINK && out="$out --link"
  $AUTO_CONVERT || out="$out --no-convert"
  [[ -n "$OVERRIDE_PATH" ]] && out="$out --path $OVERRIDE_PATH"
  for d in ${FILTER_DIVISIONS[@]+"${FILTER_DIVISIONS[@]}"}; do out="$out --division $d"; done
  for a in ${FILTER_AGENTS[@]+"${FILTER_AGENTS[@]}"}; do out="$out --agent $a"; done
  [[ -n "$AGENTS_FILE" ]] && out="$out --agents-file $AGENTS_FILE"
  printf '%s' "$out"
}

# validate_division <name> -- exit on unknown division.
validate_division() {
  local _ad
  for _ad in "${AGENT_DIRS[@]}"; do [[ "$_ad" == "$1" ]] && return 0; done
  err "Unknown division '$1'. Valid: ${AGENT_DIRS[*]}"
  exit 1
}

# ---------------------------------------------------------------------------
# Install mechanics (copy vs symlink, path override, capacity guard)
# ---------------------------------------------------------------------------
USE_LINK=false        # --link
OVERRIDE_PATH=""      # --path (single-destination override)

# install_file <src> <dest> -- copy, or symlink when --link is set.
# Copies through a temp file so an existing destination symlink is replaced
# rather than followed (a planted symlink must not redirect writes).
install_file() {
  local src="$1" target="$2" dest tmp
  if [[ -d "$target" || "$target" == */ ]]; then
    dest="${target%/}/$(basename "$src")"
  else
    dest="$target"
  fi
  if $USE_LINK; then ln -sfn "$src" "$dest"; return 0; fi
  tmp="$(mktemp "${dest}.agency-tmp.XXXXXX")" || return 1
  if ! cp "$src" "$tmp"; then rm -f "$tmp"; return 1; fi
  chmod 0644 "$tmp" 2>/dev/null || true
  if ! mv -f "$tmp" "$dest"; then rm -f "$tmp"; return 1; fi
}

# resolve_dest <tool> <default> -- --path > $ENV_VAR > default.
resolve_dest() {
  local tool="$1" def="$2" var=""
  [[ -n "$OVERRIDE_PATH" ]] && { printf '%s' "$OVERRIDE_PATH"; return; }
  case "$tool" in
    claude-code) var="CLAUDE_CONFIG_DIR" ;;
    copilot)     var="COPILOT_AGENT_DIR" ;;
    cursor)      var="CURSOR_RULES_DIR" ;;
    gemini-cli)  var="GEMINI_AGENTS_DIR" ;;
    opencode)    var="OPENCODE_AGENTS_DIR" ;;
    openclaw)    var="OPENCLAW_DIR" ;;
    qwen)        var="QWEN_AGENTS_DIR" ;;
    codex)       var="CODEX_AGENTS_DIR" ;;
    osaurus)     var="OSAURUS_SKILLS_DIR" ;;
    hermes)      var="HERMES_PLUGIN_DIR" ;;
    dsh)         var="" ;;
  esac
  if [[ -n "$var" && -n "${!var:-}" ]]; then printf '%s' "${!var}"; else printf '%s' "$def"; fi
}

# resolve_tool_path <tool> -- best-effort binary path for the detection UI.
resolve_tool_path() {
  local bin=""
  case "$1" in
    claude-code) bin="claude" ;; copilot) bin="code" ;; gemini-cli) bin="gemini" ;;
    opencode) bin="opencode" ;; openclaw) bin="openclaw" ;; cursor) bin="cursor" ;;
    aider) bin="aider" ;; windsurf) bin="windsurf" ;; qwen) bin="qwen" ;;
    kimi) bin="kimi" ;; codex) bin="codex" ;; antigravity) bin="" ;;
    osaurus) bin="osaurus" ;; hermes) bin="hermes" ;;
    dsh) bin="dsh" ;;
  esac
  [[ -n "$bin" ]] && command -v "$bin" 2>/dev/null
}

# hermes_home_dir -- home directory for Hermes configuration.
hermes_home_dir() { echo "${HERMES_HOME:-${HOME}/.hermes}"; }

# dsh_default_dir [root] -- default DSH skill root derived from tools.json dest
# (strip "/{slug}/SKILL.md"), so the tools.json contract stays the single source
# of truth. Parsed with Python (the repo's canonical installer language) so it is
# robust to JSON formatting; fails loudly if it cannot be derived rather than
# silently installing somewhere DSH will not scan.
dsh_default_dir() {
  local root="${1:-$REPO_ROOT}"
  local py="${PYTHON:-}"
  if [[ -z "$py" ]]; then
    local c; for c in python3 python; do command -v "$c" >/dev/null 2>&1 && { py="$c"; break; }; done
  fi
  if [[ -z "$py" ]]; then err "dsh: no Python interpreter to read tools.json dest"; return 1; fi
  local base
  base="$("$py" - "$root/tools.json" <<'PY'
import json, sys
try:
    t = json.load(open(sys.argv[1], encoding="utf-8"))["tools"]["dsh"]["dest"]["user"][0]
except Exception:
    sys.exit(1)
sys.stdout.write(t.split("{slug}")[0].rstrip("/"))
PY
)"
  if [[ -z "$base" ]]; then err "dsh: cannot derive dest from $root/tools.json"; return 1; fi
  printf '%s/%s' "$HOME" "$base"
}

dsh_dir() {
  if [[ -n "$OVERRIDE_PATH" ]]; then printf '%s' "$OVERRIDE_PATH"; return; fi
  local home="${DSH_HOME:-}"
  home="${home#"${home%%[![:space:]]*}"}"; home="${home%"${home##*[![:space:]]}"}"
  if [[ -z "$home" ]]; then dsh_default_dir; return; fi
  if [[ "$home" == "~" ]]; then home="$HOME"; elif [[ "$home" == "~/"* || "$home" == "~\\"* ]]; then home="$HOME/${home:2}"; fi
  printf '%s' "${home%/}/skills"
}

# ensure_converted <tool> -- auto-run convert.sh if a converted tool's output
# is missing (absorbs #426). No-op for source tools and when --no-convert.
ensure_converted() {
  local tool="$1"
  $AUTO_CONVERT || return 0
  case "$tool" in claude-code|copilot) return 0 ;; esac
  local d="$INTEGRATIONS/$tool"
  if [[ ! -d "$d" ]] || [[ -z "$(find "$d" -type f 2>/dev/null | head -1)" ]]; then
    warn "$tool: integration files missing -- running convert.sh --tool $tool"
    "$SCRIPT_DIR/convert.sh" --tool "$tool" >/dev/null 2>&1 \
      && ok "$tool: generated integration files" \
      || err "$tool: convert.sh failed; run it manually"
  fi
}
AUTO_CONVERT=true     # --no-convert disables

# Per-tool soft capacity (opencode silently drops past ~119 -- upstream #27988).
tool_cap() { case "$1" in opencode) echo 119 ;; *) echo 0 ;; esac; }

# capacity_warn <tool> <count> -- warn if a tool can't register this many.
capacity_warn() {
  local cap; cap="$(tool_cap "$1")"
  if [[ "$cap" -gt 0 && "$2" -gt "$cap" ]]; then
    warn "$1: registers only ~$cap agents (upstream bug anomalyco/opencode#27988)."
    warn "      You selected $2 -- ~$(( $2 - cap )) won't load. Narrow with --division to fix."
  fi
}

# do_list <what> -- print tools/teams/agents and exit.
do_list() {
  case "$1" in
    tools)
      printf '%s\n' "${ALL_TOOLS[@]}" ;;
    teams|divisions)
      local d; for d in "${ALL_DIVISIONS[@]}"; do printf '%-22s %3s agents\n' "$d" "$(division_count "$d")"; done ;;
    agents)
      local d f; for d in "${ALL_DIVISIONS[@]}"; do
        while IFS= read -r f; do printf '%-20s %s\n' "$d" "$(agent_slug "$f")"; done < <(division_files "$d")
      done ;;
    *)
      echo "Tools (${#ALL_TOOLS[@]}):"; printf '  %s\n' "${ALL_TOOLS[@]}"; echo
      echo "Teams (${#ALL_DIVISIONS[@]}):"
      local d; for d in "${ALL_DIVISIONS[@]}"; do printf '  %-22s %3s agents\n' "$d" "$(division_count "$d")"; done ;;
  esac
}

# ---------------------------------------------------------------------------
# Preflight
# ---------------------------------------------------------------------------
check_integrations() {
  if [[ ! -d "$INTEGRATIONS" ]]; then
    err "integrations/ not found. Run ./scripts/convert.sh first."
    exit 1
  fi
}

# ---------------------------------------------------------------------------
# Tool detection
# ---------------------------------------------------------------------------
detect_claude_code() { [[ -d "${HOME}/.claude" ]]; }
detect_copilot()      { command -v code >/dev/null 2>&1 || [[ -d "${HOME}/.github" || -d "${HOME}/.copilot" ]]; }
detect_antigravity()  { [[ -d "${HOME}/.gemini/antigravity/skills" ]]; }
detect_gemini_cli()   { command -v gemini >/dev/null 2>&1 || [[ -d "${HOME}/.gemini" ]]; }
detect_cursor()       { command -v cursor >/dev/null 2>&1 || [[ -d "${HOME}/.cursor" ]]; }
detect_opencode()     { command -v opencode >/dev/null 2>&1 || [[ -d "${HOME}/.config/opencode" ]]; }
detect_aider()        { command -v aider >/dev/null 2>&1; }
detect_openclaw()     { command -v openclaw >/dev/null 2>&1 || [[ -d "${HOME}/.openclaw" ]]; }
detect_windsurf()     { command -v windsurf >/dev/null 2>&1 || [[ -d "${HOME}/.codeium" ]]; }
detect_qwen()         { command -v qwen >/dev/null 2>&1 || [[ -d "${HOME}/.qwen" ]]; }
detect_kimi()         { command -v kimi >/dev/null 2>&1; }
detect_codex()        { command -v codex >/dev/null 2>&1 || [[ -d "${HOME}/.codex" ]]; }
detect_osaurus()      { command -v osaurus >/dev/null 2>&1 || [[ -d "${HOME}/.osaurus" ]]; }
detect_hermes()       { command -v hermes >/dev/null 2>&1 || [[ -d "${HERMES_HOME:-${HOME}/.hermes}" ]]; }
detect_dsh()          { command -v dsh >/dev/null 2>&1 || [[ -d "${DSH_HOME:-${HOME}/.dsh}" ]]; }

is_detected() {
  case "$1" in
    claude-code) detect_claude_code ;;
    copilot)     detect_copilot     ;;
    antigravity) detect_antigravity ;;
    gemini-cli)  detect_gemini_cli  ;;
    opencode)    detect_opencode    ;;
    openclaw)    detect_openclaw    ;;
    cursor)      detect_cursor      ;;
    aider)       detect_aider       ;;
    windsurf)    detect_windsurf    ;;
    qwen)        detect_qwen        ;;
    kimi)        detect_kimi        ;;
    codex)       detect_codex       ;;
    osaurus)     detect_osaurus     ;;
    hermes)      detect_hermes      ;;
    dsh)         detect_dsh         ;;
    *)           return 1 ;;
  esac
}

# Fixed-width labels: name (14) + detail (24) = 38 visible chars
tool_label() {
  case "$1" in
    claude-code) printf "%-14s  %s" "Claude Code"  "(claude.ai/code)"        ;;
    copilot)     printf "%-14s  %s" "Copilot"      "(~/.github + ~/.copilot)" ;;
    antigravity) printf "%-14s  %s" "Antigravity"  "(~/.gemini/antigravity)" ;;
    gemini-cli)  printf "%-14s  %s" "Gemini CLI"   "(~/.gemini/agents)"      ;;
    opencode)    printf "%-14s  %s" "OpenCode"     "(opencode.ai)"           ;;
    openclaw)    printf "%-14s  %s" "OpenClaw"     "(~/.openclaw/agency-agents)" ;;
    cursor)      printf "%-14s  %s" "Cursor"       "(.cursor/rules)"         ;;
    aider)       printf "%-14s  %s" "Aider"        "(CONVENTIONS.md)"        ;;
    windsurf)    printf "%-14s  %s" "Windsurf"     "(.windsurfrules)"        ;;
    qwen)        printf "%-14s  %s" "Qwen Code"    "(~/.qwen/agents)"        ;;
    kimi)        printf "%-14s  %s" "Kimi Code"    "(~/.config/kimi/agents)" ;;
    codex)       printf "%-14s  %s" "Codex"        "(~/.codex/agents)"       ;;
    osaurus)     printf "%-14s  %s" "Osaurus"      "(~/.osaurus/skills)"     ;;
    hermes)      printf "%-14s  %s" "Hermes"       "(~/.hermes/plugins)"     ;;
    dsh)         printf "%-14s  %s" "DeepSeek Harness" "(~/.dsh/skills)"     ;;
    oh-my-claudecode) printf "%-14s  %s" "OMC"     "(~/.claude)"             ;;
  esac
}

tool_simple_name() {
  case "$1" in
    claude-code) echo "Claude Code";; copilot) echo "Copilot";; antigravity) echo "Antigravity";;
    gemini-cli) echo "Gemini CLI";; opencode) echo "OpenCode";; openclaw) echo "OpenClaw";;
    cursor) echo "Cursor";; aider) echo "Aider";; windsurf) echo "Windsurf";;
    qwen) echo "Qwen Code";; kimi) echo "Kimi Code";; codex) echo "Codex";; osaurus) echo "Osaurus";;
    hermes) echo "Hermes";; dsh) echo "DeepSeek Harness";; *) echo "$1";;
  esac
}

# ---------------------------------------------------------------------------
# Interactive selector
# ---------------------------------------------------------------------------
# Interactive wizard (pure-bash TUI):  Tools -> Teams -> Review -> install
# Uses lib.sh primitives (tui_begin/read_key/draw_frame). Falls back to the
# legacy auto-detect path when there is no TTY.

# Persistent selection state across screens.
TOOL_SEL=()      # 1/0 per ALL_TOOLS
TEAM_SEL=()      # 1/0 per ALL_DIVISIONS

# division_emoji <div> -- a glyph for the team list (unicode only).
division_emoji() {
  if ! supports_unicode; then printf '*'; return; fi
  case "$1" in
    academic) printf '📚';; design) printf '🎨';; engineering) printf '💻';;
    finance) printf '💵';; game-development) printf '🎮';; gis) printf '🌍';; marketing) printf '📢';;
    paid-media) printf '💰';; product) printf '📊';; project-management) printf '🎬';;
    sales) printf '💼';; security) printf '🔒';; spatial-computing) printf '🥽';;
    specialized) printf '🎯';; support) printf '🛟';; testing) printf '🧪';; *) printf '•';;
  esac
}

# Generic multi-select. Inputs (globals): OPT_LABEL[], OPT_SEL[];
# SEL_TITLE, SEL_HINT, SEL_SUMMARY_FN, SEL_NAV, SEL_WARN_FN.
# Mutates OPT_SEL[]; sets SEL_RESULT = next|back|quit.
selector() {
  local n=${#OPT_LABEL[@]} cur=0 top=0 query="" searching=false key i idx vn rows W
  rows=$(( $(term_rows) - 9 )); (( rows < 3 )) && rows=3
  while true; do
    local view=() qlc
    qlc="$(printf '%s' "$query" | tr '[:upper:]' '[:lower:]')"
    for (( i=0; i<n; i++ )); do
      if [[ -z "$query" || "$(printf '%s' "${OPT_LABEL[$i]}" | tr '[:upper:]' '[:lower:]')" == *"$qlc"* ]]; then
        view+=("$i")
      fi
    done
    vn=${#view[@]}
    (( cur>=vn )) && cur=$(( vn>0 ? vn-1 : 0 ))
    (( cur<top )) && top=$cur
    (( cur>=top+rows )) && top=$(( cur-rows+1 ))
    W=$(( $(term_cols) - 4 )); (( W>74 )) && W=74; (( W<40 )) && W=40
    local buf="" hlen=$(( W - ${#SEL_TITLE} - 5 )); (( hlen<1 )) && hlen=1
    buf+="  ${C_BOLD}${C_CYAN}${BX_TL}${BX_H}${BX_H} ${SEL_TITLE} $(repeat "$BX_H" "$hlen")${BX_TR}${C_RESET}"$'\n'
    buf+="  ${C_DIM}${SEL_HINT}${C_RESET}"$'\n\n'
    (( vn==0 )) && buf+="   ${C_DIM}(no matches)${C_RESET}"$'\n'
    for (( i=top; i<top+rows && i<vn; i++ )); do
      idx=${view[$i]}
      local mark cg label="${OPT_LABEL[$idx]}"
      [[ "${OPT_SEL[$idx]}" == 1 ]] && mark="${C_GREEN}${GLYPH_ON}${C_RESET}" || mark="${C_DIM}·${C_RESET}"
      if (( i==cur )); then cg="${C_CYAN}${GLYPH_CUR}${C_RESET}"; label="${C_BOLD}${label}${C_RESET}"; else cg=" "; fi
      buf+="   $cg [$mark] $label"$'\n'
    done
    local shown=$(( vn<rows ? vn : rows )); for (( i=shown; i<rows; i++ )); do buf+=$'\n'; done
    # Consistent footer: summary -> nav -> warnings (-> search line)
    buf+=$'\n'"  ${C_BOLD}$("$SEL_SUMMARY_FN")${C_RESET}"$'\n'
    buf+="  ${C_DIM}${SEL_NAV}${C_RESET}"$'\n'
    local _w; _w="$("$SEL_WARN_FN")"; [[ -n "$_w" ]] && buf+="  ${C_YELLOW}${_w}${C_RESET}"$'\n'
    if $searching; then buf+="  ${C_CYAN}search:${C_RESET} ${query}_"$'\n'
    elif [[ -n "$query" ]]; then buf+="  ${C_CYAN}/${query}${C_RESET}  ${C_DIM}(esc clears)${C_RESET}"$'\n'; fi
    draw_frame "$buf"

    key="$(read_key)"
    if $searching; then
      case "$key" in
        ENTER) searching=false ;;
        ESC)   query=""; searching=false ;;
        BACKSPACE) query="${query%?}" ;;
        *) [[ ${#key} -eq 1 ]] && query="$query$key" ;;
      esac
      continue
    fi
    case "$key" in
      UP|k)        (( cur>0 ))    && cur=$(( cur-1 )) ;;
      DOWN|j)      (( cur<vn-1 )) && cur=$(( cur+1 )) ;;
      SPACE)       (( vn>0 )) && { idx=${view[$cur]}; OPT_SEL[$idx]=$(( 1 - ${OPT_SEL[$idx]} )); } ;;
      a|A)         for (( i=0; i<n; i++ )); do OPT_SEL[$i]=1; done ;;
      n|N)         for (( i=0; i<n; i++ )); do OPT_SEL[$i]=0; done ;;
      /)           searching=true ;;
      ENTER|RIGHT) SEL_RESULT=next; return ;;
      LEFT)        SEL_RESULT=back; return ;;
      ESC)         [[ -n "$query" ]] && query="" || { SEL_RESULT=back; return; } ;;
      q|Q)         SEL_RESULT=quit; return ;;
      EOF)         SEL_RESULT=quit; return ;;
    esac
  done
}

# --- Screen: Tools ---
_no_warn() { :; }
_tools_summary() {
  local i c=0; for (( i=0; i<${#OPT_SEL[@]}; i++ )); do [[ "${OPT_SEL[$i]}" == 1 ]] && c=$(( c+1 )); done
  printf '%s of %s tools selected' "$c" "${#OPT_SEL[@]}"
}
screen_tools() {
  OPT_LABEL=(); OPT_SEL=()
  local i det path label
  for (( i=0; i<${#ALL_TOOLS[@]}; i++ )); do
    local t="${ALL_TOOLS[$i]}"
    path="$(resolve_tool_path "$t" 2>/dev/null || true)"
    if is_detected "$t" 2>/dev/null; then det="${C_GREEN}${GLYPH_DET}${C_RESET}"; else det="${C_DIM}${GLYPH_OFF}${C_RESET}"; fi
    label="$(printf '%s %-13s %s' "$det" "$(tool_simple_name "$t")" "${C_DIM}${path:-not found}${C_RESET}")"
    OPT_LABEL+=("$label"); OPT_SEL+=("${TOOL_SEL[$i]:-0}")
  done
  SEL_TITLE="The Agency · Installer  --  1/3 · Tools"
  SEL_HINT="Pick where to install.  ${GLYPH_DET} = detected on this machine."
  SEL_SUMMARY_FN=_tools_summary
  SEL_NAV="space toggle · a all · n none · / search · enter next · q quit"
  SEL_WARN_FN=_no_warn
  selector
  for (( i=0; i<${#OPT_SEL[@]}; i++ )); do TOOL_SEL[$i]="${OPT_SEL[$i]}"; done
}

# --- Screen: Teams ---
_teams_agents() {
  local i c=0 d
  for (( i=0; i<${#ALL_DIVISIONS[@]}; i++ )); do
    [[ "${OPT_SEL[$i]}" == 1 ]] && { d="${ALL_DIVISIONS[$i]}"; c=$(( c + ${TEAM_COUNTS[$i]} )); }
  done
  echo "$c"
}
_teams_summary() {
  local sel=0 i a; a="$(_teams_agents)"
  for (( i=0; i<${#OPT_SEL[@]}; i++ )); do [[ "${OPT_SEL[$i]}" == 1 ]] && sel=$(( sel+1 )); done
  printf '%s agents · %s of %s teams' "$a" "$sel" "${#OPT_SEL[@]}"
}
_teams_warn() {
  local a cap; a="$(_teams_agents)"; cap="$(tool_cap opencode)"
  if _opencode_selected && [[ "$a" -gt "$cap" ]]; then
    printf "⚠ OpenCode registers ~%s; ~%s of %s won't load (#27988)" "$cap" "$(( a - cap ))" "$a"
  fi
}
_opencode_selected() {
  local i; for (( i=0; i<${#TOOL_SEL[@]}; i++ )); do
    [[ "${ALL_TOOLS[$i]}" == "opencode" && "${TOOL_SEL[$i]}" == 1 ]] && return 0
  done; return 1
}
screen_teams() {
  OPT_LABEL=(); OPT_SEL=()
  local i
  for (( i=0; i<${#ALL_DIVISIONS[@]}; i++ )); do
    local d="${ALL_DIVISIONS[$i]}"
    OPT_LABEL+=("$(printf '%s %-20s %s' "$(division_emoji "$d")" "$d" "${C_DIM}${TEAM_COUNTS[$i]} agents${C_RESET}")")
    OPT_SEL+=("${TEAM_SEL[$i]:-1}")
  done
  SEL_TITLE="The Agency · Installer  --  2/3 · Teams"
  SEL_HINT="Pick which teams to install.  Fewer teams keeps OpenCode under its limit."
  SEL_SUMMARY_FN=_teams_summary
  SEL_NAV="space toggle · a all · n none · / search · enter next · ← back · q quit"
  SEL_WARN_FN=_teams_warn
  selector
  for (( i=0; i<${#OPT_SEL[@]}; i++ )); do TEAM_SEL[$i]="${OPT_SEL[$i]}"; done
}

# --- Screen: Review ---
REVIEW_RESULT=""
# grid_2col <cellwidth> <items...> -- lay items out in two column-major columns
# (left column filled top-to-bottom first). Plain text cells (no ANSI) so the
# width padding stays correct.
grid_2col() {
  local w="$1"; shift
  local n=$# r rows left right out=""
  (( n==0 )) && { printf '     %snone%s\n' "$C_DIM" "$C_RESET"; return; }
  local items=("$@")
  rows=$(( (n + 1) / 2 ))
  for (( r=0; r<rows; r++ )); do
    left="${items[$r]}"
    right="${items[$(( r + rows ))]:-}"
    if [[ -n "$right" ]]; then out+="$(printf '     %-*s  %s' "$w" "$left" "$right")"$'\n'
    else out+="     $left"$'\n'; fi
  done
  printf '%s' "$out"
}

screen_review() {
  local tools=() teams=() i agents
  for (( i=0; i<${#TOOL_SEL[@]}; i++ )); do [[ "${TOOL_SEL[$i]}" == 1 ]] && tools+=("$(tool_simple_name "${ALL_TOOLS[$i]}")"); done
  for (( i=0; i<${#TEAM_SEL[@]}; i++ )); do [[ "${TEAM_SEL[$i]}" == 1 ]] && teams+=("${ALL_DIVISIONS[$i]}"); done
  agents=0; for (( i=0; i<${#TEAM_SEL[@]}; i++ )); do [[ "${TEAM_SEL[$i]}" == 1 ]] && agents=$(( agents + ${TEAM_COUNTS[$i]} )); done
  local cur=0   # 0=Install 1=mode toggle
  while true; do
    local buf="" m
    # pager
    buf+="  ${C_BOLD}${C_CYAN}${BX_TL}${BX_H}${BX_H} The Agency · Installer  --  3/3 · Review $(repeat "$BX_H" 28)${BX_TR}${C_RESET}"$'\n'
    # description
    buf+="  ${C_DIM}Confirm your selection, then install.${C_RESET}"$'\n\n'
    # content: the selections + the mode toggle
    buf+="   ${C_BOLD}Tools${C_RESET} ${C_DIM}(${#tools[@]})${C_RESET}"$'\n'
    buf+="$(grid_2col 16 ${tools[@]+"${tools[@]}"})"$'\n'
    buf+="   ${C_BOLD}Teams${C_RESET} ${C_DIM}(${#teams[@]})${C_RESET}"$'\n'
    buf+="$(grid_2col 20 ${teams[@]+"${teams[@]}"})"$'\n\n'
    $USE_LINK && m="symlink" || m="copy"
    if (( cur==1 )); then buf+="   ${C_CYAN}${GLYPH_CUR}${C_RESET} Mode: ${C_BOLD}${m}${C_RESET}  ${C_DIM}(space toggles copy/symlink)${C_RESET}"$'\n'
    else buf+="     Mode: ${m}  ${C_DIM}(space toggles copy/symlink)${C_RESET}"$'\n'; fi
    buf+=$'\n'
    # summary
    buf+="  ${C_BOLD}Installing ${agents} agents · ${#teams[@]} teams · ${#tools[@]} tools${C_RESET}"$'\n'
    # navigation (Install is the action cursor target)
    if (( cur==0 )); then buf+="  ${C_CYAN}${GLYPH_CUR}${C_RESET} ${C_BOLD}${C_GREEN}Install${C_RESET}   ${C_DIM}↑/↓ move · enter install · ← back · q quit${C_RESET}"$'\n'
    else buf+="    ${C_GREEN}Install${C_RESET}   ${C_DIM}↑/↓ move · space toggle mode · ← back · q quit${C_RESET}"$'\n'; fi
    # warnings
    local cap; cap="$(tool_cap opencode)"
    if printf '%s\n' "${tools[@]}" | grep -qx "OpenCode" && [[ "$agents" -gt "$cap" ]]; then
      buf+="  ${C_YELLOW}⚠ OpenCode registers ~${cap}; ~$(( agents - cap )) of ${agents} won't load (#27988)${C_RESET}"$'\n'
    fi
    draw_frame "$buf"
    local key; key="$(read_key)"
    case "$key" in
      UP|DOWN|k|j|TAB) cur=$(( 1 - cur )) ;;
      SPACE) (( cur==1 )) && { $USE_LINK && USE_LINK=false || USE_LINK=true; } ;;
      ENTER) if (( cur==0 )); then REVIEW_RESULT=install; return; fi ;;
      LEFT)  REVIEW_RESULT=back; return ;;
      q|Q|EOF) REVIEW_RESULT=quit; return ;;
    esac
  done
}

# interactive_wizard -- drive the three screens; commit to SELECTED_TOOLS /
# FILTER_DIVISIONS / USE_LINK. Returns 1 if no TTY (caller falls back).
interactive_wizard() {
  init_ansi
  TEAM_COUNTS=(); local i
  for (( i=0; i<${#ALL_DIVISIONS[@]}; i++ )); do TEAM_COUNTS+=("$(division_count "${ALL_DIVISIONS[$i]}")"); done
  # seed defaults: tools = detected, teams = all
  TOOL_SEL=(); for (( i=0; i<${#ALL_TOOLS[@]}; i++ )); do is_detected "${ALL_TOOLS[$i]}" 2>/dev/null && TOOL_SEL+=(1) || TOOL_SEL+=(0); done
  TEAM_SEL=(); for (( i=0; i<${#ALL_DIVISIONS[@]}; i++ )); do TEAM_SEL+=(1); done

  tui_begin || return 1
  local screen=tools
  while true; do
    case "$screen" in
      tools)  screen_tools;  case "$SEL_RESULT" in next) screen=teams;; quit) tui_end; exit 0;; esac ;;
      teams)  screen_teams;  case "$SEL_RESULT" in next) screen=review;; back) screen=tools;; quit) tui_end; exit 0;; esac ;;
      review) screen_review; case "$REVIEW_RESULT" in install) break;; back) screen=teams;; quit) tui_end; exit 0;; esac ;;
    esac
  done
  tui_end

  # commit
  SELECTED_TOOLS=()
  for (( i=0; i<${#TOOL_SEL[@]}; i++ )); do [[ "${TOOL_SEL[$i]}" == 1 ]] && SELECTED_TOOLS+=("${ALL_TOOLS[$i]}"); done
  FILTER_DIVISIONS=()
  local all=1
  for (( i=0; i<${#TEAM_SEL[@]}; i++ )); do [[ "${TEAM_SEL[$i]}" == 1 ]] || all=0; done
  if [[ "$all" == 0 ]]; then
    for (( i=0; i<${#TEAM_SEL[@]}; i++ )); do [[ "${TEAM_SEL[$i]}" == 1 ]] && FILTER_DIVISIONS+=("${ALL_DIVISIONS[$i]}"); done
  fi
  build_selection
  return 0
}

# ---------------------------------------------------------------------------
# Generic uninstall + tool-specific dispatch
# ---------------------------------------------------------------------------

# Global for single-agent uninstall (set by main() from --agent flag).
single_agent=""

# All agent ids from AGENTS.json (filename stems). Used as the ownership
# allow-list so uninstall never deletes user files.
expected_agent_slugs() {
  grep -o '"id"[[:space:]]*:[[:space:]]*"[^"]*"' "$REPO_ROOT/AGENTS.json" 2>/dev/null \
    | sed -E 's/.*"([^"]*)"$/\1/' | sort -u || true
}

# dsh_norm <id> -- mirror Python _shared.slug.dsh_skill_name for DSH kebab names.
dsh_norm() {
  local s; s="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  s="$(printf '%s' "$s" | sed -E 's/[^a-z0-9]+/-/g; s/-{2,}/-/g; s/^-+//; s/-+$//')"
  printf '%s' "$s"
}

# expected_dsh_slugs -- normalized agent ids (source: AGENTS.json), the DSH
# ownership allow-list. Mirrors uninstall_scoped's principle: never derive the
# allow-list from generated files (they can be cleaned independently).
# One pipeline (no per-id forks): Git Bash fork cost makes 1402 dsh_norm calls
# take minutes; tr+sed handle the whole list in one pass.
expected_dsh_slugs() {
  expected_agent_slugs \
    | tr '[:upper:]' '[:lower:]' \
    | sed -E 's/[^a-z0-9]+/-/g; s/-{2,}/-/g; s/^-+//; s/-+$//' \
    | sed '/^$/d' | sort -u
}

# owned_count_dsh <dest> -- count agency-<norm>/SKILL.md present.
owned_count_dsh() {
  local dest="$1" n=0 slug raw
  [[ -d "$dest" ]] || { echo 0; return; }
  raw="$(expected_dsh_slugs)"
  while IFS= read -r slug; do
    [[ -z "$slug" ]] && continue
    [[ -f "$dest/agency-$slug/SKILL.md" ]] && incr n
  done <<< "$raw"
  echo "$n"
}

# verify_dsh <dest> -- semantic verification (name==dir, kebab, description,
# body) delegated to Python so it matches install.py exactly. Uses a resolved
# interpreter (PYBIN), never a hard-coded python3. Honors an active selection:
# only the selected normalized slugs are expected (fixes subset false-negative).
verify_dsh() {
  local dest="$1"
  [[ -d "$dest" ]] || { err "dsh: $dest missing"; return 1; }
  local py="${PYTHON:-}"
  if [[ -z "$py" ]]; then
    local c; for c in python3 python; do command -v "$c" >/dev/null 2>&1 && { py="$c"; break; }; done
  fi
  if [[ -z "$py" ]]; then err "dsh: no Python interpreter (set PYTHON) for semantic verify"; return 1; fi
  local expected
  if $SELECTION_ACTIVE; then
    expected="$(comm -12 \
      <(printf '%s\n' "$_ALLOWED_SLUGS_DSH" | sort -u) \
      <(printf '%s' "$(expected_dsh_slugs)" | sort -u))"
  else
    expected="$(expected_dsh_slugs)"
  fi
  local tmpf; tmpf="$(mktemp)"
  printf '%s' "$expected" > "$tmpf"
  "$py" - "$dest" "$SCRIPT_DIR" "$tmpf" <<'PYEOF'
import sys, pathlib
sys.path.insert(0, sys.argv[2])
from _shared.frontmatter import get_field, get_frontmatter_text, get_body
from _shared.slug import DSH_SKILL_NAME_RE
dest = pathlib.Path(sys.argv[1])
expected = [l.strip() for l in open(sys.argv[3], encoding="utf-8") if l.strip()]
bad = []
for slug in expected:
    f = dest / f"agency-{slug}" / "SKILL.md"
    if not f.is_file():
        bad.append(f"agency-{slug}: missing SKILL.md"); continue
    text = f.read_text("utf-8")
    if not text.startswith("---"):
        bad.append(f"agency-{slug}: no frontmatter"); continue
    fm = get_frontmatter_text(text)
    nm = get_field("name", fm); ds = get_field("description", fm)
    if nm != f"agency-{slug}": bad.append(f"agency-{slug}: name {nm!r} != dir")
    elif not DSH_SKILL_NAME_RE.fullmatch(nm): bad.append(f"agency-{slug}: illegal name")
    if not ds: bad.append(f"agency-{slug}: empty description")
    if not get_body(text).strip(): bad.append(f"agency-{slug}: empty body")
for b in bad[:10]: print(f"  {b}", file=sys.stderr)
print(f"  dsh: {len(expected)-len(bad)}/{len(expected)} skills semantic-OK", file=sys.stderr)
sys.exit(1 if bad else 0)
PYEOF
  local rc=$?
  rm -f "$tmpf"
  return $rc
}

# uninstall_dsh -- remove only SKILL.md we wrote, then rmdir empty dirs.
# Never rmtree (a DSH skill dir is a user resource base).
uninstall_dsh() {
  local dest; dest="$(dsh_dir)"
  [[ -d "$dest" ]] || { info "dsh: nothing to uninstall"; return 0; }
  local count=0 slug s slugs
  if [[ -n "$single_agent" ]]; then
    s="$(dsh_norm "${single_agent#agency-}")"
    if ! expected_dsh_slugs | grep -qxF "$s"; then
      info "dsh: agent '$single_agent' not installed"; return 0
    fi
    slugs="$s"
  elif $SELECTION_ACTIVE; then
    slugs="$(comm -12 \
      <(printf '%s\n' "$_ALLOWED_SLUGS_DSH" | sort -u) \
      <(printf '%s' "$(expected_dsh_slugs)" | sort -u))"
  else
    slugs="$(expected_dsh_slugs)"
  fi
  while IFS= read -r slug; do
    [[ -z "$slug" ]] && continue
    local dir="$dest/agency-$slug"
    if [[ -f "$dir/SKILL.md" ]]; then rm -f "$dir/SKILL.md"; incr count; fi
    if [[ -d "$dir" ]] && ! rmdir "$dir" 2>/dev/null; then
      warn "dsh: keeping non-empty skill dir $dir"
    fi
  done <<< "$slugs"
  ok "dsh: removed $count entries from $dest"
}

# uninstall_scoped <label> <dest> <prefix> <suffix>
# suffix: .md/.toml/.yaml/.mdc or "dir". Deletes only exact owned paths.
uninstall_scoped() {
  local label="$1" dest="$2" prefix="${3:-}" suffix="${4:-.md}"
  local count=0 slug requested s slugs expected
  [[ -d "$dest" ]] || { info "$label: nothing to uninstall"; return 0; }

  expected="$(expected_agent_slugs)"
  if [[ -n "$single_agent" ]]; then
    requested="${single_agent#agency-}"
    if ! printf '%s\n' "$expected" | grep -qxF "$requested"; then
      info "$label: agent '$single_agent' not installed"
      return 0
    fi
    slugs="$requested"
  elif $SELECTION_ACTIVE; then
    # Selection can name arbitrary files (--agent/--agents-file/--division).
    # Intersect with the AGENTS.json allow-list so uninstall never deletes
    # files that this project does not own.
    slugs="$(comm -12 \
      <(printf '%s\n' "$_ALLOWED_SLUGS" | sort -u) \
      <(printf '%s\n' "$expected" | sort -u))"
  else
    slugs="$expected"
  fi

  while IFS= read -r slug; do
    [[ -z "$slug" ]] && continue
    # Defense in depth: ids from AGENTS.json are path components.
    [[ "$slug" =~ ^[a-z0-9_][a-z0-9_-]*$ ]] || continue
    s="${prefix}${slug}"
    if [[ "$suffix" == "dir" ]]; then
      if [[ -d "$dest/$s" ]]; then rm -rf "$dest/$s"; incr count; fi
    else
      if [[ -f "$dest/$s$suffix" ]]; then rm -f "$dest/$s$suffix"; incr count; fi
    fi
  done <<< "$slugs"
  ok "$label: removed $count entries from $dest"
}

# uninstall_roster <label> <file> -- combined-file tools (aider/windsurf).
# Only removes files carrying the convert.py ownership marker, so a
# user-authored CONVENTIONS.md / .windsurfrules is never deleted.
uninstall_roster() {
  local label="$1" target="$2"
  if [[ ! -f "$target" ]]; then info "$label: not installed"; return 0; fi
  if [[ -n "$single_agent" ]] || $SELECTION_ACTIVE; then
    warn "$label: single-file roster; --agent/--division filters are not supported"
    return 0
  fi
  if ! head -n 15 "$target" | grep -qF "Generated by scripts/convert.py"; then
    warn "$label: refusing to remove $(basename "$target") (not generated by The Agency)"
    return 0
  fi
  rm -f "$target"; ok "$label: removed $(basename "$target")"
}

# uninstall_plugin <label> <dir> -- a single owned plugin directory.
# Refuses paths that are not the Agency router plugin (guards --path/env
# overrides from turning uninstall into rm -rf of an arbitrary directory).
uninstall_plugin() {
  local label="$1" target="$2"
  if [[ ! -e "$target" ]]; then info "$label: not installed"; return 0; fi
  if [[ ! -d "$target" ]] || \
     ! grep -Eq '^name:[[:space:]]*agency-agents-router[[:space:]]*$' "$target/plugin.yaml" 2>/dev/null; then
    warn "$label: refusing to remove '$target' (not a recognised Agency plugin)"
    return 0
  fi
  rm -rf "$target"; ok "$label: removed $(basename "$target")"
}

# uninstall_tool <tool> -- dispatched from main().
# Cases that need special handling reference functions from per-tool modules
# (sourced by install.sh after this file).
uninstall_tool() {
  local tool="$1"
  info "Uninstalling The Agency from: $(tool_label "$tool")"
  case "$tool" in
    claude-code) uninstall_claude_code ;;
    copilot)
      uninstall_scoped "Copilot" "$(resolve_dest copilot "${HOME}/.github/agents")" "" ".md"
      uninstall_scoped "Copilot" "${HOME}/.copilot/agents" "" ".md" ;;
    antigravity) uninstall_scoped "Antigravity" "$(resolve_dest antigravity "${HOME}/.gemini/antigravity/skills")" "agency-" "dir" ;;
    gemini-cli)  uninstall_scoped "Gemini CLI" "$(resolve_dest gemini-cli "${HOME}/.gemini/agents")" "" ".md" ;;
    opencode)    uninstall_scoped "OpenCode" "$(resolve_dest opencode "${PWD}/.opencode/agents")" "" ".md" ;;
    openclaw)    uninstall_scoped "OpenClaw" "$(resolve_dest openclaw "${HOME}/.openclaw/agency-agents")" "" "dir" ;;
    cursor)      uninstall_scoped "Cursor" "$(resolve_dest cursor "${PWD}/.cursor/rules")" "" ".mdc" ;;
    aider)       uninstall_roster "Aider" "${PWD}/CONVENTIONS.md" ;;
    windsurf)    uninstall_roster "Windsurf" "${PWD}/.windsurfrules" ;;
    qwen)        uninstall_scoped "Qwen Code" "$(resolve_dest qwen "${PWD}/.qwen/agents")" "" ".md" ;;
    kimi)        uninstall_scoped "Kimi Code" "$(resolve_dest kimi "${HOME}/.config/kimi/agents")" "" "dir" ;;
    codex)       uninstall_scoped "Codex" "$(resolve_dest codex "${HOME}/.codex/agents")" "" ".toml" ;;
    osaurus)     uninstall_scoped "Osaurus" "$(resolve_dest osaurus "${HOME}/.osaurus/skills")" "agency-" "dir" ;;
    hermes)      uninstall_plugin "Hermes" "$(resolve_dest hermes "$(hermes_home_dir)/plugins/agency-agents-router")" ;;
    dsh)         uninstall_dsh ;;
    oh-my-claudecode) info "oh-my-claudecode: plugin type; remove ~/.claude/skills/nexus-* manually if desired" ;;
    *)           err "Unknown tool: $tool"; return 1 ;;
  esac
}

# ---------------------------------------------------------------------------
# list/verify -- owned-entry counts per tool (mirrors install_tool targets)
# ---------------------------------------------------------------------------

# tool_install_target <tool> -- "kind|dest|prefix|suffix" for owned entries.
tool_install_target() {
  local tool="$1"
  case "$tool" in
    claude-code) printf 'per-agent|%s||.md' "$(resolve_dest claude-code "${HOME}/.claude/agents")" ;;
    copilot)     printf 'per-agent|%s||.md' "$(resolve_dest copilot "${HOME}/.github/agents")" ;;
    antigravity) printf 'per-agent|%s|agency-|dir' "$(resolve_dest antigravity "${HOME}/.gemini/antigravity/skills")" ;;
    gemini-cli)  printf 'per-agent|%s||.md' "$(resolve_dest gemini-cli "${HOME}/.gemini/agents")" ;;
    opencode)    printf 'per-agent|%s||.md' "$(resolve_dest opencode "${PWD}/.opencode/agents")" ;;
    openclaw)    printf 'per-agent|%s||dir' "$(resolve_dest openclaw "${HOME}/.openclaw/agency-agents")" ;;
    cursor)      printf 'per-agent|%s||.mdc' "$(resolve_dest cursor "${PWD}/.cursor/rules")" ;;
    aider)       printf 'roster|%s/CONVENTIONS.md||' "${PWD}" ;;
    windsurf)    printf 'roster|%s/.windsurfrules||' "${PWD}" ;;
    qwen)        printf 'per-agent|%s||.md' "$(resolve_dest qwen "${PWD}/.qwen/agents")" ;;
    kimi)        printf 'per-agent|%s||dir' "$(resolve_dest kimi "${HOME}/.config/kimi/agents")" ;;
    codex)       printf 'per-agent|%s||.toml' "$(resolve_dest codex "${HOME}/.codex/agents")" ;;
    osaurus)     printf 'per-agent|%s|agency-|dir' "$(resolve_dest osaurus "${HOME}/.osaurus/skills")" ;;
    hermes)      printf 'plugin|%s||' "$(resolve_dest hermes "$(hermes_home_dir)/plugins/agency-agents-router")" ;;
    dsh)         printf 'dsh|%s|agency-|dir' "$(dsh_dir)" ;;
    oh-my-claudecode) printf 'plugin|%s||' "${HOME}/.claude" ;;
    *) return 1 ;;
  esac
}

# owned_count <dest> <prefix> <suffix> -- count entries owned by Agency slugs.
owned_count() {
  local dest="$1" prefix="${2:-}" suffix="${3:-.md}" n=0 slug s
  [[ -d "$dest" ]] || { echo 0; return; }
  while IFS= read -r slug; do
    [[ -z "$slug" ]] && continue
    s="${prefix}${slug}"
    if [[ "$suffix" == "dir" ]]; then
      [[ -d "$dest/$s" ]] && incr n
    else
      [[ -f "$dest/$s$suffix" ]] && incr n
    fi
  done < <(expected_agent_slugs)
  echo "$n"
}

list_installed() {
  local found=0
  header "Installed Agents"
  for t in "${ALL_TOOLS[@]}"; do
    local spec kind dest prefix suffix count=0 label
    spec="$(tool_install_target "$t" 2>/dev/null)" || continue
    IFS='|' read -r kind dest prefix suffix <<< "$spec"
    label="$(tool_label "$t")"
    if [[ "$kind" == "roster" ]]; then
      if [[ -f "$dest" ]]; then
        echo "  ${C_CYAN}${label}${C_RESET}: roster file present"
        incr found
      fi
    elif [[ "$kind" == "plugin" ]]; then
      if [[ "$t" == "oh-my-claudecode" ]]; then
        if compgen -G "$dest/skills/nexus-*/SKILL.md" >/dev/null || [[ -f "$dest/model-routing.json" ]]; then
          echo "  ${C_CYAN}${label}${C_RESET}: plugin present"
          incr found
        fi
      elif [[ -d "$dest" ]]; then
        echo "  ${C_CYAN}${label}${C_RESET}: plugin present"
        incr found
      fi
    elif [[ "$kind" == "dsh" ]]; then
      count="$(owned_count_dsh "$dest")"
      if (( count > 0 )); then
        echo "  ${C_CYAN}${label}${C_RESET}: ${count} skills in ${dest}"
        found=$((found + count))
      fi
    else
      count="$(owned_count "$dest" "$prefix" "$suffix")"
      if [[ "$t" == "copilot" ]]; then
        count=$(( count + $(owned_count "${HOME}/.copilot/agents" "" ".md") ))
      fi
      if (( count > 0 )); then
        echo "  ${C_CYAN}${label}${C_RESET}: ${count} agents in ${dest}"
        found=$((found + count))
      fi
    fi
  done
  if (( found == 0 )); then
    echo "  ${C_DIM}No agents installed.${C_RESET}"
  fi
  echo ""
}

verify_install() {
  header "Post-install verification"
  local ok_count=0 fail_count=0
  for t in "${SELECTED_TOOLS[@]}"; do
    local spec kind dest prefix suffix count=0 label
    spec="$(tool_install_target "$t" 2>/dev/null)" || {
      warn "Unknown tool: $t -- skipping verify"; continue; }
    IFS='|' read -r kind dest prefix suffix <<< "$spec"
    label="$(tool_label "$t")"
    if [[ "$kind" == "roster" ]]; then
      if [[ -f "$dest" ]]; then ok "${label}: roster file present"; incr ok_count
      else warn "${label}: roster file missing"; incr fail_count; fi
    elif [[ "$kind" == "plugin" ]]; then
      if [[ "$t" == "oh-my-claudecode" ]]; then
        if compgen -G "$dest/skills/nexus-*/SKILL.md" >/dev/null || [[ -f "$dest/model-routing.json" ]]; then
          ok "${label}: plugin present"; incr ok_count
        else warn "${label}: plugin missing"; incr fail_count; fi
      elif [[ -d "$dest" ]]; then ok "${label}: plugin present"; incr ok_count
      else warn "${label}: plugin missing"; incr fail_count; fi
    elif [[ "$kind" == "dsh" ]]; then
      if verify_dsh "$dest" >/dev/null; then ok "${label}: skills semantic-OK"; incr ok_count
      else warn "${label}: semantic verification failed"; incr fail_count; fi
    else
      count="$(owned_count "$dest" "$prefix" "$suffix")"
      if [[ "$t" == "copilot" ]]; then
        count=$(( count + $(owned_count "${HOME}/.copilot/agents" "" ".md") ))
      fi
      if (( count > 0 )); then ok "${label}: ${count} agents"; incr ok_count
      else warn "${label}: no owned agents found"; incr fail_count; fi
    fi
  done
  printf "\n"
  ok "Verification complete: ${ok_count} passed, ${fail_count} failed"
  return "$fail_count"
}

# ---------------------------------------------------------------------------
# Dependency awareness -- reads depends_on.json (generated by convert.sh) and
# warns about installed agents whose declared dependencies are missing.
# ---------------------------------------------------------------------------
warn_missing_deps() {
  local manifest="$INTEGRATIONS/depends_on.json"
  [[ -f "$manifest" ]] || return 0

  # Parse depends_on.json with python3 (the file is JSON)
  local missing
  missing=$(python3 -c "
import json, sys, os
manifest = json.load(open('$manifest', encoding='utf-8'))
# Collect all installed agent IDs (from ~/.claude/agents/ or ~/.github/agents/)
installed = set()
dest_dirs = []
for d in [os.path.expanduser('~/.claude/agents'), os.path.expanduser('~/.github/agents'), os.path.expanduser('~/.copilot/agents')]:
    if os.path.isdir(d):
        for f in os.listdir(d):
            if f.endswith('.md'):
                installed.add(f.replace('.md', ''))
# Check each agent's deps
found = False
for agent_id, deps in sorted(manifest.items()):
    if agent_id in installed:
        missing_deps = [d for d in deps if d not in installed]
        if missing_deps:
            if not found:
                print('MISSING DEPENDENCIES:')
                found = True
            print(f'  {agent_id} depends on: {\", \".join(missing_deps)} — not installed')
" 2>/dev/null || true)

  if [[ -n "$missing" ]]; then
    echo ""
    warn "$missing"
  fi
}

# ---------------------------------------------------------------------------
# Parallel helpers
# ---------------------------------------------------------------------------

# Default parallel job count (nproc on Linux; sysctl on macOS when nproc missing)
parallel_jobs_default() {
  local n
  n=$(nproc 2>/dev/null) && [[ -n "$n" ]] && echo "$n" && return
  n=$(sysctl -n hw.ncpu 2>/dev/null) && [[ -n "$n" ]] && echo "$n" && return
  echo 4
}

# ---------------------------------------------------------------------------
# Per-tool install dispatch
# ---------------------------------------------------------------------------
install_tool() {
  ensure_converted "$1"
  case "$1" in
    claude-code) install_claude_code ;;
    copilot)     install_copilot     ;;
    antigravity) install_antigravity ;;
    gemini-cli)  install_gemini_cli  ;;
    opencode)    install_opencode    ;;
    openclaw)    install_openclaw    ;;
    cursor)      install_cursor      ;;
    aider)       install_aider       ;;
    windsurf)    install_windsurf    ;;
    qwen)        install_qwen        ;;
    kimi)        install_kimi        ;;
    codex)       install_codex       ;;
    osaurus)     install_osaurus     ;;
    hermes)      install_hermes      ;;
    dsh)         install_dsh         ;;
    oh-my-claudecode) install_oh_my_claudecode ;;
  esac
}
