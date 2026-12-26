;;; Directory Local Variables         -*- no-byte-compile: t; -*-
;;; For more information see (info "(emacs) Directory Variables")

((emacs-lisp-mode
  . ((eval . (setq-local elisp-flymake-byte-compile-load-path
                         (let ((root (locate-dominating-file default-directory ".git")))
                           (if root
                               (list (expand-file-name root)
                                     (expand-file-name "test" root)
                                     (expand-file-name "test/support" root))
                             elisp-flymake-byte-compile-load-path)))))))