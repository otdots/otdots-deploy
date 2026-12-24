#!/usr/bin/env bash
# OTdots installer (otdots-deploy): install or upgrade the OTdots platform, and offer apps.
# (Scripts that download this one check the line above before they run it; keep it.)
#
#   curl -fsSL --proto '=https' https://raw.githubusercontent.com/otdots/otdots-deploy/main/install.sh | bash
#
# Options (after "bash -s --" when piped):
#   --host <name>   the name people open the console at (default: this machine's name)
#   --dir <folder>  where the compose file and .env live (default: ~/otdots-deploy)
#   --tag <tag>     the OTdots version (image tag) to run (default: DEFAULT_TAG below)
#   --file <path>   use this otdots-deploy.yml instead of downloading it
#   --offer-app <address|file>
#                   lay an app beside the platform: the Apps page then shows it under
#                   "Ready to import". An https address of its Git repository, with #branch
#                   for another branch (without one: main); or a .tar.gz holding offer.json,
#                   app.json and connectors.json. May be given several times.
#   --offer-description <text>  one sentence for the card of the --offer-app before it
#                   (an address only: a .tar.gz carries its own in offer.json)
#   --offer-connector <address|file>
#                   the signed connector package such an app needs, named
#                   <id>-<version>-linux-<arch>.otconn. In an address, {id} and {version} are
#                   filled in from the offered apps' datum/connectors.json. May be given
#                   several times.
#   --build-connector <address>#<tag>
#                   build a connector on this machine from its public Git repository at a
#                   tag, not signed, and offer it (Docker builds its tools: about 10 minutes
#                   the first time). {id} and {version} are filled in from the offered apps'
#                   datum/connectors.json entries that name this repository.
#                   May be given several times.
#
# Nothing offered is imported by itself: a person imports it on the Apps page. An offer
# that cannot be laid is a warning; the platform runs all the same.
#
# Running it again upgrades: it takes the newer otdots-deploy.yml and the images of the
# version it names, and keeps the data, the licence, the keys and the passwords in .env.
set -euo pipefail

# The OTdots version this installer runs when no --tag is given. The one place it is named:
# .env gets it, and otdots-deploy.yml reads it from there.
DEFAULT_TAG=0.86.0-dev-20261223-amd64

# The otconn release --build-connector packages with, from this repository's releases.
OTCONN_VERSION=0.86.0

