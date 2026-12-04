;;; hi-lock-global.el --- Share hi-lock patterns across buffers -*- lexical-binding: t -*-

;; Copyright (C) 2024  Naoya Yamashita

;; Author: Naoya Yamashita <conao3@gmail.com>
;; Version: 0.0.1
;; Keywords: convenience
;; Package-Requires: ((emacs "26.1"))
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

;; This package extends hi-lock to apply highlighting patterns globally
;; across all buffers using advice.
;;
;; Usage:
;;   (require 'hi-lock-global)
;;   (hi-lock-global-mode 1)
;;
;; Then use the normal hi-lock commands (`highlight-regexp', etc.)
;; and they will be applied to all buffers automatically.


;;; Code:

(require 'cl-lib)
(require 'hi-lock)

(defgroup hi-lock-global nil
  "Apply hi-lock patterns globally across all buffers."
  :group 'hi-lock)

(defcustom hi-lock-global-exclude-buffer-regexp
  '("\\` " "\\`\\*.*\\*\\'")
  "List of regexps matching buffer names to exclude."
  :type '(repeat regexp)
  :group 'hi-lock-global)

(defvar hi-lock-global-patterns nil
  "Alist mapping hi-lock pattern names to their original arguments.")

(defvar-local hi-lock-global--installed nil
  "Alist mapping shared pattern names to keywords installed in this buffer.")

(defvar hi-lock-global--inhibit nil
  "Whether to suppress sharing during internal hi-lock operations.")

(defun hi-lock-global--buffer-excluded-p ()
  "Return non-nil if the current buffer should be excluded."
  (or (memq major-mode hi-lock-exclude-modes)
      (cl-some (lambda (regexp) (string-match-p regexp (buffer-name)))
               hi-lock-global-exclude-buffer-regexp)))

(defun hi-lock-global--keyword (name)
  "Look up the interactive hi-lock keyword called NAME."
  (or (cdr (assoc name (bound-and-true-p hi-lock-interactive-lighters)))
      (assoc name hi-lock-interactive-patterns)))

(defun hi-lock-global--overlay-subexpression (matcher subexp name face)
  "Highlight participating SUBEXP matches of MATCHER with FACE under NAME."
  (let* ((half-range (/ hi-lock-highlight-range 2))
         (width (* 2 half-range))
         (start (max (point-min)
                     (min (- (point) half-range) (- (point-max) width))))
         (end (min (point-max) (+ start width)))
         matched)
    (save-excursion
      (goto-char start)
      (while (and (<= (point) end) (funcall matcher end))
        (let ((beg (match-beginning subexp))
              (finish (match-end subexp)))
          (when beg
            (let ((overlay (make-overlay beg finish)))
              (overlay-put overlay 'hi-lock-overlay t)
              (overlay-put overlay 'hi-lock-overlay-regexp name)
              (overlay-put overlay 'priority 1)
              (overlay-put overlay 'face face)
              (setq matched t))))
        (when (= (match-beginning 0) (match-end 0))
          (if (< (point) end)
              (forward-char)
            (setq end (1- end))))))
    (when (or (> start (point-min)) (< (+ start width) (point-max)))
      (message "Hi-lock added only in range %d-%d" start
               (min (point-max) (+ start width))))
    matched))

(defun hi-lock-global--set-subexpression (regexp face subexp &optional lighter
                                                case-fold spaces-regexp)
  "Highlight SUBEXP of REGEXP with FACE where SUBEXP participates.
Use LIGHTER for the name, and CASE-FOLD and SPACES-REGEXP for matching."
  (let* ((regexp (hi-lock--hashcons regexp))
         (named (boundp 'hi-lock-interactive-lighters))
         (name (if lighter (propertize lighter 'regexp regexp) regexp))
         (matcher (if named
                      (lambda (limit)
                        (let ((case-fold-search case-fold)
                              (search-spaces-regexp spaces-regexp))
                          (re-search-forward regexp limit t)))
                    (lambda (limit)
                      (re-search-forward regexp limit t))))
         (keyword (list (if named matcher regexp)
                        (list subexp (list 'quote face) 'prepend t)))
         (font-lock (and font-lock-mode (font-lock-specified-p major-mode)
                         (not (bound-and-true-p hi-lock-use-overlays)))))
    (if (or font-lock (hi-lock-global--overlay-subexpression
                       matcher subexp name face))
        (progn
          (push keyword hi-lock-interactive-patterns)
          (when named
            (push (cons name keyword) hi-lock-interactive-lighters))
          (when font-lock
            (font-lock-add-keywords nil (list keyword) t)
            (font-lock-flush)))
      (add-to-list 'hi-lock--unused-faces (face-name face)))))

(defun hi-lock-global--call-set-pattern (function args)
  "Apply FUNCTION to ARGS, handling optional subexpression matches."
  (let ((subexp (nth 2 args))
        (name (or (nth 3 args) (car args))))
    (if (and (integerp subexp) (> subexp 0)
             (not (hi-lock-global--keyword name)))
        (save-match-data
          (apply #'hi-lock-global--set-subexpression args))
      (apply function args))))

(defun hi-lock-global--install (name args)
  "Install the shared pattern NAME using ARGS in the current buffer."
  (unless hi-lock-mode
    (hi-lock-mode 1))
  (save-match-data
    (save-restriction
      (widen)
      (hi-lock-global--call-set-pattern #'hi-lock-set-pattern args)))
  (let ((keyword (hi-lock-global--keyword name)))
    (when keyword
      (setf (alist-get name hi-lock-global--installed nil nil #'equal) keyword))))

(defun hi-lock-global--refresh (&rest _ignored)
  "Apply shared patterns missing from the current buffer."
  (unless hi-lock-global--inhibit
    (let ((hi-lock-global--inhibit t)
          pending)
      (unless (hi-lock-global--buffer-excluded-p)
        (dolist (entry hi-lock-global-patterns)
          (unless (hi-lock-global--keyword (car entry))
            (hi-lock-global--install (car entry) (cdr entry))
            (unless (hi-lock-global--keyword (car entry))
              (setq pending t)))))
      (if pending
          (add-hook 'after-change-functions #'hi-lock-global--refresh nil t)
        (remove-hook 'after-change-functions #'hi-lock-global--refresh t)))))

(defun hi-lock-global--first-change ()
  "Schedule sharing after the first edit in an eligible buffer."
  (when (and hi-lock-global-patterns
             (not hi-lock-global--inhibit)
             (not (hi-lock-global--buffer-excluded-p)))
    (add-hook 'after-change-functions #'hi-lock-global--refresh nil t)))

(defun hi-lock-global--refresh-all ()
  "Apply missing shared patterns to existing buffers."
  (dolist (buffer (buffer-list))
    (with-current-buffer buffer
      (hi-lock-global--refresh))))

(defun hi-lock-global--set-pattern (function regexp &rest args)
  "Call FUNCTION with REGEXP and ARGS, then share the pattern."
  (if (or hi-lock-global--inhibit (hi-lock-global--buffer-excluded-p))
      (apply function regexp args)
    (let* ((name (or (nth 2 args) regexp))
           (shared (assoc name hi-lock-global-patterns))
           (existing (hi-lock-global--keyword name)))
      (prog1 (hi-lock-global--call-set-pattern
                 function (if shared (cdr shared) (cons regexp args)))
        (unless existing
          (let ((keyword (hi-lock-global--keyword name)))
            (when keyword
              (setf (alist-get name hi-lock-global--installed nil nil #'equal)
                    keyword)))
          (unless shared
            (push (cons name (cons regexp args)) hi-lock-global-patterns)
            (hi-lock-global--refresh-all)))))))

(defun hi-lock-global--remove-keyword (keyword)
  "Remove a shared KEYWORD registered before fontification."
  (when (and font-lock-mode
             (not font-lock-fontified)
             (font-lock-specified-p major-mode))
    (font-lock-remove-keywords nil (list keyword))))

(defun hi-lock-global--remove (name)
  "Remove the shared pattern NAME from the current buffer."
  (let ((keyword (cdr (assoc name hi-lock-global--installed))))
    (when (and keyword (eq keyword (hi-lock-global--keyword name)))
      (save-restriction
        (widen)
        (hi-lock-global--remove-keyword keyword)
        (hi-lock-unface-buffer name))))
  (setf (alist-get name hi-lock-global--installed nil t #'equal) nil))

(defun hi-lock-global--unface-buffer (function name)
  "Call FUNCTION for NAME, then remove the shared patterns it selected."
  (if (or hi-lock-global--inhibit (hi-lock-global--buffer-excluded-p))
      (funcall function name)
    (let ((names (cond
                  ((eq name t) (mapcar #'car hi-lock-global-patterns))
                  ((let ((keyword (hi-lock-global--keyword name)))
                     (and keyword
                          (eq keyword (cdr (assoc name hi-lock-global--installed)))))
                   (list name)))))
      (prog1
          (save-restriction
            (widen)
            (dolist (selected names)
              (let ((keyword (hi-lock-global--keyword selected)))
                (when (and keyword
                           (eq keyword (cdr (assoc selected hi-lock-global--installed))))
                  (hi-lock-global--remove-keyword keyword))))
            (funcall function name))
        (when names
          (let ((hi-lock-global--inhibit t))
            (dolist (selected names)
              (setf (alist-get selected hi-lock-global-patterns nil t #'equal) nil))
            (dolist (buffer (buffer-list))
              (with-current-buffer buffer
                (dolist (selected names)
                  (hi-lock-global--remove selected))
                (unless hi-lock-global-patterns
                  (remove-hook 'after-change-functions
                               #'hi-lock-global--refresh t))))))))))

(defun hi-lock-global--revert-buffer (function &rest args)
  "Call FUNCTION with ARGS and reapply shared patterns after reverting."
  (if (null hi-lock-global-patterns)
      (apply function args)
    (unwind-protect
        (let ((hi-lock-global--inhibit t))
          (dolist (entry hi-lock-global--installed)
            (hi-lock-global--remove (car entry)))
          (apply function args))
      (hi-lock-global--refresh))))

;;;###autoload
(define-minor-mode hi-lock-global-mode
  "Toggle sharing of interactive hi-lock patterns between eligible buffers."
  :global t
  :lighter " HiG"
  (if hi-lock-global-mode
      (progn
        (advice-add 'hi-lock-set-pattern :around #'hi-lock-global--set-pattern)
        (advice-add 'hi-lock-unface-buffer :around #'hi-lock-global--unface-buffer)
        (advice-add 'revert-buffer :around #'hi-lock-global--revert-buffer)
        (add-hook 'after-change-major-mode-hook #'hi-lock-global--refresh)
        (add-hook 'buffer-list-update-hook #'hi-lock-global--refresh)
        (add-hook 'first-change-hook #'hi-lock-global--first-change))
    (advice-remove 'hi-lock-set-pattern #'hi-lock-global--set-pattern)
    (advice-remove 'hi-lock-unface-buffer #'hi-lock-global--unface-buffer)
    (advice-remove 'revert-buffer #'hi-lock-global--revert-buffer)
    (remove-hook 'after-change-major-mode-hook #'hi-lock-global--refresh)
    (remove-hook 'buffer-list-update-hook #'hi-lock-global--refresh)
    (remove-hook 'first-change-hook #'hi-lock-global--first-change)
    (setq hi-lock-global-patterns nil)
    (dolist (buffer (buffer-list))
      (with-current-buffer buffer
        (dolist (entry hi-lock-global--installed)
          (hi-lock-global--remove (car entry)))
        (remove-hook 'after-change-functions #'hi-lock-global--refresh t)))))

(provide 'hi-lock-global)

;;; hi-lock-global.el ends here
