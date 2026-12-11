#!/usr/bin/env bash
# lib/database_ops.sh - Database operations (create / list / connect / drop).
# Sourced by dbms.sh. Defines functions only; do not run directly.

create_database() {
  local name
  ask "Database name:" name || return 1
  if ! valid_name "$name"; then
    err "Invalid name (letters, digits, underscore; cannot start with a digit)."
    return 1
  fi
  if [[ -e $(db_path "$name") ]]; then
    err "Database '$name' already exists."
    return 1
  fi
  mkdir -p -- "$(db_path "$name")" && info "Database '$name' created."
}

list_databases() {
  local -a items=()
  mapfile -t items < <(db_names)
  if (( ${#items[@]} == 0 )); then info "No databases yet."; return 0; fi
  show_items "Databases" "Existing databases:" "${items[@]}"
}

connect_database() {
  local -a items=()
  mapfile -t items < <(db_names)
  if (( ${#items[@]} == 0 )); then err "No databases yet."; return 1; fi
  pick_from_list "Connect" "Choose a database to connect to." "${items[@]}" || return 1
  CURRENT_DB=$PICKED
  database_menu
  CURRENT_DB=""
}

drop_database() {
  local -a items=()
  mapfile -t items < <(db_names)
  if (( ${#items[@]} == 0 )); then err "No databases yet."; return 1; fi
  pick_from_list "Drop database" "Choose a database to drop." "${items[@]}" || return 1
  local name=$PICKED
  if confirm "Really drop '$name' and ALL its tables?"; then
    rm -rf -- "${DB_ROOT:?}/$name" && info "Database '$name' dropped."
  else
    info "Cancelled."
  fi
}
