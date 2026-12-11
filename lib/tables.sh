#!/usr/bin/env bash
# lib/tables.sh - Table engine, table operations, and record operations.
# Sourced by dbms.sh. Defines functions only; do not run directly.

# =============================================================================
#  TABLE ENGINE - row storage and typed filtering (no dialogs except validation errors)
# =============================================================================

# tbl_count <table> <col_idx> <op> <value>   -> prints number of matching rows
tbl_count() {
  local t=$1 c=$2 op=$3 val=$4
  load_meta "$t"
  DBMS_V="$val" awk -F"$DELIM" -v col="$c" -v op="$op" -v type="${COL_TYPES[c-1]}" \
    "$AWK_LIB"'
    BEGIN { v = ENVIRON["DBMS_V"]; n = 0 }
    cmp($col, op, v, type) { n++ }
    END { print n }' "$(data_file "$t")"
}

# check_value <table> <col_idx> <value>   type check + primary key uniqueness
check_value() {
  local t=$1 i=$2 v=$3
  validate_value "${COL_TYPES[i-1]}" "$v" || return 1
  if (( i == PK_IDX )); then
    if (( $(tbl_count "$t" "$i" "=" "$v") > 0 )); then
      err "Primary key '${COL_NAMES[i-1]}' already contains '$v'."
      return 1
    fi
  fi
}

