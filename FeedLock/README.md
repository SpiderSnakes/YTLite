# FeedLock

Workaround for a YouTube Plus 6.0 launch crash ([dayanch96/YTLite#864](https://github.com/dayanch96/YTLite/issues/864)).

## Why

`+[FeedManager elementDataForRenderer:data:]`, YouTube Plus's feed filter, reads and writes a static cache
with no lock. YouTube calls it from its parallel element preparation (`dispatch_apply`): about 110–120 calls
from 7–11 threads in the first 20 seconds, up to 3 at the same time. About 4% of launches crash 3–4 s in
(`objc_retain` of a freed object, double release in `objc_storeStrong`, unrecognized selector).

FeedLock wraps the method in a recursive lock, so the calls run one at a time.

## Measured

On an iPhone 16 Pro Max, YouTube 21.47.6, YouTube Plus 6.0, alternating launches:
0 crashes in 114 launches with the lock, 3 in 114 without it (Fisher p ≈ 0.13: a trend, not yet proof).

## Use

- Shipped as `feedlock.deb` at the repository root. The CI injects every root `*.deb` into the IPA.
- Prints `[FL] lock on FeedManager` at launch, or `[FL] inactive: FeedManager not found` if the method is gone.
- Launch argument `-flMode off`: no hook, to compare with and without the lock.

## Removal

Delete `FeedLock/` and `feedlock.deb` once a YouTube Plus release fixes #864. Until then, leaving it in is
harmless: if the method is already safe, the lock only serializes it; if the method disappears, nothing is hooked.
