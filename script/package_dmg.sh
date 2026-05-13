#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

APP_NAME="auc"
PROJECT="app/AgentUsesComputer.xcodeproj"
SCHEME="AgentUsesComputer"
CONFIGURATION="${CONFIGURATION:-Release}"
DERIVED_DATA=".build/xcode-dmg"
DIST_DIR="dist"
STAGING_DIR="$DIST_DIR/dmg-root"
DMG_PATH="$DIST_DIR/AgentUsesComputer.dmg"
CHECKSUM_PATH="$DMG_PATH.sha256"
VOLUME_NAME="Agent Uses Computer"
TEAM_ID="9J372EUGY8"
SIGNING_IDENTITY="Developer ID Application: Sumant Subrahmanya ($TEAM_ID)"
RELEASE_TAG="${1:-${RELEASE_TAG:-}}"
PUBLISH_RELEASE="${PUBLISH_RELEASE:-0}"
AUC_PACKAGE_PROFILE="${AUC_PACKAGE_PROFILE:-}"
AUC_DEMO_OPENAI_API_KEY="${AUC_DEMO_OPENAI_API_KEY:-}"
AUC_DEMO_BUDGET_LABEL="${AUC_DEMO_BUDGET_LABEL:-\$5 budget}"

usage() {
  cat <<'EOF'
Usage:
  NOTARY_PROFILE=<keychain-profile> script/package_dmg.sh [release-tag]

Environment:
  NOTARY_PROFILE   Required. Keychain profile created with xcrun notarytool store-credentials.
  PUBLISH_RELEASE  Set to 1 to create/update a GitHub release and upload the DMG.
  CONFIGURATION    Optional, defaults to Release.
  RELEASE_TAG      Optional tag when no positional tag is provided.
  AUC_PACKAGE_PROFILE
                  Set to openai-demo to bundle DemoReleaseConfig.json.
  AUC_DEMO_OPENAI_API_KEY
                  Required when AUC_PACKAGE_PROFILE=openai-demo. Use a throwaway capped key.
  AUC_DEMO_BUDGET_LABEL
                  Optional label shown in onboarding, defaults to "$5 budget".

Examples:
  NOTARY_PROFILE=MyNotaryProfile script/package_dmg.sh v0.2.0
  NOTARY_PROFILE=MyNotaryProfile PUBLISH_RELEASE=1 script/package_dmg.sh v0.2.0
  NOTARY_PROFILE=MyNotaryProfile AUC_PACKAGE_PROFILE=openai-demo AUC_DEMO_OPENAI_API_KEY=sk-... script/package_dmg.sh v0.2.1-openai-demo
EOF
}

require_tool() {
  local tool="$1"
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "Missing required tool: $tool" >&2
    exit 127
  fi
}

validate_clean_staging() {
  local leaked
  leaked="$(find "$STAGING_DIR" \
    \( -name 'run-history.jsonl' \
       -o -name 'task-records.json' \
       -o -name 'Outputs' \
       -o -name 'workspace' \
       -o -name 'agent-runs' \
       -o -name 'openai-runs' \) \
    -print)"
  if [[ -n "$leaked" ]]; then
    echo "Refusing to package DMG because staging contains local runtime state:" >&2
    echo "$leaked" >&2
    exit 3
  fi
}

require_tool xcodebuild
require_tool hdiutil
require_tool codesign
require_tool spctl
require_tool shasum
require_tool xcrun

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

if [[ -z "${NOTARY_PROFILE:-}" ]]; then
  echo "NOTARY_PROFILE is required." >&2
  echo "Create one with:" >&2
  echo "  xcrun notarytool store-credentials <profile-name> --apple-id <apple-id> --team-id $TEAM_ID" >&2
  exit 2
fi

if [[ "$PUBLISH_RELEASE" == "1" && -z "$RELEASE_TAG" ]]; then
  echo "A release tag is required when PUBLISH_RELEASE=1." >&2
  usage >&2
  exit 2
fi

if [[ "$PUBLISH_RELEASE" == "1" ]]; then
  require_tool gh
fi