# Everything runs inside main, so bash has read the whole script before any of it runs:
# piped from curl, a command reading stdin would otherwise swallow the rest of it.
main() {

local REPO_RAW="${OTDOTS_DEPLOY_RAW:-https://raw.githubusercontent.com/otdots/otdots-deploy/main}"
DIR="$HOME/otdots-deploy"
HOST_NAME=""
TAG=""
LOCAL_FILE=""
DATA="$HOME/otdots"
OFFERED="$DATA/offered"
OFFER_APPS=()
OFFER_TEXTS=()
OFFER_CONNECTORS=()
BUILD_CONNECTORS=()
BUILDS="$DATA/connector-builds"

say()  { printf '\n==> %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
fail() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

# Arrays are tested for being empty before they are read: bash before 4.4 calls an empty
# array unbound under "set -u".
OFFERED_NAMES=()
LAID_APPS=()
OFFER_NEW=""
BUILD_WORK=""
BUILT=()  # one "<id> <version> <repository> <commit>" per connector built (or kept) in this run
trap '[ -z "$OFFER_NEW" ] || rm -rf "$OFFER_NEW"; [ -z "$BUILD_WORK" ] || rm -rf "$BUILD_WORK"' EXIT

get() { curl -fsSL --proto '=https' --proto-redir '=https' "$1" -o "$2"; }

# A new, empty folder inside $OFFERED: what is laid there is moved into place whole, and
# core reads only apps/ and connectors/.
new_folder() {
  [ -z "$OFFER_NEW" ] || rm -rf "$OFFER_NEW"
  OFFER_NEW="$(mktemp -d "$OFFERED/.new.XXXXXX")" || { OFFER_NEW=""; warn "this user cannot write to $OFFERED."; return 1; }
}

# The app's two files, both from one commit of the branch.
fetch_app() { # address branch folder
  local f
  if command -v git >/dev/null 2>&1; then
    GIT_TERMINAL_PROMPT=0 git clone --quiet --depth 1 --no-checkout --branch "$2" -- "$1" "$3/repo" || return 1
    git -C "$3/repo" show HEAD:datum/app.json > "$3/app.json" || return 1
    git -C "$3/repo" cat-file -e HEAD:datum/connectors.json 2>/dev/null || return 0
    git -C "$3/repo" show HEAD:datum/connectors.json > "$3/connectors.json" || return 1
    return 0
  fi
  [[ "$1" =~ ^https://github\.com/([^/]+/[^/]+)$ ]] || { warn "git is not installed, and without it only a github.com repository can be read."; return 1; }
  get "https://codeload.github.com/${BASH_REMATCH[1]%.git}/tar.gz/refs/heads/$2" "$3/repo.tar.gz" || return 1
  for f in app.json connectors.json; do
    tar -xzOf "$3/repo.tar.gz" --wildcards --no-wildcards-match-slash "*/datum/$f" > "$3/$f" 2>/dev/null || rm -f "$3/$f"
  done
}

# The "repository" an offer.json names, or nothing: the app's, not a built connector's.
offer_repository() {
  [ -f "$1" ] || return 0
  tr -d '\r\n' < "$1" | sed 's/"connectors"[[:space:]]*:.*//' \
    | sed -n 's/.*"repository"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p'
}

offer_app() { # address-or-file description
  local address="$1" text="$2" branch=main name f lay old previous
  new_folder || return 1
  lay="$OFFER_NEW/lay"; mkdir "$lay" || return 1
  case "$address" in
    https://*)
      case "$address" in *'#'*) branch="${address#*#}"; address="${address%%#*}" ;; esac
      # Both go into offer.json, so neither may hold a quote, a backslash or a sign-in.
      [[ "$address" =~ ^https://[A-Za-z0-9.:-]+/[A-Za-z0-9._~/-]+$ ]] || { warn "not a repository address: $address"; return 1; }
      [[ "$branch" =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ ]] || { warn "not a branch name: $branch"; return 1; }
      if [[ "$text" =~ [[:cntrl:]\"\\] ]]; then warn "the description may not hold a quote, a backslash or a line break."; return 1; fi
      fetch_app "$address" "$branch" "$OFFER_NEW" || { warn "could not read branch $branch of $address (a repository whose branch is not main needs #<branch>)."; return 1; }
      printf '{"repository": "%s", "branch": "%s", "description": "%s"}\n' "$address" "$branch" "$text" > "$lay/offer.json" || return 1
      name="${address%/}"; name="${name##*/}"; name="${name%.git}"
      ;;
    *)
      [ -f "$address" ] || { warn "no such file: $address"; return 1; }
      [ -z "$text" ] || warn "--offer-description is ignored for $address: the description is the one in its offer.json."
      for f in offer.json app.json connectors.json; do
        tar -xzOf "$address" "$f" > "$OFFER_NEW/$f" 2>/dev/null || tar -xzOf "$address" "./$f" > "$OFFER_NEW/$f" 2>/dev/null || rm -f "$OFFER_NEW/$f"
      done
      [ -s "$OFFER_NEW/offer.json" ] || { warn "$address holds no offer.json."; return 1; }
      mv "$OFFER_NEW/offer.json" "$lay/" || return 1
      name="${address##*/}"; name="${name%.tar.gz}"; name="${name%.tgz}"
      ;;
  esac
  [ -s "$OFFER_NEW/app.json" ] || { warn "it has no datum/app.json: not an OTdots app."; return 1; }
  mv "$OFFER_NEW/app.json" "$lay/" || return 1
  [ ! -s "$OFFER_NEW/connectors.json" ] || mv "$OFFER_NEW/connectors.json" "$lay/" || return 1
  [[ "$name" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { warn "not a folder name: $name"; return 1; }

  # One folder per name: a second app of the same name in this run is not laid over the first,
  # and replacing an earlier run's offer from another repository is said out loud (once done).
  if [ "${#LAID_APPS[@]}" -gt 0 ]; then
    for f in "${LAID_APPS[@]}"; do
      [ "$f" != "$name" ] || { warn "another app offered now is also named $name; only the first is offered."; return 1; }
    done
  fi
  previous="$(offer_repository "$OFFERED/apps/$name/offer.json")"
  [ "$previous" != "$(offer_repository "$lay/offer.json")" ] || previous=""

  chmod 755 "$lay" && chmod 644 "$lay"/* || return 1
  # The old offer stays in place until the new one is: it is moved aside, and back on failure.
  old="$OFFER_NEW/old"
  if [ -e "$OFFERED/apps/$name" ]; then
    mv "$OFFERED/apps/$name" "$old" || { warn "cannot replace $OFFERED/apps/$name."; return 1; }
  fi
  if ! mv "$lay" "$OFFERED/apps/$name"; then
    if [ -e "$old" ] && ! mv "$old" "$OFFERED/apps/$name"; then
      warn "the earlier offer of $name is left in $old; move it back to $OFFERED/apps/$name."
      OFFER_NEW=""  # kept, not cleaned up
    fi
    return 1
  fi
  [ -z "$previous" ] || warn "$name replaced the offer of $previous, which had the same name."
  LAID_APPS+=("$name")
  OFFERED_NAMES+=("$name")
  echo "Offered: $name"
}

# The connectors the apps offered in this run name, one "<id> <version> <repository>" a line
# ("-" when the entry names no repository); with an app's folder name, only that app's. No jq
# on a plain server: a small reader takes "id", "version" and "repository" from each entry of the file's
# "connectors" list, in whatever order and layout they are written.
wanted_connectors() {
  local app
  [ "${#LAID_APPS[@]}" -gt 0 ] || return 0
  for app in "${LAID_APPS[@]}"; do
    [ -z "${1:-}" ] || [ "$app" = "$1" ] || continue
    [ ! -s "$OFFERED/apps/$app/connectors.json" ] || awk '
      { s = s $0 "\n" }
      END {
        n = length(s); depth = 0; key = ""; i = 1
        while (i <= n) {
          c = substr(s, i, 1)
          if (c == "\"") {
            str = ""; j = i + 1
            while (j <= n) {
              d = substr(s, j, 1)
              if (d == "\\") { str = str substr(s, j, 2); j += 2; continue }
              if (d == "\"") break
              str = str d; j++
            }
            i = j + 1; k = i
            while (k <= n && substr(s, k, 1) ~ /[ \t\r\n]/) k++
            if (substr(s, k, 1) == ":") { key = str; i = k + 1; continue }
            if (depth == 2 && key == "id") id = str
            if (depth == 2 && key == "version") ver = str
            if (depth == 2 && key == "repository") repo = str
            key = ""; continue
          }
          if (c == "{") { depth++; if (depth == 2) { id = ""; ver = ""; repo = "" } }
          else if (c == "}") {
            if (depth == 2 && id != "" && ver != "") print id, ver, (repo == "" ? "-" : repo)
            depth--
          }
          i++
        }
      }' "$OFFERED/apps/$app/connectors.json"
  done | grep -E '^[a-z0-9._-]+ [0-9A-Za-z.+-]+ [^ ]+$' | sort -u || true
}

offer_connector() { # address-or-file
  local id version one failed=0 any=0
  case "$1" in
    https://*'{id}'* | https://*'{version}'*)
      while read -r id version _; do
        any=1
        one="${1//'{id}'/$id}"; one="${one//'{version}'/$version}"
        lay_connector "$one" || failed=1
      done < <(wanted_connectors)
      [ "$any" = 1 ] || { warn "no app offered now names a connector to fill in {id} and {version}."; return 1; }
      return "$failed"
      ;;
    *) lay_connector "$1" ;;
  esac
}

lay_connector() { # address-or-file
  local name="${1##*/}"
  [[ "$name" =~ ^[a-z0-9][a-z0-9._-]*-[0-9][0-9A-Za-z.+-]*-linux-(amd64|arm64)\.otconn$ ]] \
    || { warn "$name is not named <id>-<version>-linux-<arch>.otconn."; return 1; }
  new_folder || return 1
  case "$1" in
    https://*) get "$1" "$OFFER_NEW/$name" || { warn "could not download $1"; return 1; } ;;
    *) cp -- "$1" "$OFFER_NEW/$name" || return 1 ;;
  esac
  chmod 644 "$OFFER_NEW/$name" || return 1
  mv -f "$OFFER_NEW/$name" "$OFFERED/connectors/$name" || return 1
  OFFERED_NAMES+=("$name")
  echo "Offered: $name"
}

# A repository address without ".git" and a trailing "/": as the console compares them.
plain_repository() { local a="${1%/}"; printf '%s' "${a%.git}"; }

# The machine's architecture as a connector package names it.
package_arch() {
  case "$(uname -m)" in
    x86_64|amd64) echo amd64 ;;
    aarch64|arm64) echo arm64 ;;
    *) return 1 ;;
  esac
}

# otconn, downloaded once into $BUILDS and checked against the release's SHA256SUMS.
OTCONN=""
get_otconn() { # arch
  local name="otconn-linux-$1" dir="$BUILDS/otconn-v$OTCONN_VERSION" sums
  local base="https://github.com/otdots/otdots-deploy/releases/download/otconn-v$OTCONN_VERSION"
  [ -z "$OTCONN" ] || return 0
  mkdir -p "$dir" || return 1
  sums="$(curl -fsSL --proto '=https' --proto-redir '=https' "$base/SHA256SUMS")" \
    || { warn "could not download $base/SHA256SUMS"; return 1; }
  sums="$(awk -v n="$name" '$2 == n || $2 == "*" n {print $1; exit}' <<<"$sums")"
  [[ "$sums" =~ ^[0-9a-f]{64}$ ]] || { warn "$base/SHA256SUMS names no $name."; return 1; }
  if [ ! -x "$dir/$name" ] || ! echo "$sums  $dir/$name" | sha256sum -c --quiet - >/dev/null 2>&1; then
    get "$base/$name" "$dir/$name.part" || { warn "could not download $base/$name"; return 1; }
    echo "$sums  $dir/$name.part" | sha256sum -c --quiet - >/dev/null 2>&1 \
      || { rm -f "$dir/$name.part"; warn "$base/$name does not match its SHA256SUMS; not used."; return 1; }
    chmod 755 "$dir/$name.part" && mv -f "$dir/$name.part" "$dir/$name" || return 1
  fi
  OTCONN="$dir/$name"
}

# The top-level "id" or "version" of a connector.json (no jq on a plain server).
manifest_field() { # file key
  tr -d '\r\n' < "$1" | sed 's/"[a-z_]*"[[:space:]]*:[[:space:]]*[{[].*//' \
    | sed -n "s/.*\"$2\"[[:space:]]*:[[:space:]]*\"\\([^\"]*\\)\".*/\\1/p"
}

build_connector() { # address#tag, with {id} and {version} possibly in either
  local address="${1%%#*}" tag="" id version repo one one_tag failed=0 any=0
  case "$1" in *'#'*) tag="${1#*#}" ;; esac
  [ -n "$tag" ] || { warn "--build-connector $1 names no tag: give <address>#<tag>."; return 1; }
  case "$1" in
    *'{id}'* | *'{version}'*)
      while read -r id version repo; do
        one="${address//'{id}'/$id}"; one="${one//'{version}'/$version}"
        [ "$(plain_repository "$repo")" = "$(plain_repository "$one")" ] || continue
        any=1
        one_tag="${tag//'{id}'/$id}"; one_tag="${one_tag//'{version}'/$version}"
        build_one "$one" "$one_tag" "$id" "$version" || failed=1
      done < <(wanted_connectors)
      [ "$any" = 1 ] || { warn "no app offered now names a connector from $address to fill in {id} and {version}."; return 1; }
      return "$failed"
      ;;
    *) build_one "$address" "$tag" "" "" ;;
  esac
}

build_one() { # address tag [id version]: what the app expects, when it names them
  local address="$1" tag="$2" id="$3" version="$4" arch src name commit sum log
  [[ "$address" =~ ^https://[A-Za-z0-9.:-]+/[A-Za-z0-9._~/-]+$ ]] || { warn "not a repository address: $address"; return 1; }
  [[ "$tag" =~ ^[A-Za-z0-9][A-Za-z0-9._/+-]*$ ]] || { warn "not a tag: $tag"; return 1; }
  command -v git >/dev/null 2>&1 || { warn "git is not installed: a connector cannot be built without it."; return 1; }
  arch="$(package_arch)" || { warn "connectors are built for amd64 and arm64 only; this machine is $(uname -m)."; return 1; }
  mkdir -p "$BUILDS" || { warn "cannot write to $BUILDS."; return 1; }
  [ -z "$BUILD_WORK" ] || rm -rf "$BUILD_WORK"
  BUILD_WORK="$(mktemp -d "$BUILDS/work.XXXXXX")" || { BUILD_WORK=""; warn "cannot write to $BUILDS."; return 1; }
  src="$BUILD_WORK/src"
  GIT_TERMINAL_PROMPT=0 git clone --quiet --depth 1 --branch "$tag" -c advice.detachedHead=false -- "$address" "$src" \
    || { warn "could not read tag $tag of $address."; return 1; }
  commit="$(git -C "$src" rev-parse HEAD)" || return 1
  [ -s "$src/connector.json" ] || { warn "$address at $tag has no connector.json: not an OTdots connector."; return 1; }
  if [ -z "$id" ]; then
    id="$(manifest_field "$src/connector.json" id)"; version="$(manifest_field "$src/connector.json" version)"
  fi
  name="$id-$version-linux-$arch.otconn"
  [[ "$name" =~ ^[a-z0-9][a-z0-9._-]*-[0-9][0-9A-Za-z.+-]*-linux-(amd64|arm64)\.otconn$ ]] \
    || { warn "$address at $tag does not name a usable id and version."; return 1; }

  # Built before from the same commit, and still the same file: kept.
  if [ -f "$OFFERED/connectors/$name" ] && [ -f "$BUILDS/$name.built" ]; then
    sum="$(sha256sum "$OFFERED/connectors/$name" | awk '{print $1}')"
    if [ "$(cat "$BUILDS/$name.built")" = "$commit $sum" ]; then
      echo "Already offered: $name, built from $address at $tag (${commit:0:12}); not built again."
      BUILT+=("$id $version $(plain_repository "$address") $commit")
      OFFERED_NAMES+=("$name")
      rm -rf "$BUILD_WORK"; BUILD_WORK=""
      return 0
    fi
  fi

  get_otconn "$arch" || return 1
  log="$BUILDS/$id-$version.log"
  say "Building the connector $id $version on this machine, from $address at $tag. About 10 minutes the first time; later builds reuse what was downloaded"
  if ! (cd "$src" && "$OTCONN" package . --unsigned --arch "$arch") > "$log" 2>&1; then
    tail -n 15 "$log" >&2 || true
    warn "building $id $version failed; the whole output is in $log."
    return 1
  fi
  [ -f "$src/dist/$name" ] || { warn "the build wrote no dist/$name (connector.json names another id or version than the app?); see $log."; return 1; }
  new_folder || return 1
  cp -- "$src/dist/$name" "$OFFER_NEW/$name" && chmod 644 "$OFFER_NEW/$name" || return 1
  mv -f "$OFFER_NEW/$name" "$OFFERED/connectors/$name" || return 1
  sum="$(sha256sum "$OFFERED/connectors/$name" | awk '{print $1}')"
  echo "$commit $sum" > "$BUILDS/$name.built" || true
  rm -rf "$BUILD_WORK"; BUILD_WORK=""
  BUILT+=("$id $version $(plain_repository "$address") $commit")
  OFFERED_NAMES+=("$name")
  echo "Offered: $name (built from ${commit:0:12}, not signed)"
}

# Each offered app's offer.json names the connectors built for it: their repository and the
# commit they were built from, which the console shows beside "Not signed".
note_built_connectors() {
  local app entry id version repo commit list f body b_id b_version
  [ "${#LAID_APPS[@]}" -gt 0 ] && [ "${#BUILT[@]}" -gt 0 ] || return 0
  for app in "${LAID_APPS[@]}"; do
    f="$OFFERED/apps/$app/offer.json"
    list=""
    while read -r id version _; do
      for entry in "${BUILT[@]}"; do
        read -r b_id b_version repo commit <<<"$entry"
        [ "$b_id $b_version" = "$id $version" ] || continue
        list="${list:+$list, }{\"id\": \"$id\", \"version\": \"$version\", \"repository\": \"$repo\", \"commit\": \"$commit\"}"
      done
    done < <(wanted_connectors "$app")
    [ -n "$list" ] || continue
    if grep -q '"connectors"' "$f"; then
      warn "$f already names connectors; the built ones are not added to it."
      continue
    fi
    body="$(cat "$f")" || continue
    body="${body%\}*}"
    [[ "$body" == *'{'* ]] || { warn "$f is not a JSON object; the built connectors are not added to it."; continue; }
    if ! { printf '%s, "connectors": [%s]}\n' "$body" "$list" > "$f.new" && chmod 644 "$f.new" && mv -f "$f.new" "$f"; }; then
      rm -f "$f.new"; warn "could not write $f."
    fi
  done
}

while [ $# -gt 0 ]; do
  case "$1" in
    --host) HOST_NAME="${2:?--host needs a name}"; shift 2 ;;
    --dir)  DIR="${2:?--dir needs a folder}"; shift 2 ;;
    --tag)  TAG="${2:?--tag needs a tag}"; shift 2 ;;
    --file) LOCAL_FILE="${2:?--file needs a path}"; shift 2 ;;
    --offer-app) OFFER_APPS+=("${2:?--offer-app needs an address or a file}"); OFFER_TEXTS+=(""); shift 2 ;;
    --offer-description)
      [ "${#OFFER_APPS[@]}" -gt 0 ] || fail "--offer-description comes after the --offer-app it describes."
      OFFER_TEXTS[${#OFFER_APPS[@]}-1]="${2:?--offer-description needs a text}"; shift 2 ;;
    --offer-connector) OFFER_CONNECTORS+=("${2:?--offer-connector needs an address or a file}"); shift 2 ;;
    --build-connector) BUILD_CONNECTORS+=("${2:?--build-connector needs <address>#<tag>}"); shift 2 ;;
    -h|--help)
      echo "Options: --host <name>  --dir <folder>  --tag <tag>  --file <otdots-deploy.yml>"
      echo "         --offer-app <address|file>  --offer-description <text>  --offer-connector <address|file>"
      echo "         --build-connector <address>#<tag>"
      echo "See https://github.com/otdots/otdots-deploy#readme"
      exit 0 ;;
    *) fail "unknown option: $1 (see --help)" ;;
  esac
