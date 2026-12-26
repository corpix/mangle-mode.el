#!/usr/bin/env bash

# Build ERT selector from test names/patterns.
# Prints "t" when no names are given, otherwise a regexp joined by \|.
mangle_ert_selector() {
  if [ "$#" -eq 0 ]; then
    printf '%s' "t"
  else
    local sel="$1"
    shift
    for name in "$@"; do
      sel="${sel}\\|${name}"
    done
    printf '%s' "$sel"
  fi
}

# Run ERT tests.
# Usage: run_tests <layer|""> [name ...]
# layer: "", "unit", "integration", or "workflow"
run_tests() {
  local layer="${1-}"
  shift || true

  local sel
  sel="$(mangle_ert_selector "$@")"

  local -a cmd=(
    "${EMACS:?EMACS is required}"
    -Q --batch
  )

  # shellcheck disable=SC2206
  local -a load_path=( ${LOAD_PATH:?LOAD_PATH is required} )
  cmd+=("${load_path[@]}")
  cmd+=(-l test/run-tests.el)

  if [ -n "$layer" ]; then
    cmd+=("$layer")
  fi

  ERT_SELECTOR="$sel" "${cmd[@]}"
}
