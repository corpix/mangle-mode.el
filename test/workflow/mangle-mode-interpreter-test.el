;;; mangle-mode-interpreter-test.el --- Interpreter workflows -*- lexical-binding: t; -*-

(require 'ert)
(require 'mangle-mode-repl)

(defun mangle-test--await-output (process text)
  "Wait for PROCESS to insert TEXT into its transcript."
  (let ((deadline (+ (float-time) 5)))
    (while (and (process-live-p process)
                (< (float-time) deadline)
                (not (with-current-buffer (process-buffer process)
                       (string-search text (buffer-string)))))
      (accept-process-output process 0.05)))
  (with-current-buffer (process-buffer process)
    (should (string-search text (buffer-string)))))

(defun mangle-test--check-input-position (process)
  "Check that point is just after PROCESS's prompt."
  (should (= (point) (marker-position (process-mark process))))
  (let ((inhibit-field-text-motion t))
    (should (equal (buffer-substring-no-properties (line-beginning-position) (point))
                   "mg > "))))

(ert-deftest mangle-repl-starts-reuses-and-cleans-sessions ()
  (let* ((directory (make-temp-file "mangle-session-" t))
         (default-directory (file-name-as-directory directory))
         (temporary-file-directory default-directory)
         (mangle-interpreter-program (expand-file-name "fake mg" directory))
         (mangle-interpreter-arguments '("-root" "." "-stats" "all"))
         buffer process snapshot)
    (unwind-protect
        (progn
          (with-temp-file mangle-interpreter-program
            (insert "#!/bin/sh\n"
                    "printf 'WORKDIR=%s ARGS=%s\\n' \"$PWD\" \"$*\"\n"
                    "while IFS= read -r line; do\n"
                    "  printf 'RECEIVED=%s\\n' \"$line\"\n"
                    "done\n"))
          (set-file-modes mangle-interpreter-program #o700)
          (save-window-excursion
            (mangle-run)
            (setq buffer (current-buffer)
                  process (get-buffer-process buffer)))
          (should (eq buffer (mangle--session)))
          (should (equal (process-command process)
                         (cons mangle-interpreter-program mangle-interpreter-arguments)))
          (with-current-buffer buffer
            (mangle-test--check-input-position process)
            (comint-send-input)
            (insert "  ")
            (comint-send-input)
            (insert "::show all")
            (comint-send-input))
          (mangle-test--await-output process "RECEIVED=::show all")
          (with-current-buffer buffer
            (should-not (string-match-p "^RECEIVED=[ \t]*$" (buffer-string)))
            (should (string-match-p "^mg > ::show all$" (buffer-string)))
            (should (equal (ring-ref comint-input-ring 0) "::show all")))
          (with-temp-buffer
            (insert "sample(/unsaved).\n")
            (mangle-mode)
            (narrow-to-region (point-min) (1+ (point-min)))
            (mangle-eval-buffer)
            (should (buffer-narrowed-p))
            (should (buffer-modified-p)))
          (setq snapshot (process-get process 'mangle-snapshot-directory))
          (let ((file (car (directory-files snapshot t "\\.mg\\'"))))
            (with-temp-buffer
              (insert-file-contents file)
              (should (equal (buffer-string) "sample(/unsaved).\n")))
            (mangle-test--await-output
             process (concat "RECEIVED=::load " (file-relative-name file directory))))
          (with-current-buffer buffer
            (goto-char (point-max))
            (mangle-test--check-input-position process)
            (insert "?unsent")
            (let ((inhibit-field-text-motion t))
              (should (equal (buffer-substring-no-properties (line-beginning-position)
                                                             (point))
                             "mg > ?unsent"))))
          (mangle-query "?sample(X)")
          (mangle-test--await-output process "RECEIVED=?sample(X)")
          (mangle-test--await-output process (concat "WORKDIR=" directory))
          (with-current-buffer buffer
            (should (string-match-p "^mg > [?]sample(X)$" (buffer-string)))
            (funcall (process-filter process) process "partial ")
            (funcall (process-filter process) process "output\n")
            (should (string-suffix-p "partial output\nmg > ?unsent" (buffer-string)))
            (should (= (point) (point-max)))
            (delete-region (process-mark process) (point-max)))
          (process-send-eof process)
          (let ((deadline (+ (float-time) 5)))
            (while (and (file-exists-p snapshot) (< (float-time) deadline))
              (accept-process-output process 0.05)))
          (should-not (process-live-p process))
          (should-not (file-exists-p snapshot))
          (with-current-buffer buffer
            (should (string-match-p "^mg > ::show all$" (buffer-string)))
            (should-not (string-match-p "partial output\nmg > " (buffer-string))))
          (should (eq buffer (mangle--session)))
          (should (process-live-p (get-buffer-process buffer))))
      (when (buffer-live-p buffer)
        (when-let* ((running (get-buffer-process buffer)))
          (delete-process running))
        (kill-buffer buffer))
      (delete-directory directory t))))

(ert-deftest mangle-repl-loads-and-queries-with-real-mg ()
  (let ((mg (getenv "MANGLE_TEST_MG")))
    (skip-unless (and mg (file-executable-p mg)))
    (let* ((directory (make-temp-file "mangle-real-session-" t))
           (default-directory (file-name-as-directory directory))
           (temporary-file-directory default-directory)
           (mangle-interpreter-program mg)
           (mangle-interpreter-arguments '("-root" "sources"))
           (process-environment (copy-sequence process-environment))
           buffer)
      (unwind-protect
          (let ((file (expand-file-name "sources/ancestor example.mg" directory)))
            (setenv "HOME" directory)
            (make-directory (file-name-directory file))
            (copy-file (expand-file-name "fixtures/ancestor.mg" mangle-mode-test-root) file)
            (setq buffer (mangle--session))
            (let ((process (get-buffer-process buffer)))
              (mangle-test--await-output process "<Ctrl-D>           quit")
              (with-current-buffer buffer
                (mangle-test--check-input-position process)
                (comint-send-input))
              (mangle-load-file file)
              (mangle-query "ancestor(/Polynices, X)")
              (mangle-test--await-output process "ancestor(/Polynices,/Adrastus)")
              (let ((companion (expand-file-name "sources/library.mg" directory)))
                (with-temp-file companion
                  (insert "Package demo!\nprovided(/unsaved).\n"))
                (with-temp-buffer
                  (insert "Package demo!\npreview(X) :- provided(X).\n")
                  (mangle-eval-buffer companion)
                  (mangle-query "demo.preview(X)")
                  (mangle-test--await-output process "demo.preview(/unsaved)")
                  (goto-char (point-max))
                  (let ((begin (point)))
                    (insert "selected(/region).\n")
                    (mangle-eval-region begin (point)))
                  (mangle-query "selected")
                  (mangle-test--await-output process "selected(/region)")))))
        (when (buffer-live-p buffer)
          (when-let* ((process (get-buffer-process buffer)))
            (delete-process process))
          (kill-buffer buffer))
        (delete-directory directory t)))))

;;; mangle-mode-interpreter-test.el ends here
