#!/usr/bin/env bash
# One-time setup: private venv with selenium + lz4 and a geckodriver, all under ~/.cache/firefox-skill (no sudo, no system changes).
set -euo pipefail
C="$HOME/.cache/firefox-skill"; GD_VER="${GD_VER:-0.37.1}"
mkdir -p "$C"
[ -x "$C/venv/bin/python" ] || python3 -m venv "$C/venv"
"$C/venv/bin/pip" install -q selenium lz4
if ! command -v geckodriver >/dev/null && [ ! -x "$C/geckodriver" ]; then
  case "$(uname -m)" in x86_64) a=linux64;; aarch64) a=linux-aarch64;; *) echo "unsupported arch"; exit 1;; esac
  curl -fsSL "https://github.com/mozilla/geckodriver/releases/download/v$GD_VER/geckodriver-v$GD_VER-$a.tar.gz" | tar -xz -C "$C" geckodriver
  chmod +x "$C/geckodriver"
fi
echo "ok: $("$C/venv/bin/python" -c 'import selenium;print("selenium",selenium.__version__)'), geckodriver $( (command -v geckodriver >/dev/null && geckodriver --version || "$C/geckodriver" --version) | head -1)"
