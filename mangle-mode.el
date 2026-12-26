;;; mangle-mode.el --- Major mode for Mangle source code -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Mangle mode contributors
;; SPDX-License-Identifier: Apache-2.0

;; Version: 0.1.0
;; Package-Requires: ((emacs "29.1"))
;; Keywords: languages

;;; Commentary:
;; Edit Mangle source files with Font Lock and SMIE.  Interactive mg
;; commands are loaded on demand from mangle-mode-repl.el.

;;; Code:

(require 'smie)

(defgroup mangle nil
  "Editing Mangle source code."
  :group 'languages
  :prefix "mangle-")

(defcustom mangle-indent-offset 2
  "Number of columns for a Mangle continuation."
  :type 'natnum)

(defvar mangle-mode-syntax-table
  (let ((table (make-syntax-table prog-mode-syntax-table)))
    (modify-syntax-entry ?# "<" table)
    (modify-syntax-entry ?\n ">" table)
    (dolist (char '(?\" ?' ?`))
      (modify-syntax-entry char "\"" table))
    (modify-syntax-entry ?\\ "\\" table)
    table)
  "Syntax table for Mangle source code.")

(defconst mangle--name "[a-z]\\(?:[A-Za-z0-9_:]\\|\\.[A-Za-z0-9_:]\\)*")
(defconst mangle--dot-type "\\.[A-Z]\\(?:[A-Za-z0-9_:]\\|\\.[A-Za-z0-9_:]\\)*")
(defconst mangle--constant "/[A-Za-z0-9._~%-]+\\(?:/[A-Za-z0-9._~%-]+\\)*")
(defconst mangle--number
  (concat "[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}"
          "\\(?:T[0-9]\\{2\\}:[0-9]\\{2\\}:[0-9]\\{2\\}\\(?:\\.[0-9]+\\)?Z?\\)?"
          "\\|[0-9]+\\(?:ms\\|[dhms]\\)"
          "\\|-?[0-9]*\\.[0-9]+\\(?:[eE][+-]?[0-9]+\\)?"
          "\\|-?[0-9]+"))
(defconst mangle--operator
  (regexp-opt '(":-" "⟸" "|>" "!=" "<=" ">=" "<-" "<+" "[-" "[+"
                "=" "<" ">" "!" "@" ":")))
(defconst mangle--token
  (concat "\\(" mangle--dot-type "\\)"
          "\\|\\(" mangle--constant "\\)"
          "\\|\\(" mangle--number "\\)"
          "\\|\\(:?" mangle--name "\\|[A-Z][A-Za-z0-9]*\\|_\\)"
          "\\|\\(" mangle--operator "\\)"
          "\\|[.,]"))
(defconst mangle--keywords
  '("Package" "Use" "Decl" "descr" "bound" "inclusion" "temporal"
    "do" "let" "opt" "now"))

(defvar-local mangle--font-lock-face nil)

(defun mangle--package-name-p (start)
  "Return non-nil if START follows a package or import keyword."
  (save-excursion
    (goto-char start)
    (forward-comment (- (point)))
    (looking-back "\\_<\\(?:Package\\|Use\\)\\_>" (line-beginning-position))))

(defun mangle--font-lock-token (limit)
  "Find a lexical token outside comments and strings up to LIMIT."
  (let (face)
    (while (and (not face) (re-search-forward mangle--token limit t))
      (unless (nth 8 (save-excursion (syntax-ppss (match-beginning 0))))
        (let ((token (match-string-no-properties 0)))
          (setq face
                (cond
                 ((match-beginning 1) 'font-lock-type-face)
                 ((or (match-beginning 2) (match-beginning 3))
                  'font-lock-constant-face)
                 ((match-beginning 5) 'font-lock-operator-face)
                 ((member token mangle--keywords) 'font-lock-keyword-face)
                 ((and (equal token "b") (memq (char-after) '(?\" ?' ?`)))
                  'font-lock-string-face)
                 ((or (string-prefix-p "fn:" token) (string-prefix-p ":" token))
                  (when (match-beginning 4) 'font-lock-builtin-face))
                 ((and (match-beginning 4)
                       (let ((case-fold-search nil))
                         (string-match-p "\\`[A-Z_]" token)))
                  'font-lock-variable-name-face)
                 ((and (match-beginning 4)
                       (save-match-data (mangle--package-name-p (match-beginning 0))))
                  'font-lock-constant-face)
                 ((and (match-beginning 4)
                       (save-excursion
                         (forward-comment (point-max))
                         (eq (char-after) ?\()))
                  'font-lock-function-name-face))))))
    (setq mangle--font-lock-face face)))

(defconst mangle--font-lock-keywords
  '((mangle--font-lock-token (0 mangle--font-lock-face)))
  "Font Lock rules for Mangle.")

(defun mangle--syntax-propertize (start end)
  "Set delimiter syntax for Mangle tokens between START and END."
  (goto-char start)
  (let ((case-fold-search nil))
    (while (re-search-forward "\\[[+-]\\|[<>]" end t)
      (let* ((position (match-beginning 0))
             (state (save-excursion (syntax-ppss position))))
        (unless (nth 8 state)
          (pcase (char-after position)
            (?\[
             ;; A box operator is followed by a separate interval bracket.
             (put-text-property position (1+ position) 'syntax-table
                                (string-to-syntax ".")))
            (?<
             (when (save-excursion
                     (goto-char position)
                     (forward-comment (- (point)))
                     (and (looking-back mangle--token (line-beginning-position) t)
                          (match-beginning 1)))
               (put-text-property position (1+ position) 'syntax-table
                                  (string-to-syntax "(>"))))
            (?>
             (when (and (nth 1 state) (eq (char-after (nth 1 state)) ?<))
               (put-text-property position (1+ position) 'syntax-table
                                  (string-to-syntax ")<"))))))))))

(defconst mangle--smie-grammar
  (smie-prec2->grammar
   (smie-precs->prec2
    '((assoc ".") (assoc "decl-block") (nonassoc ":-") (assoc "|>") (assoc ",")
      (nonassoc "=" "!=" "<" ">" "<=" ">=" ":")))))

(defun mangle--smie-token (token start)
  "Normalize TOKEN at START for the indentation grammar."
  (cond
   ((equal token "⟸") ":-")
   ((member token '("descr" "bound" "inclusion" "temporal")) "decl-block")
   ((and (equal token "!")
         (save-excursion
           (goto-char start)
           (forward-comment (- (point)))
           (or (eq (char-before) ?\])
               (looking-back "[A-Za-z0-9_:]" (max (point-min) (1- (point)))))))
    ".")
   ((member token '("." ":-" "|>" "," "=" "!=" "<" ">" "<=" ">=" ":"))
    token)
   (t "id")))

(defun mangle--smie-forward-token ()
  "Scan forward over a token for SMIE."
  (forward-comment (point-max))
  (let ((case-fold-search nil))
    (cond
     ((memq (syntax-class (syntax-after (point))) '(4 5 7 15)) "")
     ((looking-at mangle--token)
      (goto-char (match-end 0))
      (mangle--smie-token (match-string-no-properties 0) (match-beginning 0)))
     (t (smie-default-forward-token)))))

(defun mangle--smie-backward-token ()
  "Scan backward over a token for SMIE."
  (forward-comment (- (point)))
  (let ((case-fold-search nil))
    (cond
     ((memq (syntax-class (syntax-after (1- (point)))) '(4 5 7 15)) "")
     ((looking-back mangle--token (line-beginning-position) t)
      (goto-char (match-beginning 0))
      (mangle--smie-token (match-string-no-properties 0) (match-beginning 0)))
     (t (smie-default-backward-token)))))

(defun mangle--indent-delimited ()
  "Indent within a delimiter pair using the opening line or first item."
  (let ((state (syntax-ppss (point))))
    (when (and (nth 1 state) (not (nth 8 state)))
      (let ((closing (eq (syntax-class (syntax-after (point))) 5)))
        (save-excursion
          (goto-char (nth 1 state))
          (let ((indent (current-indentation))
                (end (line-end-position)))
            (cond
             (closing indent)
             ((progn (forward-char 1) (skip-chars-forward " \t" end)
                     (or (= (point) end) (eq (char-after) ?#)))
              (+ indent mangle-indent-offset))
             (t (current-column)))))))))

(defun mangle--smie-rules (kind token)
  "Calculate the indentation requested by KIND for TOKEN."
  (cond
   ((eq kind :elem)
    (and (eq token 'basic) mangle-indent-offset))
   ((equal token ",")
    (smie-rule-separator kind))
   ((eq kind :after)
    (cond
     ((equal token ".") (cons 'column (prog-first-column)))
     ((member token '(":-" "|>" "decl-block"))
      (if (smie-rule-bolp)
          mangle-indent-offset
        (smie-rule-parent mangle-indent-offset)))))
   ((and (eq kind :before) (member token '(":-" "|>" "decl-block"))
         (smie-rule-bolp))
    ;; Start the first continuation one level in, then align its siblings.
    (if (smie-rule-sibling-p)
        (smie-rule-parent)
      (smie-rule-parent mangle-indent-offset)))))

(autoload 'mangle-run "mangle-mode-repl" nil t)
(autoload 'mangle-eval-buffer "mangle-mode-repl" nil t)
(autoload 'mangle-eval-region "mangle-mode-repl" nil t)
(autoload 'mangle-load-file "mangle-mode-repl" nil t)
(autoload 'mangle-query "mangle-mode-repl" nil t)

(defvar-keymap mangle-mode-map
  :doc "Keymap for Mangle source buffers."
  "C-c C-z" #'mangle-run
  "C-c C-b" #'mangle-eval-buffer
  "C-c C-r" #'mangle-eval-region
  "C-c C-l" #'mangle-load-file
  "C-c C-q" #'mangle-query)

;;;###autoload
(define-derived-mode mangle-mode prog-mode "Mangle"
  "Major mode for editing Mangle source code."
  :group 'mangle
  (setq-local comment-start "# "
              comment-start-skip "#+[ \t]*"
              comment-end ""
              indent-tabs-mode nil
              font-lock-defaults '(mangle--font-lock-keywords nil nil)
              syntax-propertize-function #'mangle--syntax-propertize)
  (smie-setup mangle--smie-grammar #'mangle--smie-rules
              :forward-token #'mangle--smie-forward-token
              :backward-token #'mangle--smie-backward-token)
  (add-hook 'smie-indent-functions #'mangle--indent-delimited nil t))

;;;###autoload
(add-to-list 'auto-mode-alist '("\\.mg\\'" . mangle-mode))

(provide 'mangle-mode)
;;; mangle-mode.el ends here
