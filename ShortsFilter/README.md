# ShortsFilter

Small companion tweak for YouTube Plus: hides Shorts in feeds and lists **except in the watch history**.

Verified on device (YouTube 21.47.6, 2026-11-29): Shorts shelves removed on home, subscriptions, search
and channel pages; watch history untouched (opened by link and from the You tab). Watch-next suggestions go
through the same hook, but no Shorts appeared there during the tests, so they are not verified yet. Known limit: a Short thumbnail inside a
search channel card stays (it is part of a single element).

## Why

On YouTube 21.47.6, YouTube Plus 6.0's "Hide Shorts" option empties the watch history (only the date
headers remain). In the history, each day is one `YTIItemSectionRenderer` that holds both the regular
videos (`list_item.eml`) and the watched Shorts (`history-shorts-shelf-item-<id>`), so removing a
section because it contains Shorts removes the whole day. The old open-source code exempted
`history*`, a marker that no longer appears.

## How

- Hooks `YTInnerTubeCollectionViewController` (`addSectionsFromArray:`,
  `displaySectionsWithReloadingSectionControllerByRenderer:`) and removes Shorts from the data before
  display. Approach inspired by [YouMod](https://github.com/Tonwalter888/YouMod); code written from scratch.
- Shorts markers: `shorts_video_cell.eml` and `…shorts-shelf-item-<id>` (plus the legacy `shorts_shelf.eml`).
  Icons such as `shorts_24pt` are not Shorts.
- History is protected twice: page `FEhistory` (`_browseIdentifier`) and the
  `history-shorts-shelf-item` marker.
- Mixed blocks lose only their Shorts; a block left with only a header, divider or tombstone is removed.
  When a shelf's items cannot be reached, it is removed only if it is made of Shorts alone.
- Rules are pure functions (`Rules.m`) with unit tests run on macOS (`tests/RulesTests.m`).

Launch arguments: `-sfMode active|observe|off` (default `active`; `observe` removes nothing and logs
what it sees), `-sfLog YES`. Log: `Documents/ShortsFilter.log` in the app container.

## In this fork

The CI injects every `*.deb` at the repository root (`main.yml`, "Inject tweaks into IPA"), so
`shortsfilter.deb` (built from this folder with Theos: `make package DEBUG=0 FINALPACKAGE=1`) is included in
every build without changing the workflow. If that loop or the checkout changes upstream, the filter silently
drops out: check the IPA contains `Frameworks/ShortsFilter.dylib`. Use it with YouTube Plus's "Hide Shorts"
turned **off**.
