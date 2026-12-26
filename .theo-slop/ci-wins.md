# CI execution time

One conditional opportunity applies to test.yml. PR concurrency keyed by workflow and PR number with cancellation of superseded runs can avoid remaining work on older commits. Keep master pushes independent. A single uninterrupted run saves 0 s.

On this VM three fresh invocations of `git clone --depth 1 https://github.com/conao3/keg.el DEST` took 0.581763122, 0.478073550 and 0.563105939 s by monotonic wall clock. Cancelling one obsolete three-leg run before all three clones avoids 1.622942611 aggregate runner-seconds of clone work at those rates. This excludes queue time, cancellation overhead and all other steps. Parallel legs overlap. Hosted-runner savings depend on network and cancellation timing. Applied savings are 0 s.

The matrix covers 29.4, 31.1 and allowed-failure snapshot. Each runs make test once with one build prerequisite. No duplicate build, serialized jobs flag, Nix, Cargo or explicit source compilation of CI tools appears. Keg and package downloads have no explicit cache. Caching a floating Keg HEAD needs invalidation and measured restore costs. No cache win is counted. No job timeout is specified. A timeout bounds stalls but saves 0 s on normal runs.

Both uses entries are release tags (actions/checkout@v7.0.1 and purcell/setup-emacs@v8.0) covered by actions.lock. Workflow and lock remain unchanged.
