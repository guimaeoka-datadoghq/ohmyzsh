# multipass completion tests

These tests check the changes to `_multipass` since `master`. They press Tab in a real
interactive zsh, through a pseudo-terminal (`zsh/zpty`).

## Requirements

- Linux (Ubuntu) with zsh 5.8 or later and perl. For example: `sudo apt install zsh`.
- For `--live` only: the multipass client in `PATH`, for example `sudo snap install multipass`.

## Run

From the root of the repository:

```sh
zsh plugins/multipass/tests/multipass.test.zsh          # mock mode
zsh plugins/multipass/tests/multipass.test.zsh --live   # real multipass client
zsh plugins/multipass/tests/multipass.test.zsh --omz    # through ~/.zshrc and Oh My Zsh
```

With `--omz`, each test shell reads `~/.zshrc`, so Oh My Zsh loads the plugin the same
way as for you, together with your other plugins and settings. Before the tests, the
script checks that the `_multipass` that Oh My Zsh loads resolves to the file in this
repository, for example through a link in `~/.oh-my-zsh/custom/plugins/multipass`.
`--omz` and `--live` can go together.

Each check prints `PASS` or `FAIL`. The exit status is 1 if a check fails, and 2 if
the environment is not usable.

## Modes

- **Mock mode** needs no multipass. It uses help texts that were captured from
  multipass 1.17.2 (`fixtures/help/`), and a fake client that is a shell function
  (`lib/fake-multipass.zsh`). The instance list comes from `fixtures/list/states.csv`.
- **Live mode** uses the installed client. It compares the flags with the help text of
  the installed version, and the instance names with `multipass list --format csv`.
  It does not create or change instances.

## Files

- `multipass.test.zsh`: the checks.
- `lib/tab.zsh`: the pseudo-terminal harness.
- `lib/fake-multipass.zsh`: the fake client for mock mode.
- `lib/setopt-user.zsh`, `lib/ifs-colon.zsh`, `lib/wrapper-mpw.zsh`: user shell setups.
- `fixtures/help/`: `multipass --help` (`_top.txt`) and `multipass help <command>`.
- `fixtures/list/`: CSV outputs of `multipass list --format csv`.
