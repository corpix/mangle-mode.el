;;; compile.el --- Batch byte-compilation for Mangle mode -*- lexical-binding: t; -*-

;;; Commentary:
;; Compile the package, treating warnings as errors.

;;; Code:

(setq byte-compile-error-on-warn t)

(unless (and (byte-compile-file "mangle-mode.el")
             (byte-compile-file "mangle-mode-repl.el"))
  (kill-emacs 1))

;;; compile.el ends here
