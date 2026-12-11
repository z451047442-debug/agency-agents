#!/usr/bin/env bash
#
# install-dsh.sh -- Install DeepSeek Harness skills.

[[ -n "${_AGENCY_INSTALL_DSH_GUARD:-}" ]] && return 0
_AGENCY_INSTALL_DSH_GUARD=1

install_dsh() {
  local src="$INTEGRATIONS/dsh"
  local dest
  dest="$(dsh_dir)"
  local count=0
  local skipped=0
  local d name
  if [[ ! -d "$src" ]]; then
    err "integrations/dsh missing. Run convert.sh first."
    return 1
  fi
  mkdir -p "$dest"
  for d in "$src"/agency-*/; do
    [[ -d "$d" ]] || continue
    name="$(basename "$d")"
    # name is "agency-<norm>"; filter via normalized allow-list under selection.
    if ! slug_allowed_dsh "$name"; then
      skipped=$((skipped + 1))
      continue
    fi
    mkdir -p "$dest/$name"
    install_file "$d/SKILL.md" "$dest/$name/SKILL.md"
    count=$((count + 1))
  done
  ok "DeepSeek Harness: $count skills -> $dest"
  if (( skipped > 0 )); then
    info "  ($skipped skipped by selection)"
  fi
  return 0
}
