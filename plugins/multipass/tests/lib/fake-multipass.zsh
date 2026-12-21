# Fake multipass client for the Tab tests (mock mode).
#
# The test shell sources this file, so `multipass` is a shell function and
# no file needs an executable bit. It answers only the calls that the
# completion makes:
#
#   multipass --help             -> fixtures/help/_top.txt
#   multipass help <command>     -> fixtures/help/<command>.txt, or an error on stderr
#   multipass list --format csv  -> $MP_TEST_LIST (default: fixtures/list/states.csv)
#
# Environment:
#   MP_TEST_FIXTURES  path of the fixtures folder (required)
#   MP_TEST_LIST      path of the CSV file that `list --format csv` prints

multipass() {
  local fixtures=${MP_TEST_FIXTURES:?MP_TEST_FIXTURES is not set}

  case $1 in
    --help)
      command cat -- "$fixtures/help/_top.txt"
      ;;
    help)
      if [[ -n $2 && $2 != */* && $2 != _* && -f $fixtures/help/$2.txt ]]; then
        command cat -- "$fixtures/help/$2.txt"
      else
        print -u2 -r -- "Error: Unknown Command: '$2'"
        return 1
      fi
      ;;
    list)
      if [[ "$*" == "list --format csv" ]]; then
        command cat -- "${MP_TEST_LIST:-$fixtures/list/states.csv}"
      else
        print -u2 -r -- "Error: fake multipass does not support: $*"
        return 2
      fi
      ;;
    *)
      print -u2 -r -- "Error: fake multipass does not support: $*"
      return 2
      ;;
  esac
}
