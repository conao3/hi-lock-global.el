;;; hi-lock-global-tests.el --- Test definitions for hi-lock-global  -*- lexical-binding: t; -*-

;; Copyright (C) 2024  Naoya Yamashita

;; Author: Naoya Yamashita <conao3@gmail.com>
;; URL: https://github.com/conao3/hi-lock-global.el

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <http://www.gnu.org/licenses/>.

;;; Commentary:

;; Test definitions for `hi-lock-global'.


;;; Code:

(require 'cort)
(require 'hi-lock-global)

(defmacro hi-lock-global-test--with-buffers (&rest body)
  "Run BODY with two eligible buffers and isolated global state."
  (declare (indent 0))
  `(let ((left (generate-new-buffer "hi-lock-left"))
         (right (generate-new-buffer "hi-lock-right"))
         (hi-lock-global-patterns nil)
         (hi-lock-global-exclude-buffer-regexp '("\\` " "\\`\\*")))
     (unwind-protect
         (progn
           (dolist (buffer (list left right))
             (with-current-buffer buffer
               (insert "shared other local SHARED")
               (goto-char (point-min))))
           ,@body)
       (hi-lock-global-mode -1)
       (kill-buffer left)
       (kill-buffer right))))

(defun hi-lock-global-test--faces (buffer)
  "Return the interactive overlay faces in BUFFER in text order."
  (with-current-buffer buffer
    (save-restriction
      (widen)
      (let (faces)
        (dotimes (offset (buffer-size))
          (let ((face (get-char-property (+ (point-min) offset) 'face)))
            (unless (or (null face) (memq face faces))
              (push face faces))))
        (nreverse faces)))))

(cort-deftest hi-lock-global-selective-removal
  '((:equal
     (hi-lock-global-test--with-buffers
       (hi-lock-global-mode 1)
       (with-current-buffer left
         (highlight-regexp "shared" 'hi-yellow)
         (highlight-regexp "other" 'hi-pink))
       (let ((before (hi-lock-global-test--faces right)))
         (with-current-buffer right
           (narrow-to-region 8 (point-max))
           (unhighlight-regexp "shared"))
         (list before
               (hi-lock-global-test--faces left)
               (hi-lock-global-test--faces right))))
     '((hi-yellow hi-pink) (hi-pink) (hi-pink)))))

(cort-deftest hi-lock-global-remove-all-and-disable
  '((:equal
     (hi-lock-global-test--with-buffers
       (with-current-buffer right
         (highlight-regexp "local" 'hi-green)
         (highlight-regexp "other" 'hi-blue))
       (hi-lock-global-mode 1)
       (with-current-buffer left
         (highlight-regexp "shared" 'hi-yellow)
         (highlight-regexp "other" 'hi-pink)
         (unhighlight-regexp t))
       (let ((after-clear (hi-lock-global-test--faces right)))
         (with-current-buffer left
           (highlight-regexp "shared" 'hi-yellow))
         (hi-lock-global-mode -1)
         (hi-lock-global-mode 1)
         (list after-clear
               (hi-lock-global-test--faces left)
               (hi-lock-global-test--faces right))))
     '((hi-blue hi-green) nil (hi-blue hi-green)))))

(cort-deftest hi-lock-global-new-buffer
  '((:equal
     (hi-lock-global-test--with-buffers
       (hi-lock-global-mode 1)
       (with-current-buffer left
         (highlight-regexp "shared" 'hi-yellow))
       (let ((new (generate-new-buffer "hi-lock-new")))
         (unwind-protect
             (with-current-buffer new
               (insert "shared")
               (let ((after-insert (hi-lock-global-test--faces new)))
                 (fundamental-mode)
                 (list after-insert (hi-lock-global-test--faces new))))
           (kill-buffer new))))
     '((hi-yellow) (hi-yellow)))))

(cort-deftest hi-lock-global-excluded-source
  '((:equal
     (hi-lock-global-test--with-buffers
       (hi-lock-global-mode 1)
       (with-current-buffer left
         (highlight-regexp "shared" 'hi-yellow))
       (let ((excluded (generate-new-buffer "*hi-lock-excluded*")))
         (unwind-protect
             (with-current-buffer excluded
               (insert "shared local")
               (fundamental-mode)
               (highlight-regexp "local" 'hi-green)
               (unhighlight-regexp t)
               (list (hi-lock-global-test--faces excluded)
                     (hi-lock-global-test--faces right)))
           (kill-buffer excluded))))
     '(nil (hi-yellow)))))

(cort-deftest hi-lock-global-named-pattern
  '((:equal
     (when (boundp 'hi-lock-interactive-lighters)
       (hi-lock-global-test--with-buffers
         (hi-lock-global-mode 1)
         (with-current-buffer left
           (highlight-regexp "shared" 'hi-yellow 0 "lowercase"))
         (let ((before (hi-lock-global-test--faces right)))
           (with-current-buffer right
             (unhighlight-regexp "lowercase"))
           (list before (hi-lock-global-test--faces left)))))
     (when (boundp 'hi-lock-interactive-lighters)
       '((hi-yellow) nil)))))

(cort-deftest hi-lock-global-font-lock-cleanup
  '((:equal
     (hi-lock-global-test--with-buffers
       (with-current-buffer right
         (emacs-lisp-mode)
         (setq-local font-lock-mode t)
         (font-lock-ensure))
       (hi-lock-global-mode 1)
       (with-current-buffer left
         (highlight-regexp "shared" 'hi-yellow))
       (with-current-buffer right
         (font-lock-ensure)
         (let ((before (get-text-property (point-min) 'face)))
           (hi-lock-global-mode -1)
           (font-lock-ensure)
           (list (memq 'hi-yellow before)
                 (get-text-property (point-min) 'face)))))
     '((hi-yellow) nil))))

(cort-deftest hi-lock-global-revert
  '((:equal
     (hi-lock-global-test--with-buffers
       (let ((file (make-temp-file "hi-lock-revert-" nil ".txt" "shared local"))
             buffer)
         (unwind-protect
             (progn
               (setq buffer (find-file-noselect file))
               (hi-lock-global-mode 1)
               (with-current-buffer left
                 (highlight-regexp "shared" 'hi-yellow))
               (with-current-buffer buffer
                 (revert-buffer nil t))
               (list (hi-lock-global-test--faces buffer)
                     (hi-lock-global-test--faces right)))
           (when buffer (kill-buffer buffer))
           (delete-file file))))
     '((hi-yellow) (hi-yellow)))))

(cort-deftest hi-lock-global-optional-subexpression-overlays
  '((:equal
     (when (>= emacs-major-version 27)
       (hi-lock-global-test--with-buffers
         (let ((third (generate-new-buffer "hi-lock-subexpression")))
           (unwind-protect
               (progn
                 (with-current-buffer left (erase-buffer) (insert "a ab"))
                 (with-current-buffer right (erase-buffer) (insert "a"))
                 (with-current-buffer third (insert "ab a ab"))
                 (hi-lock-global-mode 1)
                 (with-current-buffer left
                   (highlight-regexp "a\\(b\\)?" 'hi-yellow 1))
                 (let ((before (with-current-buffer right
                                 hi-lock-interactive-patterns))
                       (faces (with-current-buffer third
                                (mapcar (lambda (pos)
                                          (get-char-property pos 'face))
                                        '(1 2 4 6 7)))))
                   (with-current-buffer right (insert " ab"))
                   (let ((after (hi-lock-global-test--faces right)))
                     (with-current-buffer third
                       (unhighlight-regexp "a\\(b\\)?"))
                     (list before faces after
                           (mapcar #'hi-lock-global-test--faces
                                   (list left right third))))))
             (kill-buffer third)))))
     (when (>= emacs-major-version 27)
       '(nil (nil hi-yellow nil nil hi-yellow) (hi-yellow) (nil nil nil))))))

(cort-deftest hi-lock-global-optional-subexpression-font-lock
  '((:equal
     (when (>= emacs-major-version 27)
       (hi-lock-global-test--with-buffers
         (with-current-buffer left (erase-buffer) (insert "ab"))
         (with-current-buffer right
           (erase-buffer)
           (insert "a ab")
           (emacs-lisp-mode)
           (setq-local font-lock-mode t))
         (hi-lock-global-mode 1)
         (with-current-buffer left
           (highlight-regexp "a\\(b\\)?" 'hi-yellow 1))
         (with-current-buffer right
           (font-lock-ensure)
           (list (get-text-property 1 'face)
                 (get-text-property 4 'face)))))
     (when (>= emacs-major-version 27)
       '(nil (hi-yellow))))))

;;; hi-lock-global-tests.el ends here
