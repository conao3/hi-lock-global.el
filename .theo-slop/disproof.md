# Stage 2 independent disproof

Reviewed commit `0f74ab12c0438f91619466be3ae79bb2dc7c9ac9`.

2 survived, 1 disproved, 0 vetoed.

Counts cover F1-F3 from audit.json. Reviewed the six Stage 1 files, source, 17 tests, README, build and CI configuration via GitHub. Cloud provisioning failed before shell startup. Verification uses static control flow, pinned Cort source and reported samples. No fresh Emacs runs.

## F1 Conditional false passes (survived)

`hi-lock-global-tests.el:132-144,184-232`

Cort at 8c32160e evaluates both operands and dispatches :equal to equal. Without interactive lighters, lines 134 and 143 both return nil. On Emacs 26, lines 186/211 and 216/231 do the same. Each skips the fixture yet passes. Emacs 26.1 is supported (source line 8). The modern matrix cannot establish coverage there. Report skips or conditionally register these cases while keeping every capable assertion. The revert test at 346 still checks registry and peer state.

## F2 Ownership checks during unhighlighting (disproved)

`hi-lock-global.el:77-80,180-196,271-325`

Line 311 selects a shared name. The t path bypasses that decision and needs the per-keyword check at 319 before Font Lock cleanup. Native removal at 323 can change state. Deletion then visits every buffer, including peers with independent same-name rules, so line 190 must check current object identity again. Direct removal at 287 also reaches this path. Tests at 61, 77 and 319 exercise narrowing, collisions and bulk removal. One repeated single-name lookup proves neither a defect nor a measured win. Reject consolidation.

## F3 Stale edit hook after selective deletion (survived)

`hi-lock-global.el:125-137,198-202,212-239,271-303`

The fixture at test lines 31-47 already contains shared and lacks absent. In an overlay peer, shared installs and absent returns nil, so refresh sets pending and adds the local edit hook. Removing absent leaves shared live. Stop-tracking only handles mode state and major-mode cleanup, and the nonempty registry bypasses line 284. The hook survives with zero pending rules until refresh clears it at 231. This is a bounded cleanup defect. No highlight loss or timing gain is established. Check hook membership immediately before another refresh. Repeat with a second missing rule and require its hook and successful installation on edit. Respect local same-name keywords and first-change scheduling. Tests at 184 and 234 cover retry and disable, leaving selective cleanup untested.

## Supplemental leads rejected for implementation

### 10wh.md

Recomputed all ten ratios from the supplied samples. The minimum is 9.7210x and median 17.4297x. For 512 distinct hits, lines 77-80 and 219-221 require 131328 lighter comparisons versus 512 index inserts and 512 probes. The temporary implementation is absent. No independent timing or equivalence run was possible. Keep this stress result separate from approved changes. Preserve first-match semantics, legacy fallback, misses and updates during installation.

### ci-wins.md

Workflow lines 4-33 and Makefile lines 36-43 show one build and test per version. Cancellation depends on overlapping PR runs and saves zero on an isolated run. Neither cache restoration nor timeouts demonstrate a deterministic gain. No workflow or lock change.

## Compatibility and veto review

Preserve the hi-lock-global feature and group, hi-lock-global-mode command, variable and hook, hi-lock-global-remove-pattern including t, hi-lock-global-exclude-buffer-regexp, hi-lock-global-patterns and hi-lock-global-unload-function. Keep autoloads, advice, hook lifecycle and local pattern precedence (README lines 17-29 and 38-55). No source, test or workflow changes. No victim sleeps or cancellation children found.
