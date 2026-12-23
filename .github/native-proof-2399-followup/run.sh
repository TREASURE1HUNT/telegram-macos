#!/usr/bin/env bash
set -euo pipefail

mode="${1:-}"
case "$mode" in
  baseline|focused|modern) ;;
  *) printf 'usage: %s {baseline|focused|modern}\n' "$0" >&2; exit 2 ;;
esac
test "$(uname -s)" = Darwin
repo="$(git rev-parse --show-toplevel)"
proof="$repo/.github/native-proof-2399-followup"
test "$(git -C "$repo" rev-parse HEAD^)" = "$REVIEW_HEAD"
scratch="$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/native-proof-2399-$mode.XXXXXX")"

if [[ "$mode" == baseline ]]; then
  git -C "$repo" -c protocol.file.allow=never fetch --depth=1 --no-tags https://github.com/TelegramMessenger/telegram-macos.git "$UPSTREAM_BASE"
  test "$(git -C "$repo" rev-parse FETCH_HEAD)" = "$UPSTREAM_BASE"
  mkdir -p "$scratch/base"
  git -C "$repo" archive "$UPSTREAM_BASE" packages/PlatformServices | tar -xf - -C "$scratch/base"
  result=0
  swift test --package-path "$scratch/base/packages/PlatformServices" --scratch-path "$scratch/build" --jobs 3 \
    --filter testHomeTrashKeepsTheOriginalPathAndDate 2>&1 | tee "$scratch/baseline.log" || result=$?
  test "$result" -ne 0
  grep -E 'testHomeTrashKeepsTheOriginalPathAndDate.*XCTAssertEqual failed' "$scratch/baseline.log" | grep -F '%D0%B5%CC%88' | grep -F '%D1%91'
  grep -E 'Executed 1 test, with 1 failure \(0 unexpected\)' "$scratch/baseline.log"
  echo "Confirmed: exact upstream base reproduces the pre-existing APFS NFC/NFD assertion."
  exit 0
fi

if [[ "$mode" == focused ]]; then
  package="$repo/packages/PlatformServices"
  suite='PlatformRegistryTests|LinuxInputTests|LinuxKeyboardLanguagesTests|LinuxRunningApplicationTests|LinuxScreensTests|PortalWorkspaceTests|WindowsInputTests|WindowsScreensTests|WindowsFilePanelsTests'
  swift test --package-path "$package" --scratch-path "$scratch/build" --jobs 3 list | tee "$scratch/discovered.txt"
  test "$(grep -c 'testHomeTrashKeepsTheOriginalPathAndDate' "$scratch/discovered.txt")" -ge 1
  if grep -F 'testSingleLongGraphemeLeavesRoomForInfoSuffixAndCollisionNumber' "$scratch/discovered.txt"; then
    echo 'The Linux-only long-grapheme fixture was unexpectedly discovered on macOS.' >&2
    exit 1
  fi
  IFS='|' read -r -a expected <<< "$suite"
  for class in "${expected[@]}"; do grep -q "$class" "$scratch/discovered.txt"; done
  echo 'Excluding DesktopTrashTests on macOS: APFS normalizes file names and rejects the Linux-specific long combining-grapheme fixture before the trash implementation is reached.'
  swift test --package-path "$package" --scratch-path "$scratch/build" --skip-build \
    --filter "$suite" 2>&1 | tee "$scratch/focused.log"
  grep -E 'Executed [1-9][0-9]* tests?, with 0 failures' "$scratch/focused.log"
  exit 0
fi

test "$(git -C "$repo" ls-tree "$REVIEW_HEAD" packages/Loom | awk '{print $1, $2, $3}')" = "160000 commit $LOOM_PIN"
stage="$scratch/exact"
mkdir -p "$stage" "$stage/harness/Tests/NativeProofTests"
git -C "$repo" archive "$REVIEW_HEAD" packages/PlatformMac packages/PlatformServices packages/PlatformIsolation packages/BoundedInflate | tar -xf - -C "$stage"
mkdir -p "$stage/packages/Loom"
git -C "$stage/packages/Loom" init -q
git -C "$stage/packages/Loom" -c protocol.file.allow=never fetch --depth=1 --no-tags https://github.com/TelegramMessenger/Loom.git "$LOOM_PIN"
git -C "$stage/packages/Loom" checkout --detach FETCH_HEAD
test "$(git -C "$stage/packages/Loom" rev-parse HEAD)" = "$LOOM_PIN"
cp "$proof/Package.swift" "$stage/harness/Package.swift"
for file in NativeProofTests.swift EditorDomainStubs.swift; do cp "$proof/$file" "$stage/harness/Tests/NativeProofTests/$file"; done
for file in packages/StoriesUI/Sources/StoriesUI/StoryCreationCoordinates.swift packages/ImageCanvasUI/Sources/ImageCanvasUI/EditVideoController.swift; do
  git -C "$repo" show "$REVIEW_HEAD:$file" > "$stage/harness/Tests/NativeProofTests/${file##*/}"
done
manifest="$stage/packages/PlatformMac/Package.swift"
git -C "$repo" show "$REVIEW_HEAD:packages/PlatformMac/Package.swift" | cmp - "$manifest"

fingerprint() {
  python3 - "$stage" <<'PY'
from pathlib import Path
import hashlib
import os
import sys
root = Path(sys.argv[1])
trees = [path / "Sources" for path in (root / "packages").iterdir()]
for path in sorted([file for tree in trees for file in tree.rglob("*") if file.is_file() or file.is_symlink()] + [
    root / "harness/Tests/NativeProofTests/StoryCreationCoordinates.swift",
    root / "harness/Tests/NativeProofTests/EditVideoController.swift",
]):
    data = os.fsencode(os.readlink(path)) if path.is_symlink() else path.read_bytes()
    print(hashlib.sha256(data).hexdigest(), path.relative_to(root))
PY
}
fingerprint > "$scratch/production.before"
python3 - "$manifest" <<'PY'
from pathlib import Path
import sys
path = Path(sys.argv[1])
before = path.read_text()
old, new = "platforms: [.macOS(.v10_13)]", 'platforms: [.macOS("14.0")]'
assert before.count(old) == 1
path.write_text(before.replace(old, new))
PY
echo 'Proof-only manifest override: PlatformMac minimum raised from macOS 10.13 to 14. Production sources, including AuthenticationServices glue, are unchanged.'
grep -F 'platforms: [.macOS("14.0")]' "$manifest"
export PROOF_REPOSITORY="$stage" PROOF_MODE=full
result=0
swift test --package-path "$stage/harness" --scratch-path "$scratch/build" --jobs 3 || result=$?
fingerprint > "$scratch/production.after"
cmp "$scratch/production.before" "$scratch/production.after"
echo "Verified $(wc -l < "$scratch/production.before" | tr -d " ") staged production source hashes match before and after."
shasum -a 256 "$scratch/production.after"
exit "$result"
