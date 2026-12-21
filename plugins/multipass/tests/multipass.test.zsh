#!/usr/bin/env zsh
#
# Tests for the changes to `plugins/multipass/_multipass` since master:
#
#   70bd55cb  feat: complete flags for commands
#   b245bf03  fix:  find the command after global flags
#   889678d7  fix:  do not complete flags after `--`
#   16ec88c2  fix:  hide multipass errors during completion
#   df7b8184  refactor: harden the flag parser
#   05865a9c  fix:  complete flags after an earlier long flag
#   2ed85e87  fix:  do not offer deleted instances
#   ee34efff  feat: complete instance names by command
#
# The checks come in three groups:
#
# - One section for each commit: the change does what its message says.
# - User space: what worked on master still works in a user's shell, with
#   the plugin aliases, sudo, wrapper functions, shell options, an unusual
#   IFS, and the cursor in the middle of the line.
# - Near-edge cases: inputs close to the limits of each change.
#
# Target: Linux (Ubuntu) with zsh 5.8 or later, perl, and the zsh/zpty module.
#
# Usage, from the repository root:
#   zsh plugins/multipass/tests/multipass.test.zsh          # mock mode
#   zsh plugins/multipass/tests/multipass.test.zsh --live   # real multipass client
#   zsh plugins/multipass/tests/multipass.test.zsh --omz    # through ~/.zshrc
#
# --omz starts each test shell with `zsh -i`, so it reads ~/.zshrc and Oh My Zsh
# loads the plugin as it does for the user. Before the tests, it checks that the
# `_multipass` that Oh My Zsh loads is the file in this repository, for example
# through ~/.oh-my-zsh/custom/plugins/multipass. --omz and --live can go together.
#
# Mock mode uses help texts captured from multipass 1.17.2
# (fixtures/help/_version.txt) and a fake client (lib/fake-multipass.zsh).
# Live mode uses the multipass client in PATH. It compares the flags with the
# installed version, and the instance names with `multipass list`.
#
# Each check prints PASS or FAIL. The exit status is 1 if a check fails.

emulate -R zsh
setopt extendedglob

tests_dir=${0:A:h}
plugin_dir=${tests_dir:h}
fixtures=$tests_dir/fixtures

mode=mock
TAB_SHELL=plain
for arg in "$@"; do
  case $arg in
    --live) mode=live ;;
    --omz) TAB_SHELL=omz ;;
    *) print -u2 -r -- "usage: zsh ${0:t} [--live] [--omz]"; exit 2 ;;
  esac
done

if [[ $TAB_SHELL == omz ]]; then
  # Keep Oh My Zsh from asking questions in the test shells: no update
  # prompt, and no prompt about insecure completion folders on a mount.
  export DISABLE_AUTO_UPDATE=true ZSH_DISABLE_COMPFIX=true

  # The completion that Oh My Zsh loads must be the one in this repository.
  loaded=$(command zsh -i -c 'found=( $^fpath/_multipass(N) ); print -r -- $found[1]' 2>/dev/null </dev/null)
  if [[ -z $loaded ]]; then
    print -u2 -r -- "error: with ~/.zshrc, zsh finds no _multipass. Is multipass in plugins=(...)?"
    exit 2
  fi
  if [[ ${loaded:A} != $plugin_dir/_multipass ]]; then
    print -u2 -r -- "error: Oh My Zsh loads $loaded"
    print -u2 -r -- "  (it resolves to ${loaded:A}), not $plugin_dir/_multipass"
    exit 2
  fi
  print -r -- "omz: _multipass comes from $loaded"
fi

if ! zmodload zsh/zpty 2>/dev/null; then
  print -u2 -r -- "error: the zsh/zpty module is not available"
  exit 2
fi
zmodload zsh/datetime
if (( ! $+commands[perl] )); then
  print -u2 -r -- "error: perl is necessary for the reference parser"
  exit 2
fi
if [[ $mode == live ]] && (( ! $+commands[multipass] )); then
  print -u2 -r -- "error: multipass is not in PATH"
  exit 2
fi

work=$(mktemp -d) || exit 2
# Remove only the files and folders that the tests create.
trap 'command rm -f -- $work/fs/file1 $work/*(N.); command rmdir -- $work/fs/dir1 $work/fs $work 2>/dev/null' EXIT

# A small tree for the path completion of mount and transfer.
command mkdir -p -- $work/fs/dir1 || exit 2
: >| $work/fs/file1

source $tests_dir/lib/tab.zsh

