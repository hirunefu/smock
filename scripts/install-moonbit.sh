#!/bin/sh
# Installs a MoonBit toolchain into $MOON_HOME (default ~/.moon). CI uses it;
# running it locally replaces your toolchain.
#
# usage: scripts/install-moonbit.sh [pinned|latest|record]
#   pinned  exactly the version in .moonbit-version (the default), on Linux,
#           x86_64 or aarch64. It unpacks and runs nothing before each
#           archive has the SHA-256 in .moonbit-version.sha256.
#   latest  the latest stable release, with the official installer and no
#           recorded hash
#   record  installs nothing: writes .moonbit-version.sha256 for the version
#           in .moonbit-version, after a change of it
#
# It needs curl, tar and sha256sum, and bash for latest.
set -eu
cd "$(dirname "$0")/.."

channel=${1:-pinned}
site=https://cli.moonbitlang.com
version=$(cat .moonbit-version)
# Each line names an archive by its path on the site, which has the version
# in it, so a record for another version has no hash for this one.
record=.moonbit-version.sha256
core=cores/core-$version.tar.gz

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() {
  echo "install-moonbit: $*" >&2
  exit 1
}

# toolchain_for <system>: the path of the toolchain's archive for <system>.
toolchain_for() {
  echo "binaries/$version/moonbit-$1.tar.gz"
}

# fetch <path>: downloads <path> of the site to $tmp/<path>.
fetch() {
  curl -fsSL --retry 3 --create-dirs -o "$tmp/$1" "$site/$(echo "$1" | sed 's/+/%2B/g')" ||
    fail "cannot download $1 from $site"
}

root=${MOON_HOME:-$HOME/.moon}
case $channel in
pinned)
  # linux-x86_64 or linux-aarch64; the record has no hash for another.
  toolchain=$(toolchain_for "$(uname -sm | tr 'A-Z ' 'a-z-')")
  for path in "$toolchain" "$core"; do
    digest=$(awk -v path="$path" '$2 == path { print $1 }' "$record")
    [ -n "$digest" ] || fail "$record has no hash for $path, so it is not installed." \
      "The file is for linux-x86_64 and linux-aarch64, and for one version:" \
      "when .moonbit-version changes, run scripts/install-moonbit.sh record"
    fetch "$path"
    echo "$digest  $tmp/$path" | sha256sum --check --status ||
      fail "$path does not have the SHA-256 in $record, so it is not installed"
  done

  # From here on, what the official installer, install/unix.sh, does, but
  # for adding bin to PATH in the user's shell configuration.
  mkdir -p "$root"
  [ ! "$root" -ef / ] || fail "choose a directory below / for the toolchain"
  rm -rf "${root:?}/lib" "$root/include"
  tar -xzf "$tmp/$toolchain" -C "$root"
  tar -xzf "$tmp/$core" -C "$root/lib"
  chmod +x "$root"/bin/* "$root/bin/internal/tcc"
  ln -sfn moon "$root/bin/moonx"
  (
    # moon then finds the toolchain by its own path.
    unset MOON_HOME MOON_TOOLCHAIN_ROOT
    "$root/bin/moon" -C "$root/lib/core" bundle --warn-list -a --all
    "$root/bin/moon" -C "$root/lib/core" bundle --warn-list -a --target wasm-gc --quiet
  )
  ;;
latest)
  fetch install/unix.sh
  bash "$tmp/install/unix.sh" latest
  ;;
record)
  for path in "$(toolchain_for linux-x86_64)" "$(toolchain_for linux-aarch64)" "$core"; do
    fetch "$path"
    # MoonBit publishes the hash of a toolchain's archive beside it, and
    # none for the core library's.
    if [ "$path" != "$core" ]; then
      fetch "$path.sha256"
      (cd "$tmp/${path%/*}" && sha256sum --check --quiet "${path##*/}.sha256") ||
        fail "$path does not have the SHA-256 that MoonBit publishes for it"
    fi
    (cd "$tmp" && sha256sum "$path") >>"$tmp/record"
    rm "$tmp/$path"
  done
  mv "$tmp/record" "$record"
  echo "install-moonbit: wrote $record for $version"
  exit
  ;;
*)
  echo "usage: $0 [pinned|latest|record]" >&2
  exit 2
  ;;
esac

bin=$root/bin
moonc_version=$("$bin/moonc" -v)
installed=$(echo "$moonc_version" | cut -d' ' -f1)
echo "install-moonbit: installed moonc $installed ($channel)"
if [ "$channel" = pinned ] && [ "$installed" != "v$version" ]; then
  fail "expected moonc v$version from .moonbit-version"
fi

if [ -n "${GITHUB_PATH:-}" ]; then
  echo "$bin" >>"$GITHUB_PATH"
fi
