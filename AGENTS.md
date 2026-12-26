# AGENTS.md

Guidance for agents and humans working in this repository.

## Project and repository hygiene

`mangle-mode.el` is an Emacs package for editing Mangle source. Presentation changes must preserve source text. Interpreter commands must keep unsaved edits in the source buffer.

- Never write facts about untracked or ignored content into tracked files. Base tracked statements on tracked source or explicit user requirements.
- Work on disposable fixtures and temporary directories in tests. Do not mutate user files outside the test sandbox.
- Keep commits focused and use `type(scope): imperative summary` or `type: imperative summary`. Do not add AI attribution or tool credit.
- When a feature is complete and tested, commit it in a coherent increment. Do not commit a tree that fails compile or test.
- Do not perform Git operations involving remotes.

## Layout

| Area | Files |
| --- | --- |
| Major mode, syntax, fontification and indentation | `mangle-mode.el` |
| Interpreter and process lifecycle | `mangle-mode-repl.el` |
| Tests | `test/unit`, `test/integration`, `test/workflow`, `test/support`, `test/fixtures` |

Keep the major mode independent of the interpreter and language-server clients.

## Verification

```sh
just compile
just lint
just test [name ...]
just test-unit [name ...]
just test-integration [name ...]
just test-e2e [name ...]
just check
```

- Run `check-parens` on changed Elisp files before tests.
- Treat byte-compilation warnings as failures. Capture complete compiler output; exit 0 alone is insufficient if stale `.elc` files remain.
- Run focused tests, then the full suite before committing.
- Use `emacs -Q --batch` for automated tests. Do not load user Emacs configuration.
- Do not install dependencies globally or through ELPA/MELPA/pip/npm. Manage dev dependencies through `flake.nix`.

## Test conventions

- Tests run through `test/run-tests.el` in batch Emacs. Test files are loaded, not required, and have no `provide` form.
- Unit tests cover pure parsing/transformations. Integration tests cover real buffers, text properties, hooks, and modes. Workflow/E2E tests exercise public commands and observable behavior.
- Use temporary directories and disposable fixture copies. Clean up buffers, processes, timers, and temp dirs with `unwind-protect`.
- Do not depend on network access or globally installed tools.
- Assert observable behavior: buffer text, faces, indentation, modification state, point, process output, and saved file contents.
- Fontification and presentation tests must verify they do not dirty the buffer or add text-edit undo entries.

## Elisp and buffer invariants

- Use lexical binding in every Lisp source file.
- Use `cl-lib` and built-in libraries; avoid unnecessary dependencies.
- Match data is global; save `match-string` results before nested regexps.
- A function used as a plain `cl-letf` target may need `fset` with `unwind-protect`.
- Overlays and markers must be cleaned up on mode teardown/revert. Repeated operations must not leak overlays, markers, buffers, or timers.
- Package-owned text properties must be applied/removed narrowly; never clear unrelated `read-only`/`invisible` properties.
- Use `with-silent-modifications` for package-owned presentation property changes where appropriate.
- Preserve source text during fontification and interpreter evaluation.

## Lisp generation and subprocess tests

Do not construct Emacs Lisp programs through string concatenation and textual interpolation. Emacs Lisp is homoiconic; represent programs as ordinary Lisp data when generating them.

Unacceptable:

```elisp
(format
 (concat
  "(progn"
  "  (add-to-list 'load-path %S)"
  "  (load %S nil t)"
  "  (princ (format \"MODE:%%S\\n\" major-mode)))")
 repo autoloads)
```

Correct:

```elisp
(prin1-to-string
 `(progn
    (add-to-list 'load-path ,repo)
    (load ,autoloads nil t)
    (princ (format "MODE:%S\n" major-mode))))
```

- Use quote for constant forms; backquote/unquote for dynamic values; `,@` for splicing lists of forms.
- Use `prin1-to-string` when serializing expressions for subprocess arguments; `prin1` when writing expressions to files.
- Prefer ordinary Lisp source files for substantial subprocess test programs. Put them under `test/support/` and run with `emacs -Q --batch -l test/support/<file>.el ...`. Pass dynamic parameters through command-line arguments or environment variables.
- Do not embed entire test programs as strings inside other test programs.
- Audit for and refactor manually escaped Lisp, string-based code generation where structured forms suffice, and reinvented functionality already provided by Emacs or `cl-lib`. Do not weaken tests or remove E2E coverage.
