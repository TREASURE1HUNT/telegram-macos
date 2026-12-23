#!/usr/bin/env bash
set -euo pipefail

mode="${1:-}"
case "$mode" in
  full|source) ;;
  *) printf 'usage: %s {full|source}\n' "$0" >&2; exit 2 ;;
esac
test "$(uname -s)" = Darwin
repo="$(git rev-parse --show-toplevel)"
proof="$repo/.github/native-proof-2399"
scratch="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/native-proof-2399.XXXXXX")"
echo "Harness mode: $mode"
echo "Source commit: $(git -C "$repo" rev-parse HEAD^)"
echo "Harness location: $scratch"
mkdir -p "$scratch/Tests/NativeProofTests"
cp "$proof/Package.swift" "$scratch/Package.swift"
cp "$proof/NativeProofTests.swift" "$proof/EditorDomainStubs.swift" "$scratch/Tests/NativeProofTests/"
cp "$repo/packages/StoriesUI/Sources/StoriesUI/StoryCreationCoordinates.swift" "$scratch/Tests/NativeProofTests/"
cp "$repo/packages/ImageCanvasUI/Sources/ImageCanvasUI/EditVideoController.swift" "$scratch/Tests/NativeProofTests/"
if [[ "$mode" == source ]]; then
  cp "$repo/packages/PlatformMac/Sources/PlatformMac/MacImage.swift" "$scratch/Tests/NativeProofTests/"
  cp "$proof/MacPlatformStub.swift" "$scratch/Tests/NativeProofTests/"
fi
export PROOF_REPOSITORY="$repo" PROOF_MODE="$mode"
swift test --package-path "$scratch" --scratch-path "$scratch/build" --jobs 3
