# Mangle mode for Emacs

`mangle-mode` is a major mode for Mangle `.mg` files. It provides
syntax highlighting, delimiter matching, `#` comments, and SMIE
indentation for declarations, rules, nested terms, and aggregation
pipelines. Editing features work with Emacs 29.1 or later and its
built-in libraries.

## Installation

Place the checkout under `site-lisp/mangle-mode` in your Emacs user
directory, or adjust the path below to match your installation. Add
this to your init file so Emacs can load both Elisp files.

```elisp
(add-to-list 'load-path (expand-file-name "site-lisp/mangle-mode" user-emacs-directory))
(autoload 'mangle-mode "mangle-mode" "Edit Mangle source." t)
(add-to-list 'auto-mode-alist '("\\.mg\\'" . mangle-mode))
```

Set `mangle-indent-offset` through Customize or in your init file.
The default is two spaces. Use `M-;` to comment or uncomment code.

## Interpreter

Install the Mangle project's `mg` executable on Emacs's `exec-path`,
or set `mangle-interpreter-program` to its absolute path. Set
`mangle-interpreter-arguments` to a list of individual command-line
arguments, such as `'("-root" "sources" "-stats" "all")`. Start a new
session after changing interpreter settings.

| Key | Command | Action |
| --- | --- | --- |
| `C-c C-z` | `mangle-run` | Start or switch to the current directory's session |
| `C-c C-b` | `mangle-eval-buffer` | Load the full buffer, including unsaved edits |
| `C-c C-r` | `mangle-eval-region` | Load the selected text as a source unit |
| `C-c C-l` | `mangle-load-file` | Load a source file from disk |
| `C-c C-q` | `mangle-query` | Query by predicate name or one atom |

Each local working directory has its own Comint session. For a
project-wide session, invoke the commands with the same
`default-directory`, for example by setting it to the project root.
Emacs provides input editing, history, and the `mg >` prompt. Type
after the prompt and press `RET` to send a command such as `::show all`,
`::pop`, or `?ancestor(_, /Adrastus)`. Submitted commands keep their
prompt in the transcript. Blank input is ignored. For a definition typed
directly into the REPL, `mg` waits for a line ending in `.` or `!`.
Use `C-c C-d` to send EOF.

Buffer and region evaluation load a private UTF-8 snapshot through
`::load` while keeping the source buffer and disk file intact. The
session removes snapshots when it exits. A region must contain a complete
source unit. Include any required `Package` and `Use` declarations
in the selected text. `mg` reports parse errors against the snapshot.

`mg` resolves packages from the files you load. To analyze several
files together, use a prefix argument (`C-u`) with a load or evaluation
command and enter companion paths relative to the current buffer's
directory. Within `mg`, set `-load` to a comma-separated path set
at startup or enter `::load package.mg,dependent.mg`. These
paths are relative to `-root` when supplied and to the session's
working directory otherwise. Spaces in paths work. Commas delimit files.
Each load clears definitions entered directly at the REPL and adds a
loaded fragment. Use `::pop` before replacing a previous load, or
start a fresh session.

## Language servers

The mode exposes `mangle-mode-hook` for user configuration. Local Font
Lock and indentation use standard Emacs facilities. A future Mangle
server can supply semantic highlighting and formatting through its
client. No server starts automatically. The mode has no dependency on
`lsp-mode` or Eglot and leaves completion, diagnostics, and navigation
to the configured client.

## Development

Enter the Nix development shell with `nix develop`. Run
`just check` for lint, warning-free byte-compilation, and the ERT
suite. To include the workflow test against a real interpreter, set
`MANGLE_TEST_MG` to the absolute path of an `mg` executable.

## License

This repository is licensed under the [Apache License 2.0](LICENSE).