export MP_TEST_FIXTURES=$fixtures
typeset -a base_setup
[[ $mode == mock ]] && base_setup=( $tests_dir/lib/fake-multipass.zsh )
TAB_SETUP=( $base_setup )

typeset -i tests=0 failures=0

## Helpers

section() { print -r -- ""; print -r -- "== $1"; }

# Sort the words of $1 and remove duplicates.
norm() {
  local -a w=( ${=1} )
  print -r -- ${(j: :)${(ou)w}}
}

pass() { (( tests++ )); print -r -- "PASS: $1"; }

fail() {
  (( tests++, failures++ ))
  print -u2 -r -- "FAIL: $1"
  shift
  local l
  for l in "$@"; do print -u2 -r -- "  $l"; done
}

# check <description> <expected words> <actual words>
check() {
  local want=$(norm "$2") got=$(norm "$3")
  if [[ $got == "$want" ]]; then
    pass "$1"
  else
    fail "$1" "expected: [$want]" "actual:   [$got]"
  fi
}

# tab_check <description> <command line> <expected matches>
# Press Tab after the command line. The matches must be the expected ones,
# the terminal must not show an error, and the completion must end in time.
tab_check() {
  local description=$1 line=$2 expected=$3
  tab "$line"
  if [[ $TAB_OUT == '<'*'>' ]]; then
    fail "$description" "harness: $TAB_OUT"
  elif (( TAB_TIMEOUT_HIT )); then
    fail "$description" "the completion did not end in ${TAB_TIMEOUT:-20}s"
  elif (( TAB_ERR )); then
    fail "$description" "the terminal showed an error"
  else
    check "$description" "$expected" "$TAB_OUT"
  fi
}

