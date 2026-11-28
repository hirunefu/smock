#!/bin/sh
# Tests of the check of the L4 list (scripts/check-l4-packages.py), which
# CI runs on every push. Each test writes a small tree into a temporary
# directory, a list and the site counts of a few packages, runs the check
# on it, and checks its exit status and what it prints: each problem, and
# the count, which says that it found no other. The last tests run it on
# the checkout, on the committed list.
#
# It needs what the check needs: python3.
#
# usage: scripts/test-check-l4-packages.sh
set -eu
cd "$(dirname "$0")/.."

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
root=$tmp/tree
list=mutation/l4-packages.txt

passed=0
failed=0
pass() {
  passed=$((passed + 1))
  echo "ok   $*"
}
fail() {
  failed=$((failed + 1))
  echo "FAIL $*"
}

# tree: makes $root anew, with the site counts of settings, yaml, http1
# and cmd/smock, and no list.
tree() {
  rm -rf "$root"
  mkdir -p "$root"
  counts settings yaml http1 cmd/smock
}

# counts <package>...: writes a file of site counts for each package, as
# scripts/mutation/ratchet.py names it: mutation/site-counts/<package>.jsonl.
counts() {
  for package in "$@"; do
    file "mutation/site-counts/$package.jsonl" <<'JSONL'
{"file":"a.mbt","definition":"f","text":"0123456789abcdef","pinned":{"ROR":1},"full":{"ROR":1}}
JSONL
  done
}

# file <path>: writes its standard input to <path> in the tree.
file() {
  mkdir -p "$(dirname "$root/$1")"
  cat >"$root/$1"
}

# header: writes the list with the committed list's lines that name no
# package, its header, read as the checks read a line: blank once its
# comment is cut off.
header() {
  mkdir -p "$root/mutation"
  awk '{ line = $0; sub(/#.*/, "", line) } line ~ /^[[:space:]]*$/' "$list" >"$root/$list"
}

# check <name> [<argument>...]: runs the check on the tree, or with the
# arguments given, its output into $tmp/<name>.out and its exit status
# into $tmp/<name>.status.
check() {
  name=$1
  shift
  [ "$#" -gt 0 ] || set -- "$root"
  status=0
  python3 scripts/check-l4-packages.py "$@" >"$tmp/$name.out" 2>&1 || status=$?
  echo "$status" >"$tmp/$name.status"
}

# exits <name> <status>: the check <name> exited with <status>.
exits() {
  if [ "$(cat "$tmp/$1.status")" = "$2" ]; then
    pass "$1: exits with $2"
  else
    fail "$1: exits with $(cat "$tmp/$1.status"), not $2"
    sed 's/^/     /' "$tmp/$1.out"
  fi
}

# says <name> <line>: the check <name> printed <line>.
says() {
  if grep -qxF -- "$2" "$tmp/$1.out"; then
    pass "$1: says $2"
  else
    fail "$1: does not say $2"
    sed 's/^/     /' "$tmp/$1.out"
  fi
}

# mentions <name> <text>: the check <name> printed <text> in some line.
mentions() {
  if grep -qF -- "$2" "$tmp/$1.out"; then
    pass "$1: mentions $2"
  else
    fail "$1: does not mention $2"
    sed 's/^/     /' "$tmp/$1.out"
  fi
}

# lines <name> <count>: the check <name> printed <count> lines.
lines() {
  if [ "$(wc -l <"$tmp/$1.out" | tr -d ' ')" = "$2" ]; then
    pass "$1: prints $2 lines"
  else
    fail "$1: prints $(wc -l <"$tmp/$1.out" | tr -d ' ') lines, not $2"
    sed 's/^/     /' "$tmp/$1.out"
  fi
}

# --- Lists that pass --------------------------------------------------------

# The committed list's header alone names no package.
tree
header
check header
exits header 0
says header "check-l4-packages: no package is at L4"
lines header 1

# The header and two packages, each with its site counts.
tree
header
printf 'settings\nhttp1\n' >>"$root/$list"
check two
exits two 0
says two "check-l4-packages: 2 packages at L4, each with its site counts"
lines two 1

# A line names what is left of it once its comment is cut off and its white
# space stripped, as the merge check and the release check read it: a name
# with spaces or a tab around it and a comment after it, a line of white
# space, a comment after white space, and a package in a directory of
# another, named by its path.
tree
file "$list" <<'TXT'
# A comment.

  yaml	# at L4 since a ticket's approval

   # an indented comment
cmd/smock
TXT
check reading
exits reading 0
says reading "check-l4-packages: 2 packages at L4, each with its site counts"
lines reading 1

# --- Names that are no package ---------------------------------------------

# A name with no file of site counts: a misspelled package, a directory
# that holds packages but is none, and a package that has no site.
tree
header
printf 'settings\nsetings\ncmd\nprng\n' >>"$root/$list"
check no-package
exits no-package 1
n=$(wc -l <"$root/$list" | tr -d ' ')
says no-package "$root/$list:$((n - 2)): setings: mutation/site-counts/ has no setings.jsonl, so no package has that directory"
says no-package "$root/$list:$((n - 1)): cmd: mutation/site-counts/ has no cmd.jsonl, so no package has that directory"
says no-package "$root/$list:$n: prng: mutation/site-counts/ has no prng.jsonl, so no package has that directory"
says no-package "check-l4-packages: 4 names, 3 problems"
lines no-package 4

