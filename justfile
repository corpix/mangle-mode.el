set shell := ["bash", "-eu", "-o", "pipefail", "-c"]

export EMACS := env_var_or_default('EMACS', 'emacs')
export LOAD_PATH := "-L . -L test -L test/support"

# Byte-compile package files, failing on warnings/errors.
compile:
    #!/usr/bin/env bash
    set -euo pipefail
    rm -f *.elc
    ${EMACS} -Q --batch ${LOAD_PATH} -l scripts/compile.el

# Check parentheses and basic package conventions.
lint:
    #!/usr/bin/env bash
    set -euo pipefail
    shopt -s nullglob
    files=( scripts/*.el test/*.el *.el test/support/*.el test/unit/*.el test/integration/*.el test/workflow/*.el )
    for f in "${files[@]}"; do
      ${EMACS} -Q --batch --visit "$f" --eval "(progn (check-parens) (message \"ok %s\" \"$f\"))"
    done

# Run ERT suite. Optional test names/patterns: just test foo bar
test *names:
    source ./scripts/helpers.sh; run_tests "" {{names}}

test-unit *names:
    source ./scripts/helpers.sh; run_tests "unit" {{names}}

test-integration *names:
    source ./scripts/helpers.sh; run_tests "integration" {{names}}

test-e2e *names:
    source ./scripts/helpers.sh; run_tests "workflow" {{names}}

# Lint, compile, and test.
check: lint compile test

# Remove build artifacts.
clean:
    rm -f *.elc test/*.elc test/unit/*.elc test/integration/*.elc test/workflow/*.elc test/support/*.elc
