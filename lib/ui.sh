#!/usr/bin/env bash
# lib/ui.sh - Everything the user sees: yad dialogs, form helpers, pickers, and menus.
# Sourced by dbms.sh. Defines functions only; do not run directly.
#
# Convention: every function that asks the user for something returns 1 when the
# user cancels or closes the window, so callers write:  ask ... || return 1

# =============================================================================
#  DIALOG PRIMITIVES (messages, input, confirmation)
# =============================================================================

err() {
  yad "${YAD_COMMON[@]}" --title="$APP_TITLE - Error" --image=dialog-error \
      --text="$*" --button=OK:0 >/dev/null 2>&1
  return 0
}

info() {
  yad "${YAD_COMMON[@]}" --title="$APP_TITLE" --image=dialog-information \
      --text="$*" --timeout=3 --timeout-indicator=bottom --button=OK:0 >/dev/null 2>&1
  return 0
}

# ask "prompt" varname [initial]
ask() {
  local __v
  __v=$(yad "${YAD_COMMON[@]}" --title="$APP_TITLE" --entry --text="$1" \
            --entry-text="${3:-}" --button=Cancel:1 --button=OK:0 2>/dev/null) || return 1
  printf -v "$2" '%s' "$__v"
}

# confirm "question"   (true only when Yes is pressed)
confirm() {
  yad "${YAD_COMMON[@]}" --title="$APP_TITLE" --image=dialog-question \
      --text="$1" --button=No:1 --button=Yes:0 >/dev/null 2>&1
}

# =============================================================================
#  FORM HELPERS
# =============================================================================

# yad_form <title> <text> <--field=... args> <initial values...>   -> prints the raw output
yad_form() {
  local title=$1 text=$2; shift 2
  yad "${YAD_COMMON[@]}" --form --title="$title" --text="$text" \
      --separator="$FS" --item-separator=, \
      --button=Cancel:1 --button=OK:0 "$@" 2>/dev/null
}

# split_form <raw output> <array name>   (fills the array; missing trailing fields are empty)
split_form() {
  local -n __out=$2
  __out=()
  IFS=$FS read -r -a __out <<< "$1" || true
}

# cb_list <selected> <item>...   -> "a,^b,c"  (the ^ marks the pre-selected combo item)
cb_list() {
  local sel=$1 out="" it; shift
  for it; do
    [[ $it == "$sel" ]] && it="^$it"
    out+="${out:+,}$it"
  done
  printf '%s' "$out"
}

# =============================================================================
#  PICKERS & RESULT VIEWS (lists, tables, conditions)
# =============================================================================

# pick_from_list <title> <text> <item>...   ->  PICKED   (returns 1 on cancel)
pick_from_list() {
  local title=$1 text=$2 out; shift 2
  while true; do
    out=$(printf '%s\n' "$@" | yad "${YAD_COMMON[@]}" --list --title="$title" \
            --text="$text" --column=Name --print-column=1 --height=350 \
            --button=Cancel:1 --button=OK:0 2>/dev/null) || return 1
    out=${out%|}
    if [[ -n $out ]]; then PICKED=$out; return 0; fi
    err "Select an item first."
  done
}

# show_items <title> <text> <item>...   (read-only list)
show_items() {
  local title=$1 text=$2; shift 2
  printf '%s\n' "$@" | yad "${YAD_COMMON[@]}" --list --title="$title" --text="$text" \
      --column=Name --height=350 --button=Close:0 >/dev/null 2>&1
  return 0
}

