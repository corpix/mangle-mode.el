;;; mangle-mode-repl.el --- Comint interface to the Mangle interpreter -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Mangle mode contributors
;; SPDX-License-Identifier: Apache-2.0

;;; Commentary:
;; Commands for working with a local mg session from Mangle source buffers.

;;; Code:

(require 'comint)
(require 'mangle-mode)
(require 'subr-x)
(require 'seq)

(defcustom mangle-interpreter-program "mg"
  "Executable for an interactive Mangle session."
  :type 'string
  :group 'mangle)

(defcustom mangle-interpreter-arguments nil
  "Arguments passed directly to the interactive Mangle executable.
Use interactive options such as -load, -root and -stats."
  :type '(repeat string)
  :group 'mangle)

(defvar-local mangle--session-directory nil
  "Canonical working directory for this interpreter session.")

(defvar-local mangle--prompt-overlay nil
  "Overlay displaying the prompt at the start of unsent input.")

(defun mangle--clear-prompt ()
  "Remove the prompt from the current buffer."
  (when mangle--prompt-overlay
    (delete-overlay mangle--prompt-overlay)
    (setq mangle--prompt-overlay nil)))

(defun mangle--update-prompt (&optional _output)
  "Display an Emacs prompt at the current process mark."
  (when-let* ((process (get-buffer-process (current-buffer)))
              ((process-live-p process))
              (position (marker-position (process-mark process))))
    (unless mangle--prompt-overlay
      (setq mangle--prompt-overlay (make-overlay position position))
      (overlay-put mangle--prompt-overlay 'before-string
                   (concat (propertize "mg >" 'face 'comint-highlight-prompt)
                           (propertize " " 'cursor t))))
    (move-overlay mangle--prompt-overlay position position)))

(defun mangle--repl-send-input (process input)
  "Send nonblank INPUT to the mg PROCESS."
  ;; mg treats a blank line as the start of a multiline clause.
  (unless (string-blank-p input)
    (comint-simple-send process input)))

(define-derived-mode mangle-repl-mode comint-mode "Mangle REPL"
  "Interact with mg using Emacs line editing and input history."
  :group 'mangle
  ;; Readline suppresses its prompts when mg runs on a pipe.
  (setq-local comint-input-sender #'mangle--repl-send-input)
  (add-hook 'comint-output-filter-functions #'mangle--update-prompt nil t)
  (add-hook 'change-major-mode-hook #'mangle--clear-prompt nil t))

(defun mangle--load-root (directory arguments)
  "Resolve mg's load root from its DIRECTORY and ARGUMENTS."
  (let (root)
    (while (and arguments (string-prefix-p "-" (car arguments)))
      (let ((arg (pop arguments)))
        (cond
         ((member arg '("-" "--")) (setq arguments nil))
         ((string-match "\\`--?root=\\(.*\\)\\'" arg)
          (setq root (match-string 1 arg)))
         ((member arg '("-root" "--root")) (setq root (pop arguments)))
         ((member arg '("-load" "--load" "-stats" "--stats" "-out" "--out"
                        "-exec" "--exec"))
          (pop arguments)))))
    (file-name-as-directory
     (file-truename (if (string-empty-p (or root ""))
                       directory
                     (expand-file-name root directory))))))

(defun mangle--session-sentinel (process event)
  "Run the Comint sentinel for PROCESS and clean its snapshots on exit.
EVENT is the process status description."
  (unwind-protect
      (when-let* ((sentinel (process-get process 'mangle-comint-sentinel)))
        (funcall sentinel process event))
    (unless (process-live-p process)
      (when-let* ((buffer (process-buffer process))
                  ((buffer-live-p buffer))
                  ((not (comint-check-proc buffer))))
        (with-current-buffer buffer (mangle--clear-prompt)))
      (when-let* ((directory (process-get process 'mangle-snapshot-directory)))
        (process-put process 'mangle-snapshot-directory nil)
        (delete-directory directory t)))))

(defun mangle--session ()
  "Find or start the local mg session for the current working directory."
  (when (file-remote-p default-directory)
    (user-error "Run mg from a local working directory"))
  (let* ((directory (file-name-as-directory (file-truename default-directory)))
         (name (format "*Mangle %s*" (abbreviate-file-name directory)))
         (buffer (if (derived-mode-p 'mangle-repl-mode)
                     (current-buffer)
                   (or (seq-find (lambda (candidate)
                                   (equal directory
                                          (buffer-local-value
                                           'mangle--session-directory candidate)))
                                 (buffer-list))
                       (get-buffer-create (generate-new-buffer-name name))))))
    (unless (comint-check-proc buffer)
      (let ((default-directory directory)
            (process-connection-type nil)
            (coding-system-for-read 'utf-8-unix)
            (coding-system-for-write 'utf-8-unix)
            (arguments mangle-interpreter-arguments))
        (condition-case err
            (let ((program (or (executable-find mangle-interpreter-program)
                               (user-error "Cannot find Mangle interpreter %s"
                                           mangle-interpreter-program)))
                  (root (mangle--load-root directory arguments)))
              (with-current-buffer buffer
                (setq default-directory directory)
                (mangle-repl-mode)
                (setq-local mangle--session-directory directory)
                (comint-exec buffer "mg" program nil arguments)
                (let ((process (get-buffer-process buffer)))
                  (process-put process 'mangle-load-root root)
                  (process-put process 'mangle-comint-sentinel
                               (process-sentinel process))
                  (set-process-sentinel process #'mangle--session-sentinel)
                  (mangle--update-prompt))))
          (error
           (when (and (buffer-live-p buffer)
                      (not (buffer-local-value 'mangle--session-directory buffer)))
             (kill-buffer buffer))
           (signal (car err) (cdr err))))))
    buffer))

(defun mangle-run ()
  "Start or switch to the mg session for the current directory."
  (interactive)
  (pop-to-buffer (mangle--session)))

(defun mangle--load-command (files root)
  "Build an mg load command for FILES relative to ROOT."
  (concat "::load "
          (mapconcat
           (lambda (file)
             (let ((path (file-relative-name (file-truename file) root)))
               (when (string-match-p "[,[:cntrl:]]" path)
                 (user-error "mg cannot load this path: %s" path))
               path))
           files ",")
          "\n"))

(defun mangle--send (process command)
  "Send COMMAND to PROCESS and display its transcript."
  (unless (process-live-p process)
    (user-error "The Mangle interpreter has exited"))
  (with-current-buffer (process-buffer process)
    ;; Insert before any input already being edited at the process mark.
    (let ((inhibit-read-only t))
      (save-excursion
        (goto-char (process-mark process))
        (insert-before-markers command)))
    (mangle--update-prompt))
  (comint-send-string process command)
  (display-buffer (process-buffer process)))

(defun mangle--source-files (files)
  "Expand and validate local source FILES."
  (mapcar (lambda (file)
            (let ((path (expand-file-name file)))
              (unless (and (not (file-remote-p path))
                           (file-regular-p path) (file-readable-p path))
                (user-error "Cannot read local Mangle source %s" path))
              path))
          files))

(defun mangle--read-companions ()
  "Read additional source paths when given a prefix argument."
  (when current-prefix-arg
    (split-string (read-string "Companion files (comma-separated): ")
                  "," t "[ \\t]+")))

(defun mangle-load-file (file &rest other-files)
  "Load FILE from disk in the current directory's mg session.
With a prefix argument, prompt for OTHER-FILES to load in the same path set."
  (interactive (cons (read-file-name "Load Mangle file: " nil nil t)
                     (mangle--read-companions)))
  (let* ((files (mangle--source-files (cons file other-files)))
         (process (get-buffer-process (mangle--session))))
    (mangle--send process (mangle--load-command
                           files (process-get process 'mangle-load-root)))))

(defun mangle--eval-source (begin end companions)
  "Load source text from BEGIN to END through a snapshot, with COMPANIONS."
  (let* ((files (mangle--source-files companions))
         (process (get-buffer-process (mangle--session)))
         (root (process-get process 'mangle-load-root))
         (directory (or (process-get process 'mangle-snapshot-directory)
                        (let ((path (make-temp-file "mangle-mode-" t)))
                          (process-put process 'mangle-snapshot-directory path)
                          path)))
         (file (make-temp-file (expand-file-name "source-" directory) nil ".mg"))
         (coding-system-for-write 'utf-8-unix))
    (condition-case err
        (progn
          (write-region begin end file nil 'silent)
          (mangle--send process (mangle--load-command (cons file files) root)))
      (error
       (when (file-exists-p file) (delete-file file))
       (signal (car err) (cdr err))))))

(defun mangle-eval-buffer (&rest companions)
  "Load the full current buffer, including unsaved edits, in mg.
With a prefix argument, prompt for COMPANIONS to load in the same path set."
  (interactive (mangle--read-companions))
  (save-restriction
    (widen)
    (mangle--eval-source (point-min) (point-max) companions)))

(defun mangle-eval-region (begin end &rest companions)
  "Load the region from BEGIN to END as a Mangle source unit in mg.
With a prefix argument, prompt for COMPANIONS to load in the same path set."
  (interactive (append (list (region-beginning) (region-end))
                       (mangle--read-companions)))
  (mangle--eval-source begin end companions))

(defun mangle-query (query)
  "Submit QUERY, a predicate name or one atom, to the current mg session."
  (interactive (list (read-string "Mangle query: ")))
  (let ((text (string-trim query)))
    (when (string-prefix-p "?" text)
      (setq text (string-trim-left (substring text 1))))
    (when (or (string-empty-p text) (string-match-p "[[:cntrl:]]" text))
      (user-error "Enter a predicate name or atom on one line"))
    (mangle--send (get-buffer-process (mangle--session)) (concat "?" text "\n"))))

(provide 'mangle-mode-repl)
;;; mangle-mode-repl.el ends here
