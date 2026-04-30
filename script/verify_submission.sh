#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

require_tool() {
  local tool="$1"
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "Missing required tool: $tool" >&2
    exit 127
  fi
}

require_tool swift
require_tool xcodebuild
require_tool osascript
require_tool pgrep

echo "==> Running AgentCore tests"
(
  cd cli
  swift test
)

echo "==> Building macOS app"
xcodebuild \
  -project app/AgentUsesComputer.xcodeproj \
  -scheme AgentUsesComputer \
  -destination 'platform=macOS' \
  CODE_SIGNING_ALLOWED=NO \
  build

echo "==> Building and launching demo mode"
./script/build_and_run.sh --demo-verify

echo "==> Submission verification passed"