# A package's directory in another case, in its last part or a part
# before: git and the weekly run's report spell a directory in one case
# only, so it is no package, also on a filesystem that ignores case.
tree
file "$list" <<'TXT'
Settings
YAML
cmd/Smock
CMD/smock
http1
TXT
check case
exits case 1
says case "$root/$list:1: Settings: mutation/site-counts/ has no Settings.jsonl, so no package has that directory"
says case "$root/$list:2: YAML: mutation/site-counts/ has no YAML.jsonl, so no package has that directory"
says case "$root/$list:3: cmd/Smock: mutation/site-counts/ has no cmd/Smock.jsonl, so no package has that directory"
says case "$root/$list:4: CMD/smock: mutation/site-counts/ has no CMD/smock.jsonl, so no package has that directory"
says case "check-l4-packages: 5 names, 4 problems"
lines case 5

# A line of the header that has lost its #, which the checks would read as
# a package.
tree
file "$list" <<'TXT'
# The packages at L4.
One package a line, by its directory, as mutation/site-counts/ names it:
yaml
TXT
check header-line
exits header-line 1
says header-line "$root/$list:2: One package a line, by its directory, as mutation/site-counts/ names it:: mutation/site-counts/ has no One package a line, by its directory, as mutation/site-counts/ names it:.jsonl, so no package has that directory"
says header-line "check-l4-packages: 2 names, 1 problem"
lines header-line 2

# A name that leaves the directory of site counts, or that is no path below
# the checkout, even where a file of that name is there.
tree
file "$list" <<'TXT'
cmd/../yaml
/yaml
./yaml
cmd//smock
yaml/
TXT
check paths
exits paths 1
says paths "$root/$list:1: cmd/../yaml: is not a package's directory, a path below the checkout"
says paths "$root/$list:2: /yaml: is not a package's directory, a path below the checkout"
says paths "$root/$list:3: ./yaml: is not a package's directory, a path below the checkout"
says paths "$root/$list:4: cmd//smock: is not a package's directory, a path below the checkout"
says paths "$root/$list:5: yaml/: is not a package's directory, a path below the checkout"
says paths "check-l4-packages: 5 names, 5 problems"
lines paths 6

# Without the directory of site counts, every name is no package.
rm -rf "$root"
file "$list" <<'TXT'
yaml
TXT
check no-counts
exits no-counts 1
says no-counts "$root/$list:1: yaml: mutation/site-counts/ has no yaml.jsonl, so no package has that directory"
says no-counts "check-l4-packages: 1 name, 1 problem"

# --- A name twice -----------------------------------------------------------

# A package named again, once with a comment after it, and a name that is
# no package named again: each later line is said once, as named again.
tree
file "$list" <<'TXT'
yaml
http1
yaml
http1  # again
nothing
nothing
TXT
check twice
exits twice 1
says twice "$root/$list:3: yaml: named again, first on line 1"
says twice "$root/$list:4: http1: named again, first on line 2"
says twice "$root/$list:5: nothing: mutation/site-counts/ has no nothing.jsonl, so no package has that directory"
says twice "$root/$list:6: nothing: named again, first on line 5"
says twice "check-l4-packages: 6 names, 4 problems"
lines twice 5

# --- What the check cannot read --------------------------------------------

# A tree with no list, and arguments that are not a tree.
tree
check no-list
exits no-list 2
mentions no-list "check-l4-packages: cannot read $root/$list:"
lines no-list 1

check option --help
exits option 2
mentions option "usage: python3 scripts/check-l4-packages.py [<tree>]"

check two-trees "$root" "$root"
exits two-trees 2
mentions two-trees "usage: python3 scripts/check-l4-packages.py [<tree>]"

# --- The committed list -----------------------------------------------------

# On the checkout, as CI runs it, with no argument and from another
# directory: the committed list passes.
here=$(pwd)
status=0
(cd "$tmp" && python3 "$here/scripts/check-l4-packages.py") >"$tmp/committed.out" 2>&1 || status=$?
echo "$status" >"$tmp/committed.status"
exits committed 0
lines committed 1
if grep -qE '^check-l4-packages: (no package is at L4|1 package at L4, each with its site counts|[0-9]+ packages at L4, each with its site counts)$' "$tmp/committed.out"; then
  pass "committed: says how many packages are at L4"
else
  fail "committed: says $(cat "$tmp/committed.out")"
fi

# The committed list twice over, with the committed site counts: each
# package it names is named again in the second copy, and nothing else is
# a problem.
count=$(sed -n 's/^check-l4-packages: \([0-9][0-9]*\) packages* at L4, each with its site counts$/\1/p' "$tmp/committed.out")
rm -rf "$root"
mkdir -p "$root/mutation"
cp -R mutation/site-counts "$root/mutation/site-counts"
cat "$list" "$list" >"$root/$list"
check committed-twice
if [ -z "$count" ]; then
  exits committed-twice 0
  says committed-twice "check-l4-packages: no package is at L4"
else
  exits committed-twice 1
  if [ "$count" -eq 1 ]; then
    says committed-twice "check-l4-packages: 2 names, 1 problem"
  else
    says committed-twice "check-l4-packages: $((2 * count)) names, $count problems"
  fi
  lines committed-twice $((count + 1))
  if [ "$(grep -c ': named again, first on line [0-9]*$' "$tmp/committed-twice.out")" = "$count" ]; then
    pass "committed-twice: says each of the $count names again"
  else
    fail "committed-twice: does not say each of the $count names again"
    sed 's/^/     /' "$tmp/committed-twice.out"
  fi
fi

echo
echo "test-check-l4-packages: $passed passed, $failed failed"
[ "$failed" -eq 0 ]
