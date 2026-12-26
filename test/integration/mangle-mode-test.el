;;; mangle-mode-test.el --- Editing tests -*- lexical-binding: t; -*-

(require 'cl-lib)
(require 'ert)
(require 'mangle-mode)

(ert-deftest mangle-mode-initializes-for-mg-files ()
  (with-temp-buffer
    (let ((buffer-file-name (expand-file-name "example.mg"))
          (calls 0))
      (let ((mangle-mode-hook (list (lambda () (cl-incf calls)))))
        (set-auto-mode))
      (should (derived-mode-p 'prog-mode))
      (should (eq major-mode 'mangle-mode))
      (should (= calls 1))
      (should (eq (key-binding (kbd "C-c C-q")) 'mangle-query))
      (should (equal comment-start "# ")))))

(ert-deftest mangle-mode-fontifies-mangle-tokens ()
  (with-temp-buffer
    (insert "Package demo.core!\nUse other.lib!\n"
            "Decl demo.value(X) temporal descr [doc(\"test\")]\n"
            "  bound [.Struct<opt /field : .List</number>>].\n"
            "seen(/a/path-with~%20)@[2024-01-15T10:30:00.1Z, now].\n"
            "demo.value(X) ⟸ [-[0d, 500ms] source(X), !skip(_),\n"
            "  :time:le(X, -.25e+2), X != -10 |> do fn:group_by(X),\n"
            "  let Y = fn:math:next(X).\n")
    (mangle-mode)
    (buffer-enable-undo)
    (set-buffer-modified-p nil)
    (font-lock-ensure)
    (dolist (entry '(("Package" . font-lock-keyword-face)
                     ("demo.core" . font-lock-constant-face)
                     ("other.lib" . font-lock-constant-face)
                     ("demo.value" . font-lock-function-name-face)
                     ("X" . font-lock-variable-name-face)
                     ("temporal" . font-lock-keyword-face)
                     ("descr" . font-lock-keyword-face)
                     (".Struct" . font-lock-type-face)
                     ("opt" . font-lock-keyword-face)
                     ("/a/path-with~%20" . font-lock-constant-face)
                     ("2024-01-15T10:30:00.1Z" . font-lock-constant-face)
                     ("now" . font-lock-keyword-face)
                     ("⟸" . font-lock-operator-face)
                     ("[-" . font-lock-operator-face)
                     ("500ms" . font-lock-constant-face)
                     ("_" . font-lock-variable-name-face)
                     (":time:le" . font-lock-builtin-face)
                     ("-.25e+2" . font-lock-constant-face)
                     ("!=" . font-lock-operator-face)
                     ("|>" . font-lock-operator-face)
                     ("do" . font-lock-keyword-face)
                     ("fn:group_by" . font-lock-builtin-face)
                     ("let" . font-lock-keyword-face)
                     ("fn:math:next" . font-lock-builtin-face)))
      (goto-char (point-min))
      (if (equal (car entry) "do")
          (re-search-forward "\\_<do\\_>")
        (search-forward (car entry)))
      (cl-loop for position from (- (point) (length (car entry))) below (point)
               do (should (eq (get-text-property position 'face) (cdr entry)))))
    (should-not (buffer-modified-p))
    (should-not buffer-undo-list)))

(ert-deftest mangle-mode-handles-comments-and-strings ()
  (with-temp-buffer
    (insert "fact(\"an escaped \\\" and # hash\", 'a # b', b`line\n"
            "# inside the backticks`). # outside the backticks\n"
            "fact(b'\\x61', \"raw\nnewline\").\n")
    (mangle-mode)
    (font-lock-ensure)
    (dolist (sample '("# hash" "# b" "# inside" "newline"))
      (goto-char (point-min))
      (search-forward sample)
      (should (nth 3 (syntax-ppss (1- (point)))))
      (should (eq (get-text-property (1- (point)) 'face)
                  'font-lock-string-face)))
    (goto-char (point-min))
    (search-forward "# outside")
    (should (nth 4 (syntax-ppss (point))))
    (should (eq (get-text-property (1- (point)) 'face) 'font-lock-comment-face))
    (forward-line 1)
    (let ((start (point))
          (line (buffer-substring (point) (line-end-position))))
      (comment-region start (line-end-position))
      (goto-char start)
      (should (looking-at "# "))
      (uncomment-region start (line-end-position))
      (goto-char start)
      (should (looking-at (regexp-quote line))))))

(ert-deftest mangle-mode-matches-type-and-interval-delimiters ()
  (with-temp-buffer
    (insert "Decl fact(X) bound [.List # item type\n"
            "  <.Struct</a : /number>>].\n"
            "seen(X) :- [-[0d, 7d] fact(X), X < 5.\n")
    (mangle-mode)
    (syntax-propertize (point-max))
    (search-backward "[-[")
    (should (eq (char-syntax (char-after)) ?\())
    (should (eq (syntax-class (syntax-after (point))) 1))
    (forward-char 2)
    (should (eq (char-before (scan-sexps (point) 1)) ?\]))
    (search-forward "X <")
    (should-not (eq (syntax-class (syntax-after (1- (point)))) 4))
    (goto-char (point-min))
    (search-forward "<.Struct")
    (should (eq (char-before (scan-sexps (- (point) (length "<.Struct")) 1))
                ?>))
    (goto-char (point-min))
    (search-forward ".List")
    (replace-match "/list" t t)
    (syntax-propertize (point-max))
    (search-forward "<.Struct")
    (should-not (eq (syntax-class (syntax-after (- (point) (length "<.Struct"))))
                    4))))

(ert-deftest mangle-mode-indents-rules-declarations-and-pipelines ()
  (let ((expected (concat "Package demo!\n"
                          "Use sample [option()]!\n"
                          "Decl pred(X)\n"
                          "  descr [\n"
                          "    doc(\"Sample\")\n"
                          "  ]\n"
                          "  bound [.List<\n"
                          "    /string\n"
                          "  >].\n"
                          "pred(X) :-\n"
                          "  item(X),\n"
                          "  !ignored(X)\n"
                          "  |> do fn:group_by(X),\n"
                          "     let N = fn:count()\n"
                          "  |> let Y = fn:plus(N, 1).\n"
                          "other(X)\n"
                          "  ⟸ pred(X),\n"
                          "    X >= 0.\n"
                          "map([/field : [\n"
                          "  /value\n"
                          "]]).\n")))
    (with-temp-buffer
      (insert (replace-regexp-in-string "^ +" "" expected))
      (mangle-mode)
      (indent-region (point-min) (point-max))
      (should (equal (buffer-string) expected))
      (indent-region (point-min) (point-max))
      (should (equal (buffer-string) expected)))))

;;; mangle-mode-test.el ends here
