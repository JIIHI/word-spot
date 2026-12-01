#!/bin/bash
# Install (or update) the Word Spot online game server on a Mac that stays on.
# Paste into Terminal:
#   curl -fsSL https://raw.githubusercontent.com/JIIHI/word-spot/main/deploy/mac/install-mac.sh | bash
# Run it again any time to update to the latest version.
set -euo pipefail

APP="${WORDSPOT_APP:-$HOME/word-spot}"           # where the code goes
VENV="${WORDSPOT_VENV:-$HOME/.word-spot-venv}"   # Python environment
BRANCH="main"
REPO="https://github.com/JIIHI/word-spot.git"
PORT="${PORT:-8000}"
LABEL="org.wordspot.server"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/wordspot.log"

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }

# 1. git (comes with Apple's command line tools)
if ! xcode-select -p >/dev/null 2>&1; then
  say "Apple's command line tools are needed. A window will pop up - click Install,"
  say "wait for it to finish, then paste the same command again."
  xcode-select --install || true
  exit 1
fi

# 2. Python 3.10 or newer
PY=""
for cand in python3.13 python3.12 python3.11 python3.10 /opt/homebrew/bin/python3 /usr/local/bin/python3 python3; do
  if command -v "$cand" >/dev/null 2>&1 && "$cand" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' 2>/dev/null; then
    PY="$(command -v "$cand")"; break
  fi
done
if [ -z "$PY" ]; then
  say "Python 3.10 or newer is needed."
  echo "Install it from https://www.python.org/downloads/macos/ (the big yellow button),"
  echo "then paste the same command again."
  exit 1
fi
echo "Using $("$PY" --version) at $PY"

# 3. Get or update the code
say "Getting Word Spot from GitHub..."
if [ -d "$APP/.git" ]; then
  git -C "$APP" remote set-url origin "$REPO"   # follow the repo even if it moved
  git -C "$APP" fetch -q origin "$BRANCH"
  git -C "$APP" checkout -q "$BRANCH"
  git -C "$APP" reset -q --hard "origin/$BRANCH"
else
  git clone -q --branch "$BRANCH" "$REPO" "$APP"
fi

# 4. Python environment
say "Installing what it needs (first time takes a minute)..."
mkdir -p "$(dirname "$VENV")"
[ -x "$VENV/bin/python" ] || "$PY" -m venv "$VENV"
"$VENV/bin/python" -m pip install -q --upgrade pip
"$VENV/bin/python" -m pip install -q -r "$APP/requirements-server.txt"

# 5. Keep it running: start at login, restart if it stops
say "Setting it to run in the background..."
mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
cat > "$PLIST" <<PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$VENV/bin/python</string>
    <string>-m</string>
    <string>wordspot.online</string>
    <string>--port</string>
    <string>$PORT</string>
  </array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>WORDSPOT_ACCESS_CODE</key><string>${WORDSPOT_ACCESS_CODE:-}</string>
    <key>WORDSPOT_HOME_LINK</key><string>${WORDSPOT_HOME_LINK:-}</string>
    <key>WORDSPOT_HOME_LABEL</key><string>${WORDSPOT_HOME_LABEL:-Home}</string>
  </dict>
  <key>WorkingDirectory</key><string>$APP</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
PLISTEOF
launchctl bootout "gui/$(id -u)" "$PLIST" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

# 6. Check it answers
ok=""
for _ in $(seq 1 20); do
  if curl -fs "http://localhost:$PORT/api/info" >/dev/null 2>&1; then ok=1; break; fi
  sleep 1
done
HOST="$(scutil --get LocalHostName 2>/dev/null || hostname -s).local"
IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || true)"
if [ -n "$ok" ]; then
  say "Word Spot is running! 🎉"
  echo "On tablets, phones and computers (same wifi), open in a browser:"
  echo "    http://$HOST:$PORT"
  [ -n "$IP" ] && echo "or  http://$IP:$PORT"
  echo
  echo "If the Mac asks whether Python may accept incoming connections, click Allow."
  echo "Log file: $LOG"
else
  say "It didn't start. The last lines of the log:"
  tail -n 25 "$LOG" 2>/dev/null || true
  exit 1
fi