# tbl_insert <table> <value1> <value2> ...
tbl_insert() {
  local t=$1; shift
  load_meta "$t"
  local -a vals=("$@")
  if (( ${#vals[@]} != NCOLS )); then
    err "Expected $NCOLS values, got ${#vals[@]}."
    return 1
  fi
  local i row=""
  for ((i = 0; i < NCOLS; i++)); do
    check_value "$t" "$((i + 1))" "${vals[i]}" || return 1
    row+="${row:+$DELIM}${vals[i]}"
  done
  printf '%s\n' "$row" >> "$(data_file "$t")"
}

# tbl_select <table> <cols "1,3" or ""> <filter_col or 0> <op> <value>
# Output (for show_table): line 1 = column names, line 2 = types, then the rows.
tbl_select() {
  local t=$1 spec=$2 fc=$3 op=$4 val=$5
  load_meta "$t"
  local i
  if [[ -z $spec ]]; then
    for ((i = 1; i <= NCOLS; i++)); do spec+="${spec:+,}$i"; done
  fi
  local ftype=string
  (( fc > 0 )) && ftype=${COL_TYPES[fc-1]}
  local names="" types="" sel
  IFS=, read -ra sel <<< "$spec"
  for i in "${sel[@]}"; do
    names+="${names:+$DELIM}${COL_NAMES[i-1]}"
    types+="${types:+$DELIM}${COL_TYPES[i-1]}"
  done
  echo "$names"
  echo "$types"
  DBMS_V="$val" awk -F"$DELIM" -v OFS="$DELIM" -v fc="$fc" -v op="$op" \
    -v type="$ftype" -v spec="$spec" "$AWK_LIB"'
    BEGIN { v = ENVIRON["DBMS_V"]; n = split(spec, ci, ",") }
    {
      if (fc > 0 && !cmp($fc, op, v, type)) next
      out = $(ci[1])
      for (i = 2; i <= n; i++) out = out OFS $(ci[i])
      print out
    }' "$(data_file "$t")"
}

# tbl_delete <table> <col_idx> <op> <value>
tbl_delete() {
  local t=$1 c=$2 op=$3 val=$4
  load_meta "$t"
  local data tmp
  data=$(data_file "$t")
  tmp=$(mktemp "${data}.XXXXXX") || { err "Cannot create temp file."; return 1; }
  if DBMS_V="$val" awk -F"$DELIM" -v col="$c" -v op="$op" -v type="${COL_TYPES[c-1]}" \
       "$AWK_LIB"'
       BEGIN { v = ENVIRON["DBMS_V"] }
       !cmp($col, op, v, type) { print }' "$data" > "$tmp"; then
    mv -- "$tmp" "$data"
  else
    rm -f -- "$tmp"; err "Delete failed."; return 1
  fi
}

# tbl_update <table> <filter_col> <op> <filter_val> <set_col> <new_val>
tbl_update() {
  local t=$1 fc=$2 op=$3 fv=$4 sc=$5 nv=$6
  load_meta "$t"
  validate_value "${COL_TYPES[sc-1]}" "$nv" || return 1

  local matches data tmp
  matches=$(tbl_count "$t" "$fc" "$op" "$fv")
  (( matches > 0 )) || { err "No rows match the condition."; return 1; }
  data=$(data_file "$t")

  if (( sc == PK_IDX )); then
    if (( matches > 1 )); then
      err "Cannot set the primary key on $matches rows (it must stay unique)."
      return 1
    fi
    local clash
    clash=$(DBMS_V="$fv" DBMS_NV="$nv" awk -F"$DELIM" -v fc="$fc" -v op="$op" \
      -v ftype="${COL_TYPES[fc-1]}" -v pk="$PK_IDX" -v ptype="${COL_TYPES[PK_IDX-1]}" \
      "$AWK_LIB"'
      BEGIN { v = ENVIRON["DBMS_V"]; nv = ENVIRON["DBMS_NV"] }
      cmp($fc, op, v, ftype) { next }
      cmp($pk, "=", nv, ptype) { n++ }
      END { print n + 0 }' "$data")
    if (( clash > 0 )); then
      err "Primary key '${COL_NAMES[PK_IDX-1]}' already contains '$nv'."
      return 1
    fi
  fi

  tmp=$(mktemp "${data}.XXXXXX") || { err "Cannot create temp file."; return 1; }
  if DBMS_V="$fv" DBMS_NV="$nv" awk -F"$DELIM" -v OFS="$DELIM" -v fc="$fc" -v op="$op" \
       -v ftype="${COL_TYPES[fc-1]}" -v sc="$sc" "$AWK_LIB"'
       BEGIN { v = ENVIRON["DBMS_V"]; nv = ENVIRON["DBMS_NV"] }
       { if (cmp($fc, op, v, ftype)) $sc = nv; print }' "$data" > "$tmp"; then
    mv -- "$tmp" "$data"
    info "$matches row(s) updated."
  else
    rm -f -- "$tmp"; err "Update failed."; return 1
  fi
}

# =============================================================================
#  TABLE OPERATIONS (create / list / drop)
# =============================================================================

create_table() {
  local t n i out ok pk
  local -a f=() cn=() ct=() args=() init=() names=()

  # Step 1: name + number of columns
  local tn="" nn="1"
  while true; do
    out=$(yad_form "Create table" "Step 1 of 3: name the table in '$CURRENT_DB'." \
            --field="Table name" --field="Number of columns" "$tn" "$nn") || return 1
    split_form "$out" f
    tn=${f[0]:-}; nn=${f[1]:-}
    if ! valid_name "$tn"; then
      err "Invalid table name (letters, digits, underscore; cannot start with a digit)."; continue
    fi
    if [[ -e $(meta_file "$tn") ]]; then err "Table '$tn' already exists."; continue; fi
    if ! [[ $nn =~ ^[1-9][0-9]{0,1}$ ]]; then err "Enter a number of columns from 1 to 99."; continue; fi
    break
  done
  t=$tn; n=$nn

  # Step 2: column names + datatypes
  for ((i = 0; i < n; i++)); do cn[i]=""; ct[i]=int; done
  while true; do
    args=(); init=()
    for ((i = 0; i < n; i++)); do
      args+=(--field="Column $((i + 1)) name" --field="Column $((i + 1)) type:CB")
      init+=("${cn[i]}" "$(cb_list "${ct[i]}" int string)")
    done
    out=$(yad_form "Create table '$t'" "Step 2 of 3: define the columns." \
            "${args[@]}" "${init[@]}") || return 1
    split_form "$out" f
    for ((i = 0; i < n; i++)); do cn[i]=${f[2*i]:-}; ct[i]=${f[2*i+1]:-}; done

    ok=1; names=()
    for ((i = 0; i < n; i++)); do
      if ! valid_name "${cn[i]}"; then err "Column $((i + 1)): invalid name."; ok=0; break; fi
      if in_array "${cn[i]}" "${names[@]}"; then err "Duplicate column name '${cn[i]}'."; ok=0; break; fi
      if [[ ${ct[i]} != int && ${ct[i]} != string ]]; then err "Column $((i + 1)): choose a datatype."; ok=0; break; fi
      names+=("${cn[i]}")
    done
    (( ok )) && break
  done

  # Step 3: primary key
  pick_from_list "Create table '$t'" "Step 3 of 3: choose the primary key column." "${cn[@]}" || return 1
  pk=$PICKED

  {
    for ((i = 0; i < n; i++)); do
      printf '%s:%s:%s\n' "${cn[i]}" "${ct[i]}" \
        "$([[ ${cn[i]} == "$pk" ]] && echo pk || echo -)"
    done
  } > "$(meta_file "$t")"
  : > "$(data_file "$t")"
  info "Table '$t' created (primary key: $pk)."
}

list_tables() {
  local -a items=()
  mapfile -t items < <(table_names)
  if (( ${#items[@]} == 0 )); then info "No tables in '$CURRENT_DB' yet."; return 0; fi
  show_items "Tables" "Tables in '$CURRENT_DB':" "${items[@]}"
}

drop_table() {
  ask_table || return 1
  if confirm "Really drop table '$TABLE' and all its rows?"; then
    rm -f -- "$(meta_file "$TABLE")" "$(data_file "$TABLE")"
    info "Table '$TABLE' dropped."
  else
    info "Cancelled."
  fi
}

# =============================================================================
#  RECORD OPERATIONS (insert / select / delete / update)
# =============================================================================

insert_into_table() {
  ask_table || return 1
  load_meta "$TABLE"
  local -a args=() init=() vals=()
  local i out ok
  for ((i = 0; i < NCOLS; i++)); do
    args+=(--field="$(col_label "$i")"); init+=("")
  done
  while true; do
    out=$(yad_form "Insert into $TABLE" "Fill in the new row." "${args[@]}" "${init[@]}") || return 1
    split_form "$out" vals
    for ((i = 0; i < NCOLS; i++)); do vals[i]=${vals[i]:-}; done
    ok=1
    for ((i = 0; i < NCOLS; i++)); do
      if ! check_value "$TABLE" "$((i + 1))" "${vals[i]}"; then ok=0; break; fi
    done
    (( ok )) && break
    init=("${vals[@]}")      # re-show the form with what was typed
  done
  tbl_insert "$TABLE" "${vals[@]:0:NCOLS}" && info "Row inserted."
}

select_from_table() {
  ask_table || return 1
  load_meta "$TABLE"
  local -a args=() init=() f=()
  local i out spec
  for ((i = 0; i < NCOLS; i++)); do
    args+=(--field="$(col_label "$i"):CHK"); init+=(TRUE)
  done
  args+=(--field="Filter rows with a condition:CHK"); init+=(FALSE)
  while true; do
    out=$(yad_form "Select from $TABLE" "Tick the columns to show." "${args[@]}" "${init[@]}") || return 1
    split_form "$out" f
    spec=""
    for ((i = 0; i < NCOLS; i++)); do
      [[ ${f[i]:-} == TRUE ]] && spec+="${spec:+,}$((i + 1))"
    done
    [[ -n $spec ]] && break
    err "Tick at least one column."
  done
  local fc=0 op="" val=""
  if [[ ${f[NCOLS]:-} == TRUE ]]; then
    ask_condition "Choose the rows to show." || return 1
    fc=$C_COL; op=$C_OP; val=$C_VAL
  fi
  tbl_select "$TABLE" "$spec" "$fc" "$op" "$val" | show_table "Table: $TABLE" "Query result"
}

delete_from_table() {
  ask_table || return 1
  load_meta "$TABLE"
  ask_condition "Choose the rows to delete." || return 1
  local n
  n=$(tbl_count "$TABLE" "$C_COL" "$C_OP" "$C_VAL")
  if (( n == 0 )); then info "No rows match."; return 0; fi
  if tbl_select "$TABLE" "" "$C_COL" "$C_OP" "$C_VAL" |
       show_table "Delete from $TABLE" "These $n row(s) will be deleted." "Delete"; then
    tbl_delete "$TABLE" "$C_COL" "$C_OP" "$C_VAL" && info "$n row(s) deleted."
  else
    info "Cancelled."
  fi
}

update_table() {
  ask_table || return 1
  load_meta "$TABLE"
  ask_condition "Choose the rows to update." || return 1
  local fc=$C_COL op=$C_OP fv=$C_VAL n
  n=$(tbl_count "$TABLE" "$fc" "$op" "$fv")
  if (( n == 0 )); then info "No rows match."; return 0; fi

  local sel=${COL_NAMES[0]} nv="" out sc i
  local -a f=()
  while true; do
    out=$(yad_form "Update $TABLE" "$n row(s) match. Choose the column to change." \
            --field="Column to update:CB" --field="New value" \
            "$(cb_list "$sel" "${COL_NAMES[@]}")" "$nv") || return 1
    split_form "$out" f
    sel=${f[0]:-}; nv=${f[1]:-}
    sc=0
    for ((i = 0; i < NCOLS; i++)); do
      [[ ${COL_NAMES[i]} == "$sel" ]] && sc=$((i + 1))
    done
    if (( sc == 0 )); then err "Choose a column."; continue; fi
    validate_value "${COL_TYPES[sc-1]}" "$nv" || continue
    break
  done
  tbl_update "$TABLE" "$fc" "$op" "$fv" "$sc" "$nv"
}
