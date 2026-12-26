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

(defvar hi-lock-global-mode)

(defvar-local hi-lock-global--owned-mode nil
  "Whether sharing enabled Hi Lock, followed by its new mode-change hooks.")

(defun hi-lock-global--buffer-excluded-p ()
  "Return non-nil if the current buffer should be excluded."
  (or (minibufferp)
      (derived-mode-p 'special-mode)
      (memq major-mode hi-lock-exclude-modes)
      (cl-some (lambda (regexp)
                 (condition-case nil
                     (string-match-p regexp (buffer-name))
                   (invalid-regexp nil)))
               hi-lock-global-exclude-buffer-regexp)))

(defun hi-lock-global--keyword (name)
  "Look up the interactive hi-lock keyword called NAME."
  (or (cdr (assoc name (bound-and-true-p hi-lock-interactive-lighters)))
      (assoc name hi-lock-interactive-patterns)))

(defun hi-lock-global--overlay-matches (matcher subexp name face)
  "Highlight nonempty SUBEXP matches of MATCHER with FACE under NAME."
  (let* ((half-range (/ hi-lock-highlight-range 2))
         (width (* 2 half-range))
         (start (max (point-min)
                     (min (- (point) half-range) (- (point-max) width))))
         (end (min (point-max) (+ start width)))
         matched done)
    (save-excursion
      (goto-char start)
      (while (and (not done) (funcall matcher end))
        (let ((beg (match-beginning subexp))
              (finish (match-end subexp)))
          (when (and beg (< beg finish))
            (let ((overlay (make-overlay beg finish)))
              (overlay-put overlay 'hi-lock-overlay t)
              (overlay-put overlay 'hi-lock-overlay-regexp name)
              (overlay-put overlay 'priority 1)
              (overlay-put overlay 'face face)
              (setq matched t))))
        ;; A programmatically supplied regexp can match without advancing.
        (when (= (match-beginning 0) (match-end 0))
          (if (< (point) end)
              (forward-char)
            (setq done t)))))
    matched))

(defun hi-lock-global--add-keyword (regexp face &optional subexp lighter
                                           case-fold spaces-regexp)
  "Register REGEXP with FACE for SUBEXP, optionally named LIGHTER.
Use CASE-FOLD and SPACES-REGEXP when matching.  Return the keyword,
or nil when overlay-based highlighting finds no participating matches."
  (let* ((regexp (hi-lock--hashcons regexp))
         (named (boundp 'hi-lock-interactive-lighters))
         (name (if (and named lighter) (propertize lighter 'regexp regexp) regexp))
         (subexp (or subexp 0))
         (matcher (lambda (limit)
                    (let ((case-fold-search case-fold)
                          (search-spaces-regexp spaces-regexp))
                      (re-search-forward regexp limit t))))
         (keyword (list (if named matcher regexp)
                        (list subexp (list 'quote face) 'prepend t)))
         (font-lock (and font-lock-mode (font-lock-specified-p major-mode)
                         (not (bound-and-true-p hi-lock-use-overlays)))))
    (if (or font-lock
            (hi-lock-global--overlay-matches matcher subexp name face))
        (progn
          (push keyword hi-lock-interactive-patterns)
          (when named
            (push (cons name keyword) hi-lock-interactive-lighters))
          (when font-lock
            (font-lock-add-keywords nil (list keyword) t)
            (font-lock-flush))
          keyword)
      (add-to-list 'hi-lock--unused-faces (face-name face))
      nil)))

(defun hi-lock-global--enable-local-mode ()
  "Enable Hi Lock for sharing without activating file patterns."
  (unless hi-lock-mode
    (let ((before (and (local-variable-p 'change-major-mode-hook)
                       (if (listp change-major-mode-hook)
                           (copy-sequence change-major-mode-hook)
                         (list change-major-mode-hook))))
          (hi-lock-file-patterns-policy 'never)
          (this-command nil))
      (hi-lock-mode 1)
      ;; Hi Lock installs an unnamed hook that it does not remove on disable.
      (setq hi-lock-global--owned-mode
            (cons t (append (cdr hi-lock-global--owned-mode)
                            (remq t (cl-set-difference change-major-mode-hook
                                                      before))))))))

(defun hi-lock-global--release-local-mode ()
  "Undo Hi Lock activation unless the buffer now has its own patterns."
  (when hi-lock-global--owned-mode
    (unless (or hi-lock-interactive-patterns hi-lock-file-patterns)
      (when hi-lock-mode
        (hi-lock-mode -1))
      (dolist (hook (cdr hi-lock-global--owned-mode))
        (remove-hook 'change-major-mode-hook hook t)))
    (setq hi-lock-global--owned-mode nil)))

(defun hi-lock-global--install (name args)
  "Install the shared pattern NAME using ARGS and return its keyword."
  (let ((keyword (save-match-data
                   (save-restriction
                     (widen)
                     (apply #'hi-lock-global--add-keyword args)))))
    (when keyword
      ;; Hi Lock searches for file patterns when enabled, and this can run
      ;; from `after-change-functions', which must preserve match data.
      (save-match-data
        (hi-lock-global--enable-local-mode))
      (setf (alist-get name hi-lock-global--installed nil nil #'equal) keyword)
      (add-hook 'change-major-mode-hook #'hi-lock-global--clear-buffer nil t))
    keyword))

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
  (setq hi-lock-global--installed
        (cl-remove name hi-lock-global--installed :key #'car :test #'equal)))

(defun hi-lock-global--stop-tracking ()
  "Release hooks and local Hi Lock activation when no shared rules remain."
  (unless hi-lock-global--installed
    (remove-hook 'change-major-mode-hook #'hi-lock-global--clear-buffer t)
    (hi-lock-global--release-local-mode)))

(defun hi-lock-global--clear-buffer ()
  "Remove all sharing state and shared highlights from this buffer."
  (let ((hi-lock-global--inhibit t))
    (dolist (entry hi-lock-global--installed)
      (hi-lock-global--remove (car entry)))
    (remove-hook 'after-change-functions #'hi-lock-global--refresh t)
    (hi-lock-global--stop-tracking)))

(defun hi-lock-global--refresh (&rest _ignored)
  "Apply shared patterns missing from the current buffer."
  (when (and hi-lock-global-mode (not hi-lock-global--inhibit))
    (let ((hi-lock-global--inhibit t)
          pending)
      (if (hi-lock-global--buffer-excluded-p)
          (hi-lock-global--clear-buffer)
        (dolist (entry hi-lock-global-patterns)
          (let ((name (car entry)))
            (unless (hi-lock-global--keyword name)
              (setq hi-lock-global--installed
                    (cl-remove name hi-lock-global--installed :key #'car :test #'equal))
              (condition-case nil
                  (unless (hi-lock-global--install name (cdr entry))
                    (setq pending t))
                (invalid-regexp nil)))))
        (hi-lock-global--stop-tracking)
        (if pending
            (add-hook 'after-change-functions #'hi-lock-global--refresh nil t)
          (remove-hook 'after-change-functions #'hi-lock-global--refresh t))))))

(defun hi-lock-global--first-change ()
  "Schedule sharing after the first edit in an eligible buffer."
  (when (and hi-lock-global-mode
             hi-lock-global-patterns
             (not hi-lock-global--inhibit)
             (not (hi-lock-global--buffer-excluded-p)))
    (add-hook 'after-change-functions #'hi-lock-global--refresh nil t)))

(defun hi-lock-global--refresh-all ()
  "Apply missing shared patterns to existing buffers."
  (dolist (buffer (buffer-list))
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (hi-lock-global--refresh)))))

(defun hi-lock-global--set-pattern (function regexp &rest args)
  "Call FUNCTION with REGEXP and ARGS, or share the interactive pattern."
  (if (or hi-lock-global--inhibit (hi-lock-global--buffer-excluded-p))
      (apply function regexp args)
    (let* ((name (or (and (boundp 'hi-lock-interactive-lighters) (nth 2 args))
                     regexp))
           (shared (assoc name hi-lock-global-patterns)))
      (if shared
          ;; The first registration wins, even when made in another buffer.
          (hi-lock-global--refresh)
        ;; Compile the regexp before adding a keyword to any buffer, even
        ;; when Font Lock would otherwise defer matching until redisplay.
        (let ((search-spaces-regexp (nth 4 args))
              (subexp (nth 1 args)))
          (string-match-p regexp "")
          (unless (or (null subexp) (natnump subexp))
            (user-error "Hi Lock subexpression must be a nonnegative integer")))
        (let ((hi-lock-global--inhibit t))
          (unless (hi-lock-global--keyword name)
            (hi-lock-global--install name (cons regexp args)))
          (push (cons name (cons regexp args)) hi-lock-global-patterns))
        (hi-lock-global--refresh-all)))))

(defun hi-lock-global--delete-patterns (names)
  "Remove shared NAMES from the registry and every buffer."
  (let ((hi-lock-global--inhibit t))
    (dolist (name names)
      (setq hi-lock-global-patterns
            (cl-remove name hi-lock-global-patterns :key #'car :test #'equal)))
    (dolist (buffer (buffer-list))
      (when (buffer-live-p buffer)
        (with-current-buffer buffer
          (dolist (name names)
            (hi-lock-global--remove name))
          (hi-lock-global--stop-tracking)
          (when (and (memq #'hi-lock-global--refresh after-change-functions)
                     (cl-every (lambda (entry)
                                 (hi-lock-global--keyword (car entry)))
                               hi-lock-global-patterns))
            (remove-hook 'after-change-functions #'hi-lock-global--refresh t)))))))

;;;###autoload
(defun hi-lock-global-remove-pattern (name)
  "Remove the shared pattern NAME in every buffer, leaving local rules alone.
Interactively, select a shared name with completion.  With a prefix
argument, or when NAME is t, remove all shared patterns."
  (interactive
   (list (if current-prefix-arg
             t
           (unless hi-lock-global-patterns
             (user-error "No shared Hi Lock patterns"))
           (completing-read "Remove shared Hi Lock pattern: "
                            hi-lock-global-patterns nil t))))
  (cond
   ((eq name t)
    (hi-lock-global--delete-patterns (mapcar #'car hi-lock-global-patterns)))
   ((assoc name hi-lock-global-patterns)
    (hi-lock-global--delete-patterns (list name)))
   (t (user-error "No shared Hi Lock pattern named %s" name))))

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
          (hi-lock-global--delete-patterns names))))))

(defun hi-lock-global--revert-buffer (function &rest args)
  "Call FUNCTION with ARGS and reapply shared patterns after reverting."
  ;; Hi Lock reapplies buffer-local patterns while reverting; inhibit sharing
  ;; even when nothing is shared so that those patterns stay local.
  (unwind-protect
      (let ((hi-lock-global--inhibit t))
        (hi-lock-global--clear-buffer)
        (apply function args))
    (hi-lock-global--refresh)))

;;;###autoload
(define-minor-mode hi-lock-global-mode
  "Toggle sharing of interactive Hi Lock patterns between eligible buffers."
  :global t
  :lighter " HiG"
  :group 'hi-lock-global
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
      (when (buffer-live-p buffer)
        (with-current-buffer buffer
          (hi-lock-global--clear-buffer))))))

(defun hi-lock-global-unload-function ()
  "Disable sharing so that no advice, hook or shared highlight remains."
  (hi-lock-global-mode -1)
  ;; Continue with standard unloading.
  nil)

(provide 'hi-lock-global)

;;; hi-lock-global.el ends here
