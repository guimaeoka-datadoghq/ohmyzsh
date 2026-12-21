# A user wrapper function that reuses the multipass completion.
mpw() { multipass "$@"; }
compdef mpw=multipass
