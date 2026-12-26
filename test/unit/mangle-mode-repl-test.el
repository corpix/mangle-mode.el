;;; mangle-mode-repl-test.el --- Interpreter command tests -*- lexical-binding: t; -*-

(require 'ert)
(require 'mangle-mode-repl)

(ert-deftest mangle-repl-constructs-root-relative-load-commands ()
  (let ((directory (make-temp-file "mangle-root-" t)))
    (unwind-protect
        (let* ((root (expand-file-name "packages" directory))
               (default-directory (file-name-as-directory directory)))
          (make-directory root)
          (should (equal (mangle--load-root directory '("-stats" "all" "--root=packages"))
                         (file-name-as-directory root)))
          (should (equal (mangle--load-root directory '("-root" "packages"))
                         (file-name-as-directory root)))
          (should (equal (mangle--load-command
                          (list (expand-file-name "one file.mg" root)
                                (expand-file-name "two.mg" directory))
                          root)
                         "::load one file.mg,../two.mg\n"))
          (should-error (mangle--load-command
                         (list (expand-file-name "illegal,name.mg" root)) root)
                        :type 'user-error))
      (delete-directory directory t))))

(ert-deftest mangle-repl-rejects-multiline-queries ()
  (should-error (mangle-query "p(X)\nq(X)") :type 'user-error))

;;; mangle-mode-repl-test.el ends here
