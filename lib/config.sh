#!/usr/bin/env bash
# lib/config.sh - constants, shared state, yad defaults, and the awk comparison helper.
# Sourced by dbms.sh. Expects SCRIPT_DIR to be set by the caller.

: "${SCRIPT_DIR:?SCRIPT_DIR must be set by dbms.sh}"
DB_ROOT="$SCRIPT_DIR/databases"
DELIM=":"

# ---- yad defaults - for UI --------------------------------------------------
APP_TITLE="Bash DBMS"
FS=$'\x1f'                     # field separator for yad forms (values may contain '|')
YAD_COMMON=(--center --no-markup --window-icon=server-database --width=420)

# ---- shared state -----------------------------------------------------------
CURRENT_DB=""
TABLE=""                       # table chosen by ask_table
COL_NAMES=(); COL_TYPES=()     # filled by load_meta
NCOLS=0; PK_IDX=0              # PK_IDX is 1-based
C_COL=0; C_OP=""; C_VAL=""     # filled by ask_condition
PICKED=""                      # filled by pick_from_list
MENU_CHOICE=""                 # filled by menu

# ---- shared awk helper: typed comparison -------------------------------------
AWK_LIB='
function cmp(a, op, b, type,    x, y) {
  if (type == "int") { x = a + 0; y = b + 0 } else { x = a ""; y = b "" }
  if (op == "=")  return x == y
  if (op == "!=") return x != y
  if (op == "<")  return x <  y
  if (op == ">")  return x >  y
  if (op == "<=") return x <= y
  if (op == ">=") return x >= y
  return 0
}'