done

# The version and the console name go into .env as they are: only plain names pass.
if [ -z "$TAG" ]; then
  [ "$DEFAULT_TAG" != "REPLACE-WITH-RELEASE-TAG" ] \
    || fail "this installer does not name an OTdots version yet. Give one with --tag, e.g.: curl -fsSL --proto '=https' https://raw.githubusercontent.com/otdots/otdots-deploy/main/install.sh | bash -s -- --tag <version>"
  TAG="$DEFAULT_TAG"
fi
[[ "$TAG" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$ ]] || fail "not an image tag: $TAG (letters, digits, '.', '_' and '-' only)."
# A name other computers can reach resolves to an address outside 127.0.0.0/8; a name
# only this machine knows (Ubuntu's "<name>.localdomain" in /etc/hosts) resolves to 127.0.1.1.
name_leaves_machine() { getent ahostsv4 "$1" 2>/dev/null | awk '{print $1}' | grep -qv '^127\.'; }
# The address this machine uses on its network: the source of its default route.
machine_address() {
  local a
  a="$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p' | head -1)"
  [ -n "$a" ] || a="$(hostname -I 2>/dev/null | awk '{print $1}')"
  printf '%s' "$a"
}
valid_host() { [[ "$1" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]{0,251}[A-Za-z0-9])?(:[0-9]{1,5})?$ ]]; }
[ -z "$HOST_NAME" ] || valid_host "$HOST_NAME" || fail "not a host name: $HOST_NAME (a name or IPv4 address, optionally with :port)."