rm -rf "$STAGING_DIR" "$DMG_PATH" "$CHECKSUM_PATH"
mkdir -p "$STAGING_DIR"

xcodebuild \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination 'platform=macOS' \
  -derivedDataPath "$DERIVED_DATA" \
  build

APP_PATH="$DERIVED_DATA/Build/Products/$CONFIGURATION/$APP_NAME.app"
if [[ ! -d "$APP_PATH" ]]; then
  echo "Built app not found: $APP_PATH" >&2
  exit 1
fi

rm -f "$APP_PATH/Contents/Resources/DemoReleaseConfig.json"
if [[ "$AUC_PACKAGE_PROFILE" == "openai-demo" ]]; then
  if [[ -z "$AUC_DEMO_OPENAI_API_KEY" ]]; then
    echo "AUC_DEMO_OPENAI_API_KEY is required when AUC_PACKAGE_PROFILE=openai-demo." >&2
    echo "Use a throwaway, budget-capped key and revoke it after the demo window." >&2
    exit 2
  fi
  RELEASE_VERSION="${RELEASE_TAG:-${AUC_RELEASE_VERSION:-openai-demo}}"
  RESOURCES_DIR="$APP_PATH/Contents/Resources"
  mkdir -p "$RESOURCES_DIR"
  python3 - "$RESOURCES_DIR/DemoReleaseConfig.json" "$RELEASE_VERSION" "$AUC_DEMO_OPENAI_API_KEY" "$AUC_DEMO_BUDGET_LABEL" <<'PY'
import json
import sys

path, version, key, budget = sys.argv[1:5]
with open(path, "w", encoding="utf-8") as f:
    json.dump(
        {
            "profile": "openai-demo",
            "releaseVersion": version,
            "seededOpenAIAPIKey": key,
            "demoBudgetLabel": budget,
        },
        f,
        indent=2,
    )
    f.write("\n")
PY
  codesign --force --deep --options runtime \
    --entitlements "app/AgentUsesComputer/AgentUsesComputer.entitlements" \
    --sign "$SIGNING_IDENTITY" \
    --timestamp \
    "$APP_PATH"
fi

codesign --verify --deep --strict --verbose=2 "$APP_PATH"

ditto "$APP_PATH" "$STAGING_DIR/$APP_NAME.app"
ln -s /Applications "$STAGING_DIR/Applications"
validate_clean_staging

hdiutil create \
  -volname "$VOLUME_NAME" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

codesign --force --sign "$SIGNING_IDENTITY" --timestamp "$DMG_PATH"
codesign --verify --verbose=2 "$DMG_PATH"

xcrun notarytool submit "$DMG_PATH" \
  --keychain-profile "$NOTARY_PROFILE" \
  --wait

xcrun stapler staple "$DMG_PATH"
xcrun stapler validate "$DMG_PATH"
spctl --assess --type open --context context:primary-signature --verbose "$DMG_PATH"

shasum -a 256 "$DMG_PATH" > "$CHECKSUM_PATH"

if [[ "$PUBLISH_RELEASE" == "1" ]]; then
  RELEASE_TITLE="AUC $RELEASE_TAG"
  RELEASE_NOTES="$(mktemp)"
  cat > "$RELEASE_NOTES" <<EOF
# AUC $RELEASE_TAG

Native Swift macOS release with the OpenAI agent tool loop:

- OpenAI chooses registered AUC tools step by step.
- Swift executes local Mac actions, file/document operations, and safety checks.
- Messages and Mail sends remain confirmation-gated.
- Includes notarized and stapled DMG for macOS distribution.
EOF

  if gh release view "$RELEASE_TAG" >/dev/null 2>&1; then
    gh release upload "$RELEASE_TAG" "$DMG_PATH" "$CHECKSUM_PATH" --clobber
  else
    gh release create "$RELEASE_TAG" "$DMG_PATH" "$CHECKSUM_PATH" \
      --title "$RELEASE_TITLE" \
      --notes-file "$RELEASE_NOTES"
  fi
  rm -f "$RELEASE_NOTES"
fi

echo "Created notarized DMG: $DMG_PATH"
echo "Checksum: $CHECKSUM_PATH"
