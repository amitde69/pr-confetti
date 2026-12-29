#!/bin/bash
# Build PR Confetti and run it.  ./install.sh  |  ./install.sh --no-login  |  ./install.sh --uninstall
set -euo pipefail

label=local.pr-confetti
dir="$HOME/Library/Application Support/pr-confetti"
plist="$HOME/Library/LaunchAgents/$label.plist"
logfile="$HOME/Library/Logs/pr-confetti.log"
domain="gui/$(id -u)"

fail() { echo "error: $*" >&2; exit 1; }

stop() {
  launchctl bootout "$domain/$label" 2>/dev/null || true
  pkill -x pr-confetti 2>/dev/null || true
}

if [[ "${1:-}" == "--uninstall" ]]; then
  stop
  rm -f "$plist"
  rm -rf "$dir"
  echo "PR Confetti removed."
  exit 0
fi

case "${1:-}" in
  "" | --no-login) ;;
  *) fail "unknown option: $1" ;;
esac

[[ "$(uname)" == "Darwin" ]] || fail "PR Confetti only runs on macOS."
xcrun --find swiftc >/dev/null 2>&1 || fail "Swift is missing. Run: xcode-select --install"
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
command -v gh >/dev/null || fail "GitHub CLI is missing. Run: brew install gh"
gh auth status >/dev/null 2>&1 || fail "GitHub CLI is not logged in. Run: gh auth login"

cd "$(dirname "$0")"
mkdir -p "$dir" "$(dirname "$plist")" "$(dirname "$logfile")"
echo "Building..."
xcrun swiftc -O main.swift -o "$dir/pr-confetti.new"
stop
mv "$dir/pr-confetti.new" "$dir/pr-confetti"

# Without a login item macOS has no background activity to announce.
if [[ "${1:-}" == "--no-login" ]]; then
  rm -f "$plist"
  nohup "$dir/pr-confetti" >> "$logfile" 2>&1 &
  pid=$!
  sleep 2
  kill -USR1 "$pid" 2>/dev/null || fail "it did not stay running; see $logfile"
  echo "Running until you log out. To start it again: nohup '$dir/pr-confetti' >> '$logfile' 2>&1 &"
  exit 0
fi

cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array><string>$dir/pr-confetti</string></array>
  <key>RunAtLoad</key><true/>
  <key>ProcessType</key><string>Interactive</string>
  <key>StandardOutPath</key><string>$logfile</string>
  <key>StandardErrorPath</key><string>$logfile</string>
</dict></plist>
PLIST

# bootout finishes in the background, so the first bootstrap can be refused.
for attempt in 1 2 3 4 5; do
  launchctl bootstrap "$domain" "$plist" 2>/dev/null && break
  [[ $attempt == 5 ]] && fail "could not start it; try: launchctl bootstrap $domain '$plist'"
  sleep 1
done

sleep 2
pkill -USR1 -x pr-confetti || fail "it did not stay running; see $logfile"
echo "Installed. You should see confetti now."