# show_table <title> [text] [confirm label]
# Reads tbl_select output on stdin: line 1 = column names, line 2 = types, then rows.
# With a confirm label, shows Cancel + <label> buttons and returns 0 only for <label>.
show_table() {
  local title=$1 text=${2:-} confirm_label=${3:-} names types i
  local -a n=() t=() args=() buttons=(--button=Close:0)
  IFS= read -r names
  IFS= read -r types
  IFS=$DELIM read -r -a n <<< "$names"
  IFS=$DELIM read -r -a t <<< "$types"
  for ((i = 0; i < ${#n[@]}; i++)); do
    # NUM columns sort numerically when you click their header
    if [[ ${t[i]:-} == int ]]; then args+=(--column="${n[i]}:NUM"); else args+=(--column="${n[i]}"); fi
  done
  if [[ -n $confirm_label ]]; then buttons=(--button=Cancel:1 --button="$confirm_label":0); fi
  awk -F"$DELIM" '{ for (i = 1; i <= NF; i++) print $i }' |
    yad "${YAD_COMMON[@]}" --list --title="$title" --text="$text" \
        --width=700 --height=450 "${args[@]}" "${buttons[@]}" >/dev/null 2>&1
}

# ask_table  ->  TABLE
ask_table() {
  local -a items=()
  mapfile -t items < <(table_names)
  if (( ${#items[@]} == 0 )); then
    err "'$CURRENT_DB' has no tables yet."
    return 1
  fi
  pick_from_list "Choose table" "Select a table in '$CURRENT_DB'." "${items[@]}" || return 1
  TABLE=$PICKED
}

# ask_condition [prompt]  ->  C_COL C_OP C_VAL   (meta must be loaded)
ask_condition() {
  local prompt=${1:-"Choose a condition."} out i type
  local sel_col=${COL_NAMES[0]} sel_op="=" val=""
  local -a f=() ops=("=" "!=" "<" ">" "<=" ">=")
  while true; do
    out=$(yad_form "Condition" "$prompt"$'\n'"Columns: $(columns_summary)" \
            --field="Column:CB" --field="Operator:CB" --field="Value" \
            "$(cb_list "$sel_col" "${COL_NAMES[@]}")" \
            "$(cb_list "$sel_op" "${ops[@]}")" "$val") || return 1
    split_form "$out" f
    sel_col=${f[0]:-}; sel_op=${f[1]:-}; val=${f[2]:-}
    C_COL=0
    for ((i = 0; i < NCOLS; i++)); do
      [[ ${COL_NAMES[i]} == "$sel_col" ]] && C_COL=$((i + 1))
    done
    if (( C_COL == 0 )); then err "Choose a column."; continue; fi
    if [[ -z $sel_op ]]; then err "Choose an operator."; continue; fi
    type=${COL_TYPES[C_COL-1]}
    if [[ $type != int && $sel_op != "=" && $sel_op != "!=" ]]; then
      err "Operators <, >, <=, >= only work on int columns."; continue
    fi
    validate_value "$type" "$val" || continue
    C_OP=$sel_op; C_VAL=$val
    return 0
  done
}

# =============================================================================
#  MENUS
# =============================================================================

# menu <title> <text> <exit label> <item>...  ->  MENU_CHOICE   (returns 1 on exit / close)
menu() {
  local title=$1 text=$2 exit_label=$3 out; shift 3
  while true; do
    out=$(printf '%s\n' "$@" | yad "${YAD_COMMON[@]}" --list --title="$title" \
            --text="$text" --no-headers --column=Action --print-column=1 --height=380 \
            --button="$exit_label":1 --button=Select:0 2>/dev/null) || return 1
    out=${out%|}
    if [[ -n $out ]]; then MENU_CHOICE=$out; return 0; fi
  done
}

main_menu() {
  while menu "$APP_TITLE" "Main menu - pick an option, then press Select." "Exit" \
             "Create Database" "List Databases" "Connect To Database" "Drop Database"; do
    case $MENU_CHOICE in
      "Create Database")      create_database ;;
      "List Databases")       list_databases ;;
      "Connect To Database")  connect_database ;;
      "Drop Database")        drop_database ;;
    esac
  done
  exit 0
}

database_menu() {
  while menu "$APP_TITLE - [$CURRENT_DB]" "Database '$CURRENT_DB' - pick an option, then press Select." \
             "Back to Main Menu" \
             "Create Table" "List Tables" "Drop Table" "Insert into Table" \
             "Select From Table" "Delete From Table" "Update Table"; do
    case $MENU_CHOICE in
      "Create Table")        create_table ;;
      "List Tables")         list_tables ;;
      "Drop Table")          drop_table ;;
      "Insert into Table")   insert_into_table ;;
      "Select From Table")   select_from_table ;;
      "Delete From Table")   delete_from_table ;;
      "Update Table")        update_table ;;
    esac
  done
  return 0
}
