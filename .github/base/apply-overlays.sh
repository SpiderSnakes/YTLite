#!/usr/bin/env bash
# Applies our additions (open pull requests to upstream repos) on top of the upstream build, until upstream has them.
# Run from the workspace root, after .github/actions/build-tweaks: the tweak clones and the *.deb files are there.
# Usage: apply-overlays.sh <list>   (format: see overlays.txt)
# Needs: gh (GH_TOKEN), git, dpkg-deb, md5sum; MAKE=gmake on macOS.
# For each addition:
#   PR merged                      → skipped, upstream's version is used
#   diff already present upstream  → skipped (it reverse-applies cleanly)
#   diff applies                   → applied, the tweak is rebuilt (or ytplus.deb repacked)
#   diff no longer applies         → warning, upstream's version is used, the build goes on
#   PR closed without merge        → still applied, with a warning (keep it or drop it from the list)
set -euo pipefail
list=${1:?usage: apply-overlays.sh <list>}
MAKE=${MAKE:-make}
summary=${GITHUB_STEP_SUMMARY:-/dev/stdout}
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
bundle="layout/Library/Application Support/YTLite.bundle"

note() { echo "| $1 | $2 |" >> "$summary"; }
warn() { echo "::warning title=$1::$2"; }
apply_diff() { # dir diff → present | applied | conflict
  if git -C "$1" apply --check -R "$2" 2>/dev/null; then echo present
  elif git -C "$1" apply "$2" 2>/dev/null; then echo applied
  else echo conflict; fi
}

{ echo "### Our additions"; echo; echo "| Addition | Result |"; echo "|---|---|"; } >> "$summary"
n=0
while read -r -u 3 kind repo pr dir deb flags || [[ -n "${kind:-}" ]]; do
  [[ -z "${kind:-}" || "$kind" == \#* ]] && continue
  name="$repo#$pr"; n=$((n + 1))
  if ! state=$(gh api "repos/$repo/pulls/$pr" --jq 'if .merged then "merged" else .state end'); then
    warn "$name" "PR state unavailable: skipped"; note "$name" "⚠️ skipped (GitHub API)"; continue
  fi
  if [[ "$state" == merged ]]; then note "$name" "merged upstream → upstream version"; continue; fi
  [[ "$state" == closed ]] && warn "$name" "PR closed without merge: still applied, keep it or drop it from the list"
  diff="$work/$n.diff"
  gh api "repos/$repo/pulls/$pr" -H "Accept: application/vnd.github.diff" > "$diff"

  case "$kind" in
    tweak)
      if [[ ! -d "$dir" ]]; then note "$name" "tweak not in this build"; continue; fi
      result=$(apply_diff "$dir" "$diff")
      case "$result" in
        present) note "$name" "already upstream" ;;
        conflict) warn "$name" "diff no longer applies: upstream version kept"; note "$name" "⚠️ no longer applies → upstream version" ;;
        applied)
          rm -rf "$dir/packages"
          # $deb still holds upstream's build (from build-tweaks): it is only replaced if the rebuild succeeds.
          # shellcheck disable=SC2086 # make arguments, one per word
          if (cd "$dir" && $MAKE clean package DEBUG=0 FINALPACKAGE=1 ${flags:-}); then
            mv "$dir"/packages/*.deb "$deb"; note "$name" "applied ($state PR), $deb rebuilt"
          else
            warn "$name" "rebuild failed: upstream version kept"; note "$name" "⚠️ rebuild failed → upstream version"
          fi
          rm -rf "$dir/packages" ;;
      esac ;;

    ytplus)
      if [[ ! -f ytplus.deb ]]; then note "$name" "no ytplus.deb"; continue; fi
      src="$work/ytlite-$n"
      git clone --quiet -n --depth=1 --filter=tree:0 "https://github.com/$repo" "$src"
      git -C "$src" sparse-checkout set --no-cone "$bundle"
      git -C "$src" checkout --quiet
      result=$(apply_diff "$src" "$diff")
      case "$result" in
        present) note "$name" "already upstream" ;;
        conflict) warn "$name" "diff no longer applies: upstream version kept"; note "$name" "⚠️ no longer applies → upstream version" ;;
        applied)
          debdir="$work/deb-$n"; dpkg-deb -R ytplus.deb "$debdir"
          langs=$(grep -oE 'YTLite\.bundle/[^/]+\.lproj' "$diff" | sed 's#.*/##' | sort -u)
          for l in $langs; do
            rm -rf "$debdir/Library/Application Support/YTLite.bundle/$l"
            cp -R "$src/$bundle/$l" "$debdir/Library/Application Support/YTLite.bundle/"
          done
          (cd "$debdir" && find . -type f -not -path "./DEBIAN/*" -exec md5sum {} + | sort -k 2 \
            | sed 's/\.\/\(.*\)/\1/' > DEBIAN/md5sums)
          rm ytplus.deb; dpkg-deb --root-owner-group -b "$debdir" ytplus.deb >/dev/null
          note "$name" "applied ($state PR): $(echo "$langs" | tr '\n' ' ')in ytplus.deb" ;;
      esac ;;

    *) warn "$name" "unknown kind '$kind': skipped"; note "$name" "⚠️ unknown kind" ;;
  esac
done 3< "$list"
