#!/usr/bin/env bash
# Swift static sanity check (orchestrator, 2026-12-24). No Swift toolchain exists in this workspace,
# so this greps for APIs that are iOS 17+/16.1+, banned by INTERFACES §3, or known CI-breakers.
# Usage: bash docs/pipeline/swift_static_check.sh [path ...]   (default: ios/)
# Prints offending lines and exits 1, or prints "SWIFT STATIC CHECK: clean" and exits 0.
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
if [ $# -gt 0 ]; then TARGETS=("$@"); else TARGETS=("$ROOT/ios"); fi
PATTERN='@Observable\b|@Bindable\b|SwiftData|#Preview|ContentUnavailableView|sensoryFeedback|symbolEffect|phaseAnimator|keyframeAnimator|containerRelativeFrame|scrollTargetBehavior|listSectionSpacing|\.fontDesign\(|\.topBarTrailing|\.topBarLeading|\.rect\(cornerRadius|onChange\(of:[^)]*initial:|\.onChange\(of:[^)]*\) *\{ *[A-Za-z_]+ *, *[A-Za-z_]+ *in|^import (Observation|SwiftData)|SWIFT_DEFAULT_ACTOR_ISOLATION|SWIFT_APPROACHABLE_CONCURRENCY'
FOUND=0
while IFS= read -r -d '' f; do
  if grep -nE "$PATTERN" "$f" >/tmp/swift_static_hits 2>/dev/null; then
    sed "s|^|$f:|" /tmp/swift_static_hits
    FOUND=1
  fi
done < <(find "${TARGETS[@]}" -type f \( -name '*.swift' -o -name 'project.yml' \) -print0 2>/dev/null)
if [ "$FOUND" -ne 0 ]; then echo "SWIFT STATIC CHECK: FAILED"; exit 1; fi
echo "SWIFT STATIC CHECK: clean"
