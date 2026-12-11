#!/usr/bin/env bash
# =============================================================================
#  Bash DBMS (YAD GUI) - entry point
# =============================================================================
#  Run:  ./dbms.sh        (needs a desktop session and the `yad` package)
#
#  This file only loads the modules and starts the app. All logic lives in lib/:
#
#    lib/config.sh        constants (DB_ROOT, DELIM), shared state, yad defaults, awk helper
#    lib/utils.sh         name checks, file paths, schema loading, value validation
#    lib/ui.sh            yad dialogs, form helpers, pickers (table / condition), menus
#    lib/database_ops.sh  create / list / connect / drop database
#    lib/tables.sh        table engine, table operations, record operations
#
#  Storage:
#    databases/<db>/<table>.meta   name:type:pk   (one column per line)
#    databases/<db>/<table>.data   one row per line, fields separated by ':'
#
#  Functions are resolved at call time, so load order only matters for readability.
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="$SCRIPT_DIR/lib"

for module in config utils ui database tables; do
  # shellcheck source=/dev/null
  source "$LIB_DIR/$module.sh" || { echo "Cannot load $LIB_DIR/$module.sh" >&2; exit 1; }
done

main() {
  if ! command -v yad >/dev/null 2>&1; then
    echo "yad is not installed. Try: sudo apt install yad" >&2
    exit 1
  fi
  if [[ -z ${DISPLAY:-} && -z ${WAYLAND_DISPLAY:-} ]]; then
    echo "No graphical session found (DISPLAY / WAYLAND_DISPLAY is empty)." >&2
    exit 1
  fi
  mkdir -p -- "$DB_ROOT"
  main_menu
}

# Run the app only when executed directly, so the file can be `source`d for tests.
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main
fi
