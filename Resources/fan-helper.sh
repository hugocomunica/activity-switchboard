#!/bin/sh
# Installs or removes the fan helper. Runs as administrator
# (macOS asks for the password). Usage: fan-helper.sh install <uid> | uninstall
set -e
PATH=/usr/bin:/bin:/usr/sbin:/sbin
LABEL=app.activityswitchboard.fan
BIN=/Library/PrivilegedHelperTools/$LABEL
PLIST=/Library/LaunchDaemons/$LABEL.plist
SOCK=/var/run/$LABEL.sock

# Removes helpers installed under an older identifier.
remove_old() {
  for p in /Library/LaunchDaemons/*.centralita.ventilador.plist; do
    [ -f "$p" ] || continue
    old=$(basename "$p" .plist)
    [ "$old" = "$LABEL" ] && continue
    launchctl bootout "system/$old" 2>/dev/null || true
    rm -f "$p" "/Library/PrivilegedHelperTools/$old" "/var/run/$old.sock"
  done
}

stop_daemon() {
  launchctl bootout system/$LABEL 2>/dev/null || true
  i=0
  while launchctl print system/$LABEL >/dev/null 2>&1 && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done
}

case "$1" in
install)
  case "$2" in ''|*[!0-9]*) exit 64;; esac
  SRC="$(cd "$(dirname "$0")" && pwd)/FanHelper"
  [ -f "$SRC" ]
  remove_old
  stop_daemon
  mkdir -p /Library/PrivilegedHelperTools
  rm -f "$BIN"
  install -o root -g wheel -m 755 "$SRC" "$BIN"
  rm -f "$PLIST"
  cat > "$PLIST" <<PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>$BIN</string><string>$2</string><string>$SOCK</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
</dict>
</plist>
PLIST_EOF
  chown root:wheel "$PLIST"
  chmod 644 "$PLIST"
  launchctl enable system/$LABEL
  launchctl bootstrap system "$PLIST"
  ;;
uninstall)
  remove_old
  stop_daemon     # on exit the helper leaves the fan in automatic
  rm -f "$PLIST" "$BIN" "$SOCK"
  ;;
*) exit 64;;
esac
