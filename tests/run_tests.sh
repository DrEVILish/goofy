#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$SCRIPT_DIR")"
cd "$REPO_DIR"

echo "Running JS tests..."
node --test tests/content.test.mjs

if [[ "$(uname -s)" == "Darwin" ]]; then
  POLICY_BIN="$(mktemp "${TMPDIR:-/tmp}/goofy-policy-tests.XXXXXX")"
  WEBKIT_BIN="$(mktemp "${TMPDIR:-/tmp}/goofy-webkit-tests.XXXXXX")"
  trap 'rm -f "$POLICY_BIN" "$WEBKIT_BIN"' EXIT

  echo "Running Swift policy tests..."
  swiftc -parse-as-library goofy/GoofyPolicy.swift tests/GoofyPolicyTests.swift -o "$POLICY_BIN"
  "$POLICY_BIN"

  echo "Running macOS WebKit/AppKit integration tests..."
  swiftc -parse-as-library -swift-version 5 \
    -framework AVFoundation -framework Cocoa -framework Network -framework Security -framework UserNotifications -framework WebKit \
    goofy/GoofyPolicy.swift goofy/WebViewHelpers.swift goofy/GitHubUpdater.swift goofy/VerticalTrafficLightsView.swift goofy/ReloadController.swift goofy/WindowChromeController.swift goofy/SafariLoginController.swift goofy/CallWindowController.swift goofy/ViewController.swift \
    tests/WebKitIntegrationTests.swift \
    -o "$WEBKIT_BIN"
  "$WEBKIT_BIN" "$REPO_DIR"
else
  echo "Skipping Swift and WebKit tests (non-Darwin host)"
fi
