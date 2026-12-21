# Pseudo-terminal harness for the Tab tests.
#
# `tab <line>` starts a fresh interactive `zsh -f` in a pseudo-terminal,
# loads the plugin's completion, types <line>, presses Tab, and records
# every match that compadd receives.
#
# Inputs (globals):
#   plugin_dir   folder that contains `_multipass`
#   work         temporary folder for the match file
#   TAB_SETUP    files to source in the test shell before Tab
#   TAB_TIMEOUT  seconds to wait for the completion (default 20)
#   TAB_SHELL    "plain" (default): `zsh -f` that loads `_multipass` from
#                plugin_dir. "omz": `zsh -i` that reads ~/.zshrc, so Oh My Zsh
#                loads the completion the same way as for the user.
#
# Outputs (globals):
#   TAB_OUT          sorted unique matches, separated by spaces
#   TAB_ERR          1 if the terminal showed "Error:", else 0
#   TAB_TIME         seconds from the Tab key to the end of the completion
#   TAB_TIMEOUT_HIT  1 if the completion did not end in time, else 0
#
# Two details matter:
# - zsh drops keys that arrive before the line editor starts. So the harness
#   waits for the prompt "READY> " before it types the line. The prompt is
#   set as 'REA''DY> ' so that the echo of that command does not match.
# - After Tab, the harness types a marker command. The line editor reads keys
#   in order, so the marker runs only after the completion ends.

zmodload zsh/zpty zsh/datetime

typeset -g TAB_OUT TAB_ERR TAB_TIME TAB_TIMEOUT_HIT _tab_all
typeset -ga TAB_SETUP

# Read the terminal output until it contains $1, for at most $2 seconds.
_tab_wait() {
  local text=$1 buf
  local -F deadline=$(( EPOCHREALTIME + ${2:-20} ))
  while (( EPOCHREALTIME < deadline )); do
    if zpty -r -t z buf 2>/dev/null; then
      _tab_all+=$buf
    else
      sleep 0.05
    fi
    [[ $_tab_all == *"$text"* ]] && return 0
  done
  return 1
}

tab() {
  local line=$1 setup= file
  local matches=$work/matches
  local -a got

  : >| $matches
  _tab_all= TAB_OUT= TAB_ERR=0 TAB_TIME=0 TAB_TIMEOUT_HIT=0

  for file in $TAB_SETUP; do
    setup+="source ${(q)file}; "
  done

  if [[ $TAB_SHELL == omz ]]; then
    if ! zpty z 'stty cols 200 rows 50; exec zsh -i'; then
      TAB_OUT='<pty failed>'
      return 1
    fi
    # ~/.zshrc already ran compinit through Oh My Zsh.
    zpty -w z "zstyle ':completion:*' list-prompt ''; LISTMAX=100000"
  else
    if ! zpty z 'stty cols 200 rows 50; exec zsh -f -i'; then
      TAB_OUT='<pty failed>'
      return 1
    fi
    zpty -w z "fpath=(${(q)plugin_dir} \$fpath); autoload -Uz compinit; compinit -u -D -d /dev/null; zstyle ':completion:*' list-prompt ''; LISTMAX=100000"
  fi
  zpty -w z "compadd() { local -a __h; builtin compadd -O __h \"\$@\"; print -rl -- \$__h >> ${(q)matches}; builtin compadd \"\$@\"; }"
  zpty -w z "${setup}PS1='REA''DY> '"
  if ! _tab_wait 'READY> ' 20; then
    TAB_OUT='<setup timeout>'
    zpty -d z
    return 1
  fi

  _tab_all=
  local -F start=$EPOCHREALTIME
  zpty -w -n z "$line"$'\t'
  zpty -w -n z $'\C-e\C-u'"print TAB''DONE"$'\r'
  _tab_wait TABDONE ${TAB_TIMEOUT:-20} || TAB_TIMEOUT_HIT=1
  TAB_TIME=$(( EPOCHREALTIME - start ))
  zpty -d z

  got=( ${(f)"$(<$matches)"} )
  TAB_OUT=${(j: :)${(ou)got}}
  [[ $_tab_all == *Error:* ]] && TAB_ERR=1
  return 0
}
