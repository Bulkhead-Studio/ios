#!/usr/bin/env bash
# Drydock — Reusable Wi-Fi build, install, and launch script for Bulkhead Studio iOS apps.
# INVARIANT: Never hardcode Team IDs, device UDIDs, or ASC credentials; read Config/LocalSigning.xcconfig
# (or env / optional 1Password CLI reference) and clean up any ephemeral .p8 key file on exit.
set -euo pipefail

if [[ $# -lt 3 ]]; then
  echo "Usage: $0 <app-dir> <scheme> <bundle-id> [--console]" >&2
  exit 2
fi

APP_DIR="$1"
SCHEME="$2"
BUNDLE_ID="$3"
CONSOLE_FLAG="${4:-}"

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
LOCAL_SIGNING="$REPO_ROOT/Config/LocalSigning.xcconfig"

read_xcconfig_val() {
  local key="$1"
  [[ -f "$LOCAL_SIGNING" ]] || return 0
  awk -F= -v k="$key" '
    $0 ~ "^[[:space:]]*" k "[[:space:]]*=" {
      val = substr($0, index($0, "=") + 1)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
      print val
    }
  ' "$LOCAL_SIGNING" | tail -n1
}

ASC_KEY_PATH="${ASC_KEY_PATH:-$(read_xcconfig_val ASC_KEY_PATH)}"
ASC_KEY_ID="${ASC_KEY_ID:-$(read_xcconfig_val ASC_KEY_ID)}"
ASC_ISSUER_ID="${ASC_ISSUER_ID:-$(read_xcconfig_val ASC_ISSUER_ID)}"
ASC_OP_VAULT="${ASC_OP_VAULT:-$(read_xcconfig_val ASC_OP_VAULT)}"
ASC_OP_ITEM="${ASC_OP_ITEM:-$(read_xcconfig_val ASC_OP_ITEM)}"

ASC_TMP_DIR=""
cleanup() {
  if [[ -n "$ASC_TMP_DIR" && -d "$ASC_TMP_DIR" ]]; then
    rm -rf "$ASC_TMP_DIR"
  fi
}
trap cleanup EXIT

XCODEBUILD_AUTH_ARGS=()

if [[ -z "$ASC_KEY_PATH" && -n "$ASC_OP_VAULT" && -n "$ASC_OP_ITEM" ]]; then
  if command -v op >/dev/null 2>&1; then
    ASC_TMP_DIR="$(mktemp -d)"
    chmod 700 "$ASC_TMP_DIR"
    op item get "$ASC_OP_ITEM" --vault "$ASC_OP_VAULT" --format json > "$ASC_TMP_DIR/item.json"
    read -r OP_REF PARSED_KEY_ID PARSED_ISSUER_ID < <(python3 - "$ASC_TMP_DIR/item.json" <<'PY'
import json, re, sys
d = json.load(open(sys.argv[1]))
fields = {
    (f.get("label") or "").strip().lower().replace("_", "-").replace(" ", "-"): (f.get("value") or "").strip()
    for f in d.get("fields", [])
    if f.get("value")
}
p8 = next((f for f in d.get("files", []) if (f.get("name") or "").endswith(".p8")), None)
if not p8:
    raise SystemExit("drydock: 1Password ASC item has no .p8 attachment")
ref = "op://{}/{}/{}".format(d["vault"]["id"], d["id"], p8["id"])
key_id = fields.get("key-id", "")
if not key_id:
    m = re.match(r"^AuthKey_([A-Z0-9]+)\.p8$", p8["name"])
    if m:
        key_id = m.group(1)
issuer_id = fields.get("issuer-id", "")
print(ref, key_id, issuer_id)
PY
)
    if [[ -n "$OP_REF" && -n "$PARSED_KEY_ID" && -n "$PARSED_ISSUER_ID" ]]; then
      ASC_KEY_PATH="$ASC_TMP_DIR/AuthKey_${PARSED_KEY_ID}.p8"
      op read "$OP_REF" --out-file "$ASC_KEY_PATH" --force >/dev/null
      chmod 600 "$ASC_KEY_PATH"
      ASC_KEY_ID="${ASC_KEY_ID:-$PARSED_KEY_ID}"
      ASC_ISSUER_ID="${ASC_ISSUER_ID:-$PARSED_ISSUER_ID}"
    fi
    rm -f "$ASC_TMP_DIR/item.json"
  fi
fi

if [[ -n "$ASC_KEY_PATH" && -n "$ASC_KEY_ID" && -n "$ASC_ISSUER_ID" ]]; then
  XCODEBUILD_AUTH_ARGS=(
    -authenticationKeyPath "$ASC_KEY_PATH"
    -authenticationKeyID "$ASC_KEY_ID"
    -authenticationKeyIssuerID "$ASC_ISSUER_ID"
  )
fi

cd "$REPO_ROOT/$APP_DIR"

xcodegen generate
xcodebuild -scheme "$SCHEME" -configuration Debug \
  -destination 'generic/platform=iOS' \
  -derivedDataPath .build/ios \
  -allowProvisioningUpdates \
  ${XCODEBUILD_AUTH_ARGS[@]+"${XCODEBUILD_AUTH_ARGS[@]}"} \
  build

DEV=$(xcrun devicectl list devices \
  --filter "properties.hardware.reality == 'physical' AND properties.hardware.deviceType == 'iPhone'" \
  --columns "CoreDevice ID" --hide-default-columns --hide-headers | head -n1 | xargs)

if [[ -z "$DEV" ]]; then
  echo "drydock: no physical iPhone discovered via devicectl" >&2
  exit 1
fi

xcrun devicectl device install app --device "$DEV" ".build/ios/Build/Products/Debug-iphoneos/${SCHEME}.app"
if [[ "$CONSOLE_FLAG" == "--console" ]]; then
  xcrun devicectl device process launch --device "$DEV" --terminate-existing --console "$BUNDLE_ID"
else
  xcrun devicectl device process launch --device "$DEV" --terminate-existing "$BUNDLE_ID"
fi
