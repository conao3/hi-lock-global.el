# Stage 1 audit

The full package and test file contain 17 Cort cases. All 170 timed case executions passed under Emacs 30.1. The median process took 0.159696 s. See baseline.json for scope and raw times. No deletions or behavior changes are proposed for this pass.

## F1. Three compatibility guards can count skipped work as success

At hi-lock-global-tests.el lines 132, 184 and 214, the same condition surrounds both sides of an equality. Without interactive lighters the named case passes without running its body. Below Emacs 27 the two subexpression cases do likewise. All three bodies run on the measured VM. Verify explicit skip reporting or conditional registration on older versions. Keep the assertions on capable versions. The revert case at line 346 still checks registry and peer state even when its local face check is unavailable.

## F2. Keyword ownership checks repeat during removal

At hi-lock-global.el lines 190, 311 and 318, ownership requires a non-nil live keyword identical to the installed object. Single-name removal looks it up twice before calling native code. A private lookup returning the owned keyword could centralize this test. Preserve the post-native check because native removal can change the live keyword. Verify same-name local highlights and remove-all behavior before consolidation.

## F3. Selective deletion can leave a redundant edit hook

At hi-lock-global.el lines 273-284, deletion drops the refresh hook only when the global registry becomes empty. In an overlay buffer with one matching and one missing rule, removing the missing rule leaves no pending work. The next refresh at lines 212-231 clears the hook. Impact is an extra refresh or retained hook until that point.

Run this expression after loading hi-lock-global-tests.el on Emacs 30.1.

```elisp
(hi-lock-global-test--with-buffers
  (hi-lock-global-mode 1)
  (with-current-buffer left
    (highlight-regexp "shared" 'hi-yellow)
    (highlight-regexp "absent" 'hi-pink)
    (hi-lock-global-remove-pattern "absent"))
  (with-current-buffer right
    (list (mapcar #'car hi-lock-global-patterns)
          after-change-functions
          (mapcar #'car hi-lock-interactive-lighters))))
```

Observed `(("shared") (hi-lock-global--refresh t) ("shared"))`. Verify that any cleanup still tracks a second missing rule when one remains.

## Remaining checks

No unconditional pass, redundant wrapper, code-restating comment, dead compatibility path or fixed sleep identified. Emacs 26.1 remains supported. The fixture isolates buffers and cleans up on errors. The face helper widens and deduplicates faces, so it measures presence and order only. The subexpression and zero-width cases separately check positions. No child-process sleep requires a veto.
