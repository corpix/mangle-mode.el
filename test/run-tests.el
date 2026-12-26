;;; run-tests.el --- Batch ERT runner for mangle-mode -*- lexical-binding: t; -*-

;;; Commentary:
;; Invoked by just targets:
;;   emacs -Q --batch -L . -L test -L test/support -l test/run-tests.el [layer]

;;; Code:

(defvar mangle-mode-test-root
  (file-name-directory (or load-file-name buffer-file-name))
  "Absolute path to the test suite root.")

(add-to-list 'load-path (expand-file-name ".." mangle-mode-test-root))
(add-to-list 'load-path (expand-file-name "support" mangle-mode-test-root))

(require 'ert)
(require 'cl-lib)
(require 'mangle-mode)

(defun mangle-mode-test--load-layer (layer)
  "Load all *-test.el files in LAYER under `mangle-mode-test-root'."
  (let ((dir (expand-file-name layer mangle-mode-test-root)))
    (when (file-directory-p dir)
      (dolist (file (directory-files dir t "-test\\.el\\'"))
        (load file nil t)))))

(let* ((layer (car command-line-args-left))
       (layers (if (and layer (not (string-empty-p layer)))
                   (list layer)
                 '("unit" "integration" "workflow")))
       (raw-selector (or (getenv "ERT_SELECTOR") "t"))
       (selector (cond
                  ((equal raw-selector "t") t)
                  ((string-prefix-p "(" raw-selector) (read raw-selector))
                  ((string-prefix-p "\"" raw-selector) (read raw-selector))
                  (t raw-selector))))
  (setq command-line-args-left nil)
  (dolist (l layers)
    (mangle-mode-test--load-layer l))
  (ert-run-tests-batch-and-exit selector))

;;; run-tests.el ends here
