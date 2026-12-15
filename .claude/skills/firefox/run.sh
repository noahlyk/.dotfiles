#!/usr/bin/env bash
# Run a script from this skill with the private venv: run.sh fxread.py URL ...   (or just: run.sh URL ... for fxread)
here=$(dirname "$(readlink -f "$0")"); py="$HOME/.cache/firefox-skill/venv/bin/python"
[ -x "$py" ] || { echo "run $here/setup.sh once first" >&2; exit 1; }
case "${1:-}" in *.py) s=$1; shift; [ -f "$s" ] || s="$here/$s"; PYTHONPATH="$here${PYTHONPATH:+:$PYTHONPATH}" exec "$py" "$s" "$@";; *) exec "$py" "$here/fxread.py" "$@";; esac
