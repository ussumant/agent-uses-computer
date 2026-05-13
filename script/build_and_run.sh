#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
DEMO_MODE=0
APP_NAME="auc"
PROJECT="app/AgentUsesComputer.xcodeproj"
SCHEME="AgentUsesComputer"
DERIVED_DATA=".build/xcode-derived"
BUNDLE_PATH="$DERIVED_DATA/Build/Products/Debug/$APP_NAME.app"
BUNDLE_ID="com.sumant.AgentUsesComputer"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

usage() {
  echo "usage: $0 [run|--demo|--debug|--logs|--telemetry|--verify|--demo-verify]" >&2
}

stop_app() {
  osascript -e 'quit app "auc"' >/dev/null 2>&1 &
  local quit_pid=$!
  for _ in {1..20}; do
    if ! pgrep -x "$APP_NAME" >/dev/null 2>&1; then
      break
    fi
    sleep 0.1
  done
  kill "$quit_pid" >/dev/null 2>&1 || true
  pkill -x "$APP_NAME" >/dev/null 2>&1 || true
}

build_app() {
  xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -destination 'platform=macOS' \
    -derivedDataPath "$DERIVED_DATA" \
    build
}

open_app() {
  if [[ "$DEMO_MODE" == "1" ]]; then
    /usr/bin/open -n "$BUNDLE_PATH" --args --demo-mode
  else
    /usr/bin/open -n "$BUNDLE_PATH"
  fi
}

stop_app
build_app

case "$MODE" in
  run)
    open_app
    ;;
  --demo|demo)
    DEMO_MODE=1
    open_app
    ;;
  --debug|debug)
    lldb -- "$BUNDLE_PATH/Contents/MacOS/$APP_NAME"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 2
    pgrep -x "$APP_NAME" >/dev/null
    echo "$APP_NAME is running."
    ;;
  --demo-verify|demo-verify)
    DEMO_MODE=1
    open_app
    sleep 2
    pgrep -x "$APP_NAME" >/dev/null
    echo "$APP_NAME is running in demo mode."
    ;;
  *)
    usage
    exit 2
    ;;
esac
