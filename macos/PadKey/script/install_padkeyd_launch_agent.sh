#!/usr/bin/env bash
set -euo pipefail

APP_BUNDLE="${PADKEY_APP_BUNDLE:-$HOME/Applications/PadKey.app}"
DAEMON_BINARY="$APP_BUNDLE/Contents/Resources/Tools/padkeyd"
LABEL="com.stellarlyyd.padkeyd"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
PORT="${PADKEYD_PORT:-8790}"

if [ "${1:-}" = "--uninstall" ]; then
  launchctl bootout "gui/$(id -u)" "$PLIST" >/dev/null 2>&1 || true
  rm -f "$PLIST"
  echo "Removed $PLIST"
  exit 0
fi

if [ ! -x "$DAEMON_BINARY" ]; then
  echo "padkeyd was not found at $DAEMON_BINARY" >&2
  echo "Build and open PadKey first with ./script/build_and_run.sh --agent" >&2
  exit 1
fi

mkdir -p "$HOME/Library/LaunchAgents"

cat >"$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$DAEMON_BINARY</string>
  </array>
  <key>LimitLoadToSessionType</key>
  <string>Aqua</string>
  <key>ProcessType</key>
  <string>Interactive</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PADKEYD_PORT</key>
    <string>$PORT</string>
  </dict>
  <key>KeepAlive</key>
  <true/>
  <key>RunAtLoad</key>
  <true/>
  <key>StandardOutPath</key>
  <string>$HOME/Library/Logs/padkeyd.log</string>
  <key>StandardErrorPath</key>
  <string>$HOME/Library/Logs/padkeyd.error.log</string>
</dict>
</plist>
PLIST

launchctl bootout "gui/$(id -u)" "$PLIST" >/dev/null 2>&1 || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
launchctl kickstart -k "gui/$(id -u)/$LABEL"

echo "Installed $LABEL"
for _ in 1 2 3 4 5; do
  if PADKEYD_PORT="$PORT" "$APP_BUNDLE/Contents/Resources/Tools/padkeyctl" status >/dev/null 2>&1; then
    PADKEYD_PORT="$PORT" "$APP_BUNDLE/Contents/Resources/Tools/padkeyctl" status
    exit 0
  fi
  sleep 1
done

echo "LaunchAgent was installed, but padkeyd did not answer within 5 seconds." >&2
echo "Check with: $APP_BUNDLE/Contents/Resources/Tools/padkeyctl status" >&2
exit 2
