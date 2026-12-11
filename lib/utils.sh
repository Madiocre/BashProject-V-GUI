#!/usr/bin/env bash
# lib/utils.sh - Helpers, file paths, table metadata, and value validation.
# Sourced by dbms.sh. Defines functions only; do not run directly.

# =============================================================================
#  NAME CHECKS & SMALL HELPERS
# =============================================================================

valid_name() { [[ $1 =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; }

in_array() {
  local x=$1 e; shift
  for e; do [[ $e == "$x" ]] && return 0; done
  return 1
}

# =============================================================================
#  FILE PATHS & LISTING
# =============================================================================

db_path()   { printf '%s/%s' "$DB_ROOT" "$1"; }

meta_file() { printf '%s/%s/%s.meta' "$DB_ROOT" "$CURRENT_DB" "$1"; }

data_file() { printf '%s/%s/%s.data' "$DB_ROOT" "$CURRENT_DB" "$1"; }

# db_names  -> one database name per line
db_names() {
  local d
  for d in "$DB_ROOT"/*/; do
    [[ -d $d ]] || continue
    d=${d%/}; printf '%s\n' "${d##*/}"
  done
}

# table_names  -> one table name per line (tables of $CURRENT_DB)
table_names() {
  local f dir
  dir=$(db_path "$CURRENT_DB")
  for f in "$dir"/*.meta; do
    [[ -f $f ]] || continue
    f=${f##*/}; printf '%s\n' "${f%.meta}"
  done
}

# =============================================================================
#  SCHEMA (table metadata)
# =============================================================================

# load_meta <table>  ->  COL_NAMES, COL_TYPES, NCOLS, PK_IDX
load_meta() {
  COL_NAMES=(); COL_TYPES=(); NCOLS=0; PK_IDX=0
  local n t p
  while IFS=: read -r n t p; do
    [[ -z $n ]] && continue
    COL_NAMES+=("$n"); COL_TYPES+=("$t"); NCOLS=$((NCOLS + 1))
    [[ $p == pk ]] && PK_IDX=$NCOLS
  done < "$(meta_file "$1")"
}

# col_label <0-based index>  ->  "name (type, primary key)"   (meta must be loaded)
col_label() {
  local i=$1 label="${COL_NAMES[$1]} (${COL_TYPES[$1]}"
  (( i + 1 == PK_IDX )) && label+=", primary key"
  printf '%s)' "$label"
}

# columns_summary  ->  "id (int, primary key), name (string)"
columns_summary() {
  local i out=""
  for ((i = 0; i < NCOLS; i++)); do out+="${out:+, }$(col_label "$i")"; done
  printf '%s' "$out"
}

# =============================================================================
#  VALIDATION
# =============================================================================

# validate_value <type> <value>
validate_value() {
  local type=$1 v=$2
  if [[ -z ${v//[[:space:]]/} ]]; then
    err "Value cannot be empty."; return 1
  fi
  if [[ $v == *"$DELIM"* ]]; then
    err "Value cannot contain '$DELIM'."; return 1
  fi
  case $type in
    int) [[ $v =~ ^-?[0-9]+$ ]] || { err "'$v' is not a valid int."; return 1; } ;;
    string) ;;
  esac
  return 0
}