# Relative files are meant from where the script was started, before it changes folder.
local i here="$PWD"
case "$LOCAL_FILE" in "" | /*) ;; *) LOCAL_FILE="$here/$LOCAL_FILE" ;; esac
if [ "${#OFFER_APPS[@]}" -gt 0 ]; then
  for i in "${!OFFER_APPS[@]}"; do
    case "${OFFER_APPS[$i]}" in https://* | /*) ;; *) OFFER_APPS[i]="$here/${OFFER_APPS[$i]}" ;; esac
  done
fi
if [ "${#OFFER_CONNECTORS[@]}" -gt 0 ]; then
  for i in "${!OFFER_CONNECTORS[@]}"; do
    case "${OFFER_CONNECTORS[$i]}" in https://* | /*) ;; *) OFFER_CONNECTORS[i]="$here/${OFFER_CONNECTORS[$i]}" ;; esac
  done
fi

# --- 1. Checks --------------------------------------------------------------
say "Checking this machine"
[ "$(uname -s)" = "Linux" ] || fail "this installer is for Linux."
case "$(uname -m)" in
  x86_64|amd64) ;;
  *) fail "the OTdots images are published for amd64 (x86_64) only; this machine is $(uname -m)." ;;
esac
command -v docker >/dev/null 2>&1 || fail "Docker is not installed. Install Docker Engine: https://docs.docker.com/engine/install/"
docker info >/dev/null 2>&1 || fail "this user cannot use Docker. Add it to the docker group (sudo usermod -aG docker \$USER), log in again, and rerun."
docker compose version >/dev/null 2>&1 || fail "the Docker Compose plugin is missing. Install it: https://docs.docker.com/compose/install/linux/"
command -v curl >/dev/null 2>&1 || [ -n "$LOCAL_FILE" ] || fail "curl is not installed."

mem_gb=$(awk '/MemTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo)
[ "$mem_gb" -ge 7 ] || fail "OTdots needs at least 8 GB of memory; this machine has ${mem_gb} GB."
mkdir -p "$DATA"
# Before the first start, as this user: Docker would make a missing folder as root.
mkdir -p "$OFFERED/apps" "$OFFERED/connectors" 2>/dev/null || true
chmod 755 "$OFFERED" "$OFFERED/apps" "$OFFERED/connectors" 2>/dev/null || true
disk_gb=$(df -Pk "$DATA" | awk 'NR==2 {printf "%d", $4/1024/1024}')
[ "$disk_gb" -ge 20 ] || fail "OTdots needs at least 20 GB free under $DATA; there are ${disk_gb} GB."

UPGRADE=0
case " $(docker ps --format '{{.Names}}' | tr '\n' ' ') " in *" datumcore "*) UPGRADE=1 ;; esac
if [ "$UPGRADE" = 0 ] && command -v ss >/dev/null 2>&1; then
  for p in 80 443 4222 18883; do
    if [ -n "$(ss -Hltn "sport = :$p")" ]; then
      fail "port $p is already in use on this machine; OTdots needs it (80, 443, 4222, 18883)."
    fi
  done
fi
echo "Linux amd64, Docker $(docker version --format '{{.Server.Version}}'), ${mem_gb} GB memory, ${disk_gb} GB free."

# --- 2. The compose file ----------------------------------------------------
mkdir -p "$DIR"
cd "$DIR"
if [ -n "$LOCAL_FILE" ]; then
  say "Using $LOCAL_FILE"
  cp "$LOCAL_FILE" otdots-deploy.yml.new
else
  say "Downloading otdots-deploy.yml"
  get "$REPO_RAW/otdots-deploy.yml" otdots-deploy.yml.new || fail "could not download $REPO_RAW/otdots-deploy.yml"
fi
grep -q 'datumcore' otdots-deploy.yml.new || fail "the downloaded otdots-deploy.yml is not the OTdots compose file."
mv otdots-deploy.yml.new otdots-deploy.yml

# --- 3. .env, once; the version every run ---------------------------------------
random() { head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n'; }
if [ -f .env ]; then
  for k in OTDOTS_CLICKHOUSE_PASSWORD OTDOTS_POSTGRES_PASSWORD OTDOTS_POSTGRES_APP_PASSWORD; do
    grep -q "^$k=." .env || fail "$DIR/.env has no $k. It was not written by this installer; add the database passwords this install was started with, then rerun."
  done
  [ -z "$HOST_NAME" ] || warn "--host is ignored: $DIR/.env keeps the console address it has. Change OTDOTS_CONSOLE_ORIGIN there to move it."
  say "Keeping $DIR/.env (console address and database passwords unchanged)"
else
  if [ -d "$DATA/datumcore/postgres/data" ] || [ -d "$DATA/datumcore/clickhouse/data" ]; then
    fail "$DATA already holds OTdots data from an install this installer did not make, and its database passwords are unknown. Write them into $DIR/.env yourself, or move $DATA away to start fresh."
  fi
  if [ -z "$HOST_NAME" ]; then
    HOST_NAME="$(hostname -f 2>/dev/null || hostname)"
    if ! name_leaves_machine "$HOST_NAME"; then
      local ip
      ip="$(machine_address)"
      if [ -n "$ip" ]; then
        warn "this machine's name, $HOST_NAME, leads only back to this machine, so other computers cannot open it. The console is at this machine's address, $ip. Give a name people can reach with --host <name>."
        HOST_NAME="$ip"
      fi
    fi
    valid_host "$HOST_NAME" || fail "this machine's name, $HOST_NAME, cannot be a console address. Give one with --host <name>."
  fi
  say "Writing $DIR/.env (console at https://$HOST_NAME, new random database passwords)"
  umask 077
  cat > .env <<EOF
# Written by install.sh. Keep this file private: it holds this install's database passwords.
COMPOSE_FILE=otdots-deploy.yml
OTDOTS_CONSOLE_ORIGIN=https://$HOST_NAME
OTDOTS_CLICKHOUSE_PASSWORD=$(random)
OTDOTS_POSTGRES_PASSWORD=$(random)
OTDOTS_POSTGRES_APP_PASSWORD=$(random)
EOF
  umask 022
fi
chmod 600 .env
if grep -q '^OTDOTS_IMAGE_TAG=' .env; then
  sed -i "s|^OTDOTS_IMAGE_TAG=.*|OTDOTS_IMAGE_TAG=$TAG|" .env
else
  echo "OTDOTS_IMAGE_TAG=$TAG" >> .env
fi
echo "OTdots version: $TAG"

# --- 4. Start -----------------------------------------------------------------
say "Downloading the images (the first time takes a few minutes)"
docker compose pull --quiet
say "Starting OTdots"
docker compose up -d --remove-orphans

say "Waiting for OTdots core"
origin=$(sed -n 's/^OTDOTS_CONSOLE_ORIGIN=//p' .env)
code=""
for _ in $(seq 1 120); do
  logs=$(docker compose logs datumcore 2>/dev/null || true)
  # On a run over an existing install core may not restart, so its log can still
  # hold the first start's line after the code was used: ask core itself.
  if [[ "$logs" == *"first installation"* ]] || [ "$UPGRADE" = 1 ]; then
    code=$(docker compose exec -T datumcore ./datumcore setup-code 2>/dev/null | grep -Eo '[0-9]{4}-[0-9]{4}' | head -1 || true)
    [ -n "$code" ] && break
  fi
  if [ "$UPGRADE" = 1 ] && curl -ksf -o /dev/null "https://127.0.0.1/"; then
    break
  fi
  sleep 5
done

# --- 5. The offers --------------------------------------------------------------
if [ "$(( ${#OFFER_APPS[@]} + ${#OFFER_CONNECTORS[@]} + ${#BUILD_CONNECTORS[@]} ))" -gt 0 ]; then
  say "Laying the apps and connectors to import"
  if ! grep -q '/datumspace/offered' otdots-deploy.yml; then
    warn "this otdots-deploy.yml does not show $OFFERED to core: take the newer one."
  fi
  if [ "${#OFFER_APPS[@]}" -gt 0 ]; then
    for i in "${!OFFER_APPS[@]}"; do
      offer_app "${OFFER_APPS[$i]}" "${OFFER_TEXTS[$i]}" || warn "${OFFER_APPS[$i]} is not offered; run this again, or import it on the Apps page by its address."
    done
  fi
  if [ "${#OFFER_CONNECTORS[@]}" -gt 0 ]; then
    for i in "${!OFFER_CONNECTORS[@]}"; do
      offer_connector "${OFFER_CONNECTORS[$i]}" || warn "${OFFER_CONNECTORS[$i]} is not offered; run this again, or import it on the Connector types page."
    done
  fi
  if [ "${#BUILD_CONNECTORS[@]}" -gt 0 ]; then
    for i in "${!BUILD_CONNECTORS[@]}"; do
      build_connector "${BUILD_CONNECTORS[$i]}" || warn "the connector of ${BUILD_CONNECTORS[$i]} is not offered; run this again, or import it on the Connector types page from its repository."
    done
    note_built_connectors
  fi
fi

not_running=$(docker compose ps --format '{{.Service}} {{.State}}' | awk '$2 != "running" && $1 !~ /-init$|-image$/ {print $1}' | tr '\n' ' ')
[ -z "$not_running" ] || echo "Not running yet: $not_running(check with: cd $DIR && docker compose ps)"

echo
echo "OTdots is up."
echo "  Console:  $origin"
if [ -n "$code" ]; then
  echo "  Set-up code: $code"
  echo "  Open the console, enter the code, then name your organisation and its first Super admin."
elif [ "$UPGRADE" = 1 ]; then
  echo "  Upgraded; your data and sign-ins are unchanged."
else
  echo "  The set-up code is not ready yet. In a minute, run:"
  echo "    cd $DIR && docker compose exec datumcore ./datumcore setup-code"
fi
[ "${#OFFERED_NAMES[@]}" -eq 0 ] || echo "  Offered:  ${OFFERED_NAMES[*]} (sign in, open Apps, Ready to import)"
echo "  Files:    $DIR (keep .env private)   Data: $DATA"
}

main "$@" </dev/null