# tab_has <description> <command line> <words that must be there> <words that must not>
# For results that also hold file names: these depend on the user's zstyles.
tab_has() {
  local description=$1 line=$2 w
  local -a want=( ${=3} ) avoid=( ${=4} ) got missing unwanted
  tab "$line"
  if [[ $TAB_OUT == '<'*'>' ]]; then
    fail "$description" "harness: $TAB_OUT"
    return
  elif (( TAB_TIMEOUT_HIT )); then
    fail "$description" "the completion did not end in ${TAB_TIMEOUT:-20}s"
    return
  elif (( TAB_ERR )); then
    fail "$description" "the terminal showed an error"
    return
  fi
  got=( ${=TAB_OUT} )
  for w in $want; do
    (( ${got[(Ie)$w]} )) || missing+=( $w )
  done
  for w in $avoid; do
    (( ${got[(Ie)$w]} )) && unwanted+=( $w )
  done
  if (( $#missing || $#unwanted )); then
    fail "$description" "missing:  [$missing]" "unwanted: [$unwanted]" "actual:   [$TAB_OUT]"
  else
    pass "$description"
  fi
}

# The help text of a command, or of the top level with "".
help_text() {
  if [[ $mode == mock ]]; then
    command cat -- $fixtures/help/${1:-_top}.txt
  elif [[ -z $1 ]]; then
    command multipass --help
  else
    command multipass help $1
  fi
}

# Reference flag list, from a parser that does not share code with the plugin.
ref_flags() {
  help_text "$1" | perl -ne '
    if (/^Options:/) { $in = 1; next }
    $in = 0 if /^\s*$/;
    next unless $in && /^  -/;
    s/\r?\n$//; s/^  //; s/  .*//;
    print "$1\n" while /(?:^|[ ,])(--?[A-Za-z][A-Za-z0-9-]*)/g;
  ' | sort -u | tr '\n' ' '
}

long_only() {
  local -a w=( ${=1} )
  print -r -- ${(M)w:#--*}
}

ref_commands() {
  help_text '' | perl -ne '
    print "$1\n" if $in && /^\s+([a-z][a-z-]*)\s/;
    $in = 1 if /^Available commands:/;
  '
}

# Reference instance names: not deleted, or only deleted with "deleted".
ref_instances() {
  local csv
  if [[ $mode == mock ]]; then
    csv=$(<$fixtures/list/states.csv)
  else
    csv=$(command multipass list --format csv 2>/dev/null)
  fi
  print -r -- $csv | WANT=$1 perl -F, -lane '
    next if $. == 1;
    print $F[0] if (($ENV{WANT} eq "deleted") == ($F[1] eq "Deleted"));
  ' | tr '\n' ' '
}

## Setup

cmds=( $(ref_commands) )
if (( ! $#cmds )); then
  print -u2 -r -- "error: no commands found in the top-level help text"
  exit 2
fi
# Join after the filter: without (@), (M) can match the joined string.
st_cmds=${(j: :)${(@M)cmds:#st*}}
ref_top=$(ref_flags '')

print -r -- "mode: $mode, test shell: $TAB_SHELL"
print -r -- "zsh: $ZSH_VERSION"
if [[ $mode == live ]]; then
  print -r -- "multipass: $(command multipass version 2>/dev/null | head -1)"
else
  print -r -- "fixtures: $(<$fixtures/help/_version.txt)"
fi

# The harness must work before any Tab test can mean something.
tab 'multipass st'
if [[ $TAB_OUT == '<'*'>' || -z $TAB_OUT ]]; then
  print -u2 -r -- "error: the Tab harness does not work here (result: [$TAB_OUT])"
  exit 2
fi

## Unit tests: these call the plugin functions directly.

# Load the helper functions without running the completion.
source <(command sed '$d' $plugin_dir/_multipass)

section "df7b8184 refactor: harden the flag parser (unit)"

fake_help() { print -rn -- $FAKE_TEXT; }

# parse_check <description> <help text> <expected flags>
parse_check() {
  FAKE_TEXT=$2
  _comp_command1=fake_help
  check "parser: $1" "$3" "$(_multipass_get_flags_list help x)"
}

parse_check 'baseline' \
  $'Usage: x\nOptions:\n  -a, --all  Do all\n  --time <t>  Delay\n\nArguments:\n  name  Names\n' \
  '-a --all --time'
parse_check 'CRLF line endings do not leak "-" or a CR' \
  $'Options:\r\n  -a, --all  Do all\r\n  --bare\r\n\r\nArguments:\r\n  -  stdin\r\n' \
  '-a --all --bare'
parse_check 'no blank line before Arguments' \
  $'Options:\n  --all  Do all\nArguments:\n  -  Read from stdin\n' \
  '--all'
parse_check 'a line with only spaces ends the section' \
  $'Options:\n  --all  Do all\n   \nArguments:\n  -x  not an option\n' \
  '--all'
parse_check 'a dash as placeholder' \
  $'Options:\n  --cloud-init <file> | -  Path or stdin\n\n' \
  '--cloud-init'
parse_check 'a description line that starts with --' \
  $'Options:\n  --all  Do all\n  -- note: experimental\n\n' \
  '--all'
parse_check 'the --flag=<value> form' \
  $'Options:\n  --format=<fmt>  Format\n\n' \
  '--format'
parse_check 'a <source>:<target> placeholder' \
  $'Options:\n  --mount <source>:<target>  Mount\n\n' \
  '--mount'
parse_check 'a command in the help text gives no flag' \
  $'Options:\n  --$(touch '"$work"$'/ran)  danger\n  --`touch '"$work"$'/ran`  danger\n\n' \
  ''
if [[ -e $work/ran ]]; then
  fail 'parser: a command in the help text does not run' "the file $work/ran exists"
else
  pass 'parser: a command in the help text does not run'
fi

section "16ec88c2 fix: hide multipass errors during completion (unit)"

noisy() { print -u2 -r -- "Error: Unknown Command: 'bogus'"; return 1; }
_comp_command1=noisy
check 'flag list writes no error' '' "$(_multipass_get_flags_list help bogus 2>&1)"
check 'command list writes no error' '' "$(_multipass_get_command_list 2>&1)"
# _multipass_complete_args calls compadd, which works only inside a completion.
# A stub takes its place here. Keep to the commands that do not call compset or _files.
args_errors() {
  local -a words=( multipass $1 '' )
  local CURRENT=3 PREFIX=
  compadd() { :; }
  _multipass_complete_args $1 2>&1 >/dev/null
  unfunction compadd
}
for c in stop recover exec alias help bogus; do
  check "argument completion for $c writes no error" '' "$(args_errors $c)"
done
check 'instance list writes no error' '' "$(_multipass_get_instance_list 2>&1)"

section "2ed85e87 fix: do not offer deleted instances (unit)"

fake_list() {
  [[ "$*" == "list --format csv" ]] && command cat -- $FAKE_LIST
}
_comp_command1=fake_list

FAKE_LIST=$fixtures/list/states.csv
check 'deleted instances and IPv4 addresses are left out' \
  'delay1 primary run1 stop1 sus1 unk1' "$(_multipass_get_instance_list)"
check 'only deleted instances with "deleted"' 'gone1' "$(_multipass_get_instance_list deleted)"
FAKE_LIST=$fixtures/list/crlf.csv
check 'a CRLF list gives clean names' 'run1 stop1' "$(_multipass_get_instance_list)"
FAKE_LIST=$fixtures/list/empty.csv
check 'no instances' '' "$(_multipass_get_instance_list)"
FAKE_LIST=$fixtures/list/error.txt
check 'an error message on stdout gives no names' '' "$(_multipass_get_instance_list)"
FAKE_LIST=$fixtures/list/bad-header.csv
check 'an unknown header gives no names' '' "$(_multipass_get_instance_list)"

## Tab tests: these press Tab in a real zsh.

section "70bd55cb feat: complete flags for commands"

tab_check 'top-level flags' 'multipass -' "$ref_top"
tab_check 'top-level long flags' 'multipass --' "$(long_only $ref_top)"
stop_flags=( ${=$(ref_flags stop)} )
tab_check 'stop: long flags' 'multipass stop --' "${(j: :)${(@M)stop_flags:#--*}}"
tab_check 'stop: a flag prefix' 'multipass stop --a' "${(j: :)${(@M)stop_flags:#--a*}}"
for c in $cmds; do
  tab_check "flags of $c" "multipass $c -" "$(ref_flags $c)"
done
# Regression: the branches that the change touched still complete the rest.
tab_check 'commands still complete' 'multipass st' "$st_cmds"
tab_check 'help still completes commands' 'multipass help ' "$cmds"
tab_check 'stop still completes instances' 'multipass stop ' "$(ref_instances)"

section "b245bf03 fix: find the command after global flags"

tab_check '-v before the command: flags of stop' 'multipass -v stop -' "$(ref_flags stop)"
tab_check '-v before the command: command names' 'multipass -v st' "$st_cmds"
tab_check '-v before the cursor: top-level flags' 'multipass -v -' "$ref_top"
tab_check '-v before help: command names' 'multipass -v help ' "$cmds"

section "889678d7 fix: do not complete flags after --"

tab_check 'no flags after --' 'multipass stop -- -' ''
tab_check 'no flags for the command that exec runs' 'multipass exec x -- ls -' ''
tab_check 'flags before -- still complete' 'multipass exec x --' "$(long_only "$(ref_flags exec)")"

section "16ec88c2 fix: hide multipass errors during completion"

tab_check 'unknown command, flag position' 'multipass bogus -' ''
tab_check 'unknown command, argument position' 'multipass bogus ' ''

section "05865a9c fix: complete flags after an earlier long flag"

tab_check 'after --all' 'multipass stop --all -' "$(ref_flags stop)"
tab_check 'after --name <value>' 'multipass launch --name x -' "$(ref_flags launch)"
tab_check 'after --verbose before the command' 'multipass -v --verbose stop -' "$(ref_flags stop)"
tab_check 'a real -- after a long flag still stops flags' 'multipass exec x -- ls --all -' ''

section "2ed85e87 fix: do not offer deleted instances"

for c in start stop delete shell; do
  tab_check "$c: no deleted instances" "multipass $c " "$(ref_instances)"
done
tab_check 'recover: only deleted instances' 'multipass recover ' "$(ref_instances deleted)"
if [[ $mode == mock ]]; then
  tab_check 'no IPv4 address as an instance name' 'multipass stop 10' ''
fi

section "ee34efff feat: complete instance names by command"

instances=$(ref_instances)
for c in delete info restart start stop suspend; do
  tab_check "$c: instances" "multipass $c " "$instances"
done
tab_check 'stop: instances after an instance' 'multipass stop run1 ' "$instances"
for c in exec shell clone snapshot; do
  tab_check "$c: an instance as the first argument" "multipass $c " "$instances"
  tab_check "$c: no instance as the second argument" "multipass $c run1 " ''
done
tab_check 'recover: only deleted instances' 'multipass recover ' "$(ref_instances deleted)"

# alias <instance>:<command>
tab_check 'alias: instances' 'multipass alias ' "$instances"
tab_check 'alias: nothing after <instance>:' 'multipass alias run1:' ''
tab_check 'alias: nothing for the alias name' 'multipass alias run1:ls ' ''

# mount <source> <instance>[:<path>]
tab_has 'mount: directories as the source' "multipass mount $work/fs/" 'dir1' 'file1'
tab_has 'mount: no instances as the source' 'multipass mount ' '' "$instances"
tab_check 'mount: instances after the source' "multipass mount $work/fs " "$instances"
tab_check 'mount: nothing after <instance>:' "multipass mount $work/fs run1:" ''

# transfer [<instance>:]<path> ...
tab_has 'transfer: instances' 'multipass transfer ' "$instances"
tab_has 'transfer: local files and directories' "multipass transfer $work/fs/" 'dir1 file1'
tab_check 'transfer: nothing after <instance>:' 'multipass transfer run1:' ''

# umount <instance>[:<path>]
tab_check 'umount: instances' 'multipass umount ' "$instances"
tab_check 'umount: nothing after <instance>:' 'multipass umount run1:' ''

# help <command>
tab_check 'help: commands as the first argument' 'multipass help ' "$cmds"
tab_check 'help: nothing as the second argument' 'multipass help stop ' ''

# Commands that take no instance name.
for c in unalias prefer launch list purge networks find version; do
  tab_check "$c: no instances" "multipass $c " ''
done

## User space: what worked on master must still work in a user's shell.

section "user space: the plugin aliases and other ways to call multipass"

# Load the plugin itself, so that its aliases (mp, mps, mpsp, ...) exist.
TAB_SETUP=( $base_setup $plugin_dir/multipass.plugin.zsh )
tab_check 'mp: command names' 'mp st' "$st_cmds"
tab_check 'mp: flags' 'mp stop -' "$(ref_flags stop)"
tab_check 'mp: instances' 'mp stop ' "$(ref_instances)"
tab_check 'mps (multipass shell): instances' 'mps ' "$(ref_instances)"
tab_check 'mpsp (multipass stop): flags' 'mpsp -' "$(ref_flags stop)"
TAB_SETUP=( $base_setup $tests_dir/lib/wrapper-mpw.zsh )
tab_check 'a wrapper function with compdef' 'mpw stop -' "$(ref_flags stop)"
TAB_SETUP=( $base_setup )
tab_check 'sudo multipass' 'sudo multipass stop -' "$(ref_flags stop)"
tab_check 'command multipass' 'command multipass stop -' "$(ref_flags stop)"
if [[ $mode == live ]]; then
  tab_check 'the full path of multipass' "${commands[multipass]} stop -" "$(ref_flags stop)"
fi

section "user space: shell options and IFS"

for setup in setopt-user ifs-colon; do
  TAB_SETUP=( $base_setup $tests_dir/lib/$setup.zsh )
  tab_check "$setup: command names" 'multipass st' "$st_cmds"
  tab_check "$setup: flags" 'multipass stop -' "$(ref_flags stop)"
  tab_check "$setup: flags after -v" 'multipass -v stop -' "$(ref_flags stop)"
  tab_check "$setup: flags after a long flag" 'multipass stop --all -' "$(ref_flags stop)"
  tab_check "$setup: no flags after --" 'multipass exec x -- ls -' ''
  tab_check "$setup: instances" 'multipass stop ' "$(ref_instances)"
done
TAB_SETUP=( $base_setup )

section "user space: the cursor in the middle of the line"

# ^B moves the cursor one character to the left.
tab_check 'a command name before other words' \
  $'multipass st -- x\C-b\C-b\C-b\C-b\C-b' "$st_cmds"
tab_check 'a flag before other words' \
  $'multipass stop - --all\C-b\C-b\C-b\C-b\C-b\C-b' "$(ref_flags stop)"

## Near-edge cases

section "near-edge cases"

# tab_no_error <description> <command line>: only the terminal is checked.
tab_no_error() {
  tab "$2"
  if [[ $TAB_OUT == '<'*'>' ]]; then
    fail "$1" "harness: $TAB_OUT"
  elif (( TAB_ERR || TAB_TIMEOUT_HIT )); then
    fail "$1" "the terminal showed an error, or the completion did not end"
  else
    pass "$1"
  fi
}

tab_no_error 'a quoted command word writes no error' "multipass 'stop' -"
tab_no_error 'a command word with a capital letter writes no error' 'multipass Stop -'
tab_check 'help before a flag: flags of help' 'multipass help stop -' "$(ref_flags help)"
tab_check 'the current word is -- after a real --' 'multipass stop -- --' ''
tab_check 'two global flags before the command' 'multipass -v -v st' "$st_cmds"
if [[ $mode == mock ]]; then
  export MP_TEST_LIST=$fixtures/list/crlf.csv
  tab_check 'a CRLF instance list' 'multipass stop ' 'run1 stop1'
  unset MP_TEST_LIST
fi

## Summary

print -r -- ""
print -r -- "$tests checks, $failures failed"
(( failures == 0 ))
