#!/bin/sh
set -eu

config="$SCRIPT_INPUT_FILE_0"
template="$SCRIPT_INPUT_FILE_1"
output="$SCRIPT_OUTPUT_FILE_0"
scheme=$(/usr/bin/plutil -extract ios.reversedClientId raw "$config" 2>/dev/null || true)

case "$scheme" in
  ''|null) scheme='bid.stephen.aitutor' ;;
  *[!A-Za-z0-9.-]*) echo "error: Invalid Firebase iOS URL scheme." >&2; exit 1 ;;
  com.googleusercontent.apps.*) ;;
  *) echo "error: Invalid Firebase iOS URL scheme." >&2; exit 1 ;;
esac

mkdir -p "$(dirname "$output")"
cp "$template" "$output"
/usr/libexec/PlistBuddy -c "Set :CFBundleURLTypes:0:CFBundleURLSchemes:0 $scheme" "$output"
