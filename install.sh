#!/usr/bin/env bash
# OTdots installer (otdots-deploy): install, update or remove the OTdots platform, and offer apps.
# (Scripts that download this one check the line above before they run it; keep it.)
#
#   curl -fsSL --proto '=https' https://raw.githubusercontent.com/otdots/otdots-deploy/main/install.sh | bash
#
# Options (after "bash -s --" when piped):
#   --host <name>   the name people open the console at (default: this machine's name)
#   --dir <folder>  where the compose file and .env live (default: ~/otdots-deploy)
#   --tag <tag>     the OTdots version (image tag) to run (default: DEFAULT_TAG below)
#   --file <path>   use this otdots-deploy.yml instead of downloading it
#   --accept-eula   accept the End User Licence Agreement (EULA.md) on behalf of your
#                   organisation without being asked, for unattended installs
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
#   --update        update the install in --dir: the newest images of the version in its .env
#                   (or of --tag, which .env then keeps). Data, passwords and licence stay.
#   --uninstall     remove the install in --dir: containers, networks, volumes, data and images.
#                   Lists them first and deletes only after you type yes.
#   --keep-data     with --uninstall: keep the data, the volumes, .env (its passwords open the data)
#                   and the images, so installing the same version again downloads nothing
#   --yes           with --uninstall: do not ask, for scripts
#
# Nothing offered is imported by itself: a person imports it on the Apps page. An offer
# that cannot be laid is a warning; the platform runs all the same.
#
# Running it again upgrades: it takes the newer otdots-deploy.yml and the images of the
# version it names, and keeps the data, the licence, the keys and the passwords in .env.
set -euo pipefail

# The OTdots version this installer runs when no --tag is given. The one place it is named:
# .env gets it, and otdots-deploy.yml reads it from there.
DEFAULT_TAG=latest-amd64

# The otconn release --build-connector packages with, from this repository's releases.
OTCONN_VERSION=0.86.0

# The End User Licence Agreement a customer accepts before an install: EULA.md of this
# repository. show_eula prints its first lines; change them together with that file.
EULA_VERSION=1.0
EULA_LINK=https://github.com/otdots/otdots-deploy/blob/main/EULA.md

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
UPDATE=0
UNINSTALL=0
KEEP_DATA=0
YES=0
ACCEPT_EULA=0
# In --dir: the images this installer downloaded that were not on the machine before, and the
# images and volumes an --uninstall --keep-data left. One "image <name>" or "volume <name>" a line.
RECORD=.otdots-installed
# In --dir, only after a download that failed: what Docker said.
PULL_LOG=otdots-pull.log
# In --dir: when, how and by which user of this machine the EULA was accepted, a line each time.
EULA_NOTE=eula-accepted.txt
ACCEPTED=""
LIMIT_REACHED="Docker Hub's download limit was reached for this machine (anonymous downloads are limited). Nothing was changed. Try again in a few hours, or sign in first with: docker login"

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

# --- Update and remove ------------------------------------------------------------

need_docker() {
  command -v docker >/dev/null 2>&1 || fail "Docker is not installed. Install Docker Engine: https://docs.docker.com/engine/install/"
  docker info >/dev/null 2>&1 || fail "this user cannot use Docker. Add it to the docker group (sudo usermod -aG docker \$USER), log in again, and rerun."
}

show_eula() {
  say "OTdots runs under the OtDots End User Licence Agreement, version $EULA_VERSION. Read it here:"
  cat <<EOF
  $EULA_LINK

It begins:

  1.1 This End User Licence Agreement ("Agreement") is between OTdots B.V., a private limited
  company registered in the Netherlands [...], and the organisation that installs, accesses or
  uses the Software ("Customer", "you").

  1.2 You accept this Agreement when an authorised person ticks "I accept" in the Software,
  passes the installer's acceptance option, or signs an order that refers to it. The person who
  accepts confirms that they may bind the Customer. If you do not accept, do not install or use
  the Software.

EOF
}

eula_line() { echo "$(date -u +%Y-%m-%dT%H:%M:%SZ) End User Licence Agreement $EULA_VERSION accepted $1 by $(id -un)"; }

# Before anything is changed. An acceptance is noted in $EULA_NOTE on this machine once the
# install goes ahead, and sent nowhere.
accept_eula() {
  local answer=""
  if [ "$ACCEPT_EULA" = 1 ]; then
    show_eula
    echo "End User Licence Agreement $EULA_VERSION: accepted by --accept-eula."
    ACCEPTED="$(eula_line "with --accept-eula")"
    return 0
  fi
  if ! { : < /dev/tty; } 2>/dev/null; then
    show_eula
    fail "there is no terminal to ask on. Read the End User Licence Agreement, and add --accept-eula to accept it on behalf of your organisation. Nothing was changed."
  fi
  # On the terminal, like the question: the output may go to a file.
  show_eula > /dev/tty
  printf 'Do you accept the End User Licence Agreement %s on behalf of your organisation? [y/N] ' "$EULA_VERSION" > /dev/tty
  IFS= read -r answer < /dev/tty || true
  case "$answer" in
    [yY] | [yY][eE][sS])
      echo "End User Licence Agreement $EULA_VERSION: accepted."
      ACCEPTED="$(eula_line "at the installer's question")" ;;
    *) fail "the End User Licence Agreement was not accepted. Nothing was changed." ;;
  esac
}

# What an earlier run noted under "image" or "volume"; nothing when there is no record.
recorded() { [ ! -f "$RECORD" ] || sed -n "s/^$1 //p" "$RECORD"; }

env_value() { [ ! -f "$DIR/.env" ] || sed -n "s/^$1=//p" "$DIR/.env" | tail -1; }

# Moves into the folder of an existing install, or stops.
enter_install() {
  local given="$DIR"
  DIR="$(cd "$DIR" 2>/dev/null && pwd)" || fail "OTdots is not installed in $given: there is no such folder. Name its folder with --dir <folder>."
  cd "$DIR"
  # The record alone is what a first install leaves whose download stopped half-way.
  if [ ! -f "$RECORD" ] && ! grep -q '^OTDOTS_' .env 2>/dev/null && ! grep -q 'otdots/datumcore' otdots-deploy.yml 2>/dev/null; then
    fail "OTdots is not installed in $DIR. Name its folder with --dir <folder>."
  fi
}

# This install's containers, into OWN_IDS, OWN_NAMES, OWN_IMAGES, OWN_NETS and OWN_VOLUMES:
# the ones Compose made from the otdots-deploy.yml in $DIR, and the ones the platform started
# itself (the edge, app servers, editors), which Compose does not know. Those carry an OTdots
# label and use this install's data folders or its networks. OTHERS lists every other
# container that uses the data folders.
find_containers() {
  local us=$'\x1f' rs=$'\x1e' format all line id name image dir files role edge nets mounts m n own pass
  OWN_IDS=(); OWN_NAMES=(); OWN_IMAGES=(); OWN_NETS=(); OWN_VOLUMES=(); OTHERS=(); PROJECT=""; FOUND_DATA=0; ELSEWHERE=""
  all="$(docker ps -aq)" || fail "docker ps failed."
  [ -n "$all" ] || return 0
  format="{{.Id}}$us{{.Name}}$us{{.Config.Image}}"
  format+="$us{{with index .Config.Labels \"com.docker.compose.project.working_dir\"}}{{.}}{{end}}"
  format+="$us{{with index .Config.Labels \"com.docker.compose.project.config_files\"}}{{.}}{{end}}"
  format+="$us{{with index .Config.Labels \"com.docker.compose.project\"}}{{.}}{{end}}"
  format+="$us{{with index .Config.Labels \"com.otdots.role\"}}{{.}}{{end}}"
  format+="$us{{with index .Config.Labels \"datum.app.edge\"}}{{.}}{{end}}{{with index .Config.Labels \"datum.dev.edge\"}}{{.}}{{end}}{{with index .Config.Labels \"datum.ide.edge\"}}{{.}}{{end}}"
  format+="$us{{range \$k, \$v := .NetworkSettings.Networks}}{{\$k}}$rs{{end}}"
  format+="$us{{range .Mounts}}{{if eq .Type \"volume\"}}v{{.Name}}{{else}}b{{.Source}}{{end}}$rs{{end}}"
  # A container that goes away meanwhile is only missing from the output.
  # shellcheck disable=SC2086
  all="$(docker inspect --type container --format "$format" $all 2>/dev/null || true)"
  if [ -z "$all" ]; then
    [ -n "$(docker ps -aq)" ] || return 0
    fail "docker inspect failed, so this machine's containers are unknown."
  fi
  for pass in compose platform; do
    while IFS="$us" read -r id name image dir files line role edge nets mounts; do
      [ -n "$id" ] || continue
      own=0
      if [ -n "$dir" ]; then
        case "$files" in
          *otdots-deploy.yml*)
            if [ "$dir" = "$DIR" ] || [ "$(cd "$dir" 2>/dev/null && pwd -P)" = "$(pwd -P)" ]; then
              own=1
            elif uses_data "$mounts"; then
              ELSEWHERE="$dir"
            fi ;;
        esac
        if [ "$pass" = platform ]; then
          [ "$own" = 1 ] || note_other "${name#/}" "$mounts"
          continue
        fi
        [ "$own" = 1 ] || continue
        PROJECT="$line"
      else
        [ "$pass" = platform ] || continue
        if [ -n "$role$edge" ] && uses_data "$mounts"; then own=1; fi
        # "coreedge-xuid" is the edge every install has; another edge on this machine has its own.
        if [ "$own" = 0 ] && [ "$edge" = coreedge-xuid ]; then
          while IFS= read -r -d "$rs" n; do
            case " ${OWN_NETS[*]-} " in *" $n "*) own=1 ;; esac
          done <<<"$nets"
        fi
        [ "$own" = 1 ] || { note_other "${name#/}" "$mounts"; continue; }
      fi
      ! uses_data "$mounts" || FOUND_DATA=1
      OWN_IDS+=("$id"); OWN_NAMES+=("${name#/}"); OWN_IMAGES+=("$image")
      while IFS= read -r -d "$rs" n; do
        case "$n" in bridge | host | none) ;; *) OWN_NETS+=("$n") ;; esac
      done <<<"$nets"
      while IFS= read -r -d "$rs" m; do
        case "$m" in v*) OWN_VOLUMES+=("${m#v}") ;; esac
      done <<<"$mounts"
    done <<<"$all"
  done
}

# The folders the platform keeps in $DATA. Anything else there (another edge's folder, a
# person's own files) is not this install's, and stays.
DATA_FOLDERS="app_releases app_versions apps-www connector-builds datumcore datumedge ide-egress nginx offered"

uses_data() { # mounts, as find_containers reads them
  local m f
  while IFS= read -r -d $'\x1e' m; do
    for f in $DATA_FOLDERS; do
      case "$m/" in "b$DATA/$f/"*) return 0 ;; esac
    done
  done <<<"$1"
  return 1
}
note_other() { # name mounts
  if uses_data "$2"; then OTHERS+=("$1"); return 0; fi
  case $'\x1e'"$2" in *$'\x1e'"b$DATA"$'\x1e'*) OTHERS+=("$1") ;; esac
}

# Another user's ~/otdots is another folder: Compose would start on empty data, and an
# uninstall would look for the data in the wrong place.
check_home() {
  [ -z "$ELSEWHERE" ] || fail "the OTdots that keeps its data in $DATA is installed in $ELSEWHERE, not in $DIR. Give --dir $ELSEWHERE. Nothing was changed."
  # After a half finished --uninstall only containers without data may be left.
  case " ${OWN_NAMES[*]-} " in *" postgres "* | *" datumcore "*) ;; *) return 0 ;; esac
  [ "$FOUND_DATA" = 1 ] || fail "the OTdots in $DIR does not keep its data in $DATA. Run this as the user who installed it."
}

# docker compose on the downloaded otdots-deploy.yml.new, before it and .env are in place. Before
# the first install there are no passwords yet; Compose only wants them to be set.
compose_new() (
  files="${COMPOSE_FILE:-$(env_value COMPOSE_FILE)}"; files="${files//[\"\']/}"; files="${files:-otdots-deploy.yml}"
  export COMPOSE_FILE="${files//otdots-deploy.yml/otdots-deploy.yml.new}" OTDOTS_IMAGE_TAG="$TAG"
  [ -f .env ] || export OTDOTS_CLICKHOUSE_PASSWORD=none OTDOTS_POSTGRES_PASSWORD=none OTDOTS_POSTGRES_APP_PASSWORD=none
  docker compose "$@"
)

limit_reached() { grep -qiE 'toomanyrequests|too many requests|pull rate limit' "$1"; }

# Before anything is changed: images that cannot be downloaded leave the machine as it was.
download_images() {
  local image images id missing=() present=()
  images="$(compose_new config --images 2>/dev/null | sort -u || true)"
  while IFS= read -r image; do
    [ -n "$image" ] || continue
    if id="$(docker image inspect --format '{{.Id}}' "$image" 2>/dev/null)"; then present+=("$id $image"); else missing+=("$image"); fi
  done <<<"$images"
  if [ "$UPDATE" = 0 ] && [ -n "$images" ] && [ "${#missing[@]}" -eq 0 ] && grep -qx kept "$RECORD" 2>/dev/null; then
    say "The images of $TAG are still on this machine; nothing to download"
    return 0
  fi
  say "Downloading the images of $TAG (the first time takes a few minutes)"
  # Noted before the download, so that an interrupted one is known too.
  for image in ${missing[@]+"${missing[@]}"}; do
    grep -qxF "image $image" "$RECORD" 2>/dev/null || echo "image $image" >> "$RECORD"
  done
  if compose_new pull --quiet > "$PULL_LOG" 2>&1; then rm -f "$PULL_LOG"; return 0; fi

  rm -f otdots-deploy.yml.new
  # A name that already moved to a newer image goes back: the platform starts apps by these names.
  for image in ${present[@]+"${present[@]}"}; do
    docker tag "${image%% *}" "${image#* }" >/dev/null 2>&1 || true
  done
  for image in ${missing[@]+"${missing[@]}"}; do
    docker image inspect "$image" >/dev/null 2>&1 && continue
    grep -vxF "image $image" "$RECORD" > "$RECORD.new" || true
    mv "$RECORD.new" "$RECORD"
  done
  [ -s "$RECORD" ] || rm -f "$RECORD"
  ! limit_reached "$PULL_LOG" || fail "$LIMIT_REACHED
(What Docker said is in $DIR/$PULL_LOG.)"
  tail -n 15 "$PULL_LOG" >&2 || true
  fail "could not download the images of $TAG. Nothing was changed. What Docker said is in $DIR/$PULL_LOG."
}

# The images to delete, into IMAGES: the recorded ones, and the otdots/* ones of this install's
# version. An earlier download of a version that moved on has no tag any more: it is named by
# its ID, with "(older download of <name>)" after it. LEFT_IMAGES: other images of the compose
# file, which were here before or which an older installer did not record.
find_images() {
  local tag="" image repos="" others="" id
  local -A seen=()
  IMAGES=(); LEFT_IMAGES=()
  tag="$(env_value OTDOTS_IMAGE_TAG)"
  if [ -f otdots-deploy.yml ]; then # an --uninstall --keep-data has deleted it
    repos="$(sed -n 's/^ *image: *\(otdots\/[a-z0-9_-]*\):.*/\1/p' otdots-deploy.yml | sort -u)"
    others="$(sed -n 's/^ *image: *\([^ $]*\)$/\1/p' otdots-deploy.yml | sort -u)"
  fi
  while IFS= read -r image; do
    [ -n "$image" ] && [ -z "${seen[$image]-}" ] || continue
    seen[$image]=1
    docker image inspect "${image%% *}" >/dev/null 2>&1 || continue
    IMAGES+=("$image")
  done < <(
    recorded image
    for image in ${OWN_IMAGES[@]+"${OWN_IMAGES[@]}"}; do case "$image" in otdots/*) echo "$image" ;; esac; done
    [ -z "$tag" ] || for image in $repos; do echo "$image:$tag"; done
    docker images --filter dangling=true --format '{{.Repository}} {{.ID}}' \
      | while read -r image id; do
          case " ${repos//$'\n'/ } " in *" $image "*) echo "$id (older download of $image)" ;; esac
        done
  )
  while IFS= read -r image; do
    [ -n "$image" ] && [ -z "${seen[$image]-}" ] || continue
    seen[$image]=1
    LEFT_IMAGES+=("$image")
  done < <(
    for image in $others; do
      ! docker image inspect "$image" >/dev/null 2>&1 || echo "$image"
      docker images --filter dangling=true --format '{{.ID}}' "${image%:*}"
    done
    for image in $repos; do docker images --format '{{.Repository}}:{{.Tag}}' "$image" | grep -v '<none>' || true; done
  )
}

# The networks and volumes to delete, into NETS and VOLUMES.
find_networks_and_volumes() {
  local name label
  local -A seen=()
  NETS=(); VOLUMES=()
  while IFS= read -r name; do
    [ -n "$name" ] && [ -z "${seen[$name]-}" ] || continue
    seen[$name]=1
    label="$(docker network inspect --format '{{with index .Labels "com.docker.compose.project"}}{{.}}{{end}}/{{with index .Labels "datum.app.edge"}}{{.}}{{end}}{{with index .Labels "datum.ide.edge"}}{{.}}{{end}}' "$name" 2>/dev/null)" || continue
    case "$label" in "$PROJECT/" | /coreedge-xuid) NETS+=("$name") ;; esac
  done < <(
    printf '%s\n' ${OWN_NETS[@]+"${OWN_NETS[@]}"}
    for name in app-network ide-net; do
      docker network ls --format '{{.Name}}' --filter "label=com.docker.compose.project=$PROJECT" --filter "label=com.docker.compose.network=$name"
    done
  )
  seen=()
  while IFS= read -r name; do
    [ -n "$name" ] && [ -z "${seen[$name]-}" ] || continue
    seen[$name]=1
    label="$(docker volume inspect --format '{{with index .Labels "com.docker.compose.project"}}{{.}}{{end}}' "$name" 2>/dev/null)" || continue
    # The compose file's volume, the edge's "ramdisk", and the unnamed ones of the containers.
    if [ "$label" = "$PROJECT" ] || [ "$name" = ramdisk ] || [[ "$name" =~ ^[0-9a-f]{64}$ ]]; then VOLUMES+=("$name"); fi
  done < <(
    printf '%s\n' ${OWN_VOLUMES[@]+"${OWN_VOLUMES[@]}"}
    recorded volume
    docker volume ls -q --filter "label=com.docker.compose.project=$PROJECT" --filter "label=com.docker.compose.volume=ramdisk"
  )
}

# Containers write the data as root and as their own users, so a container deletes it: this
# user may not. It is also on every install, as its database.
CLEANER=postgres:16

uninstall() {
  local f item out answer="" failed=0 folders=() others=() left=() pass

  need_docker
  enter_install
  find_containers
  check_home
  if [ -z "$PROJECT" ]; then
    PROJECT="$(env_value COMPOSE_PROJECT_NAME)"
    [ -n "$PROJECT" ] || PROJECT="$(basename "$DIR" | tr '[:upper:]' '[:lower:]' | sed 's/[^a-z0-9_-]//g; s/^[_-]*//')"
  fi
  find_networks_and_volumes
  find_images
  for f in "$DATA"/* "$DATA"/.[!.]*; do
    [ -e "$f" ] || [ -L "$f" ] || continue
    case " $DATA_FOLDERS " in
      *" ${f##*/} "*) if [ -L "$f" ]; then others+=("$f (a link; what it leads to stays)"); else folders+=("${f##*/}"); fi ;;
      *)
        if [ "$DIR" = "$DATA" ]; then case "${f##*/}" in .env | otdots-deploy.yml | "$RECORD" | "$PULL_LOG" | "$EULA_NOTE") continue ;; esac; fi
        [ "$f" = "$DIR" ] || others+=("$f") ;;
    esac
  done
  if [ "$KEEP_DATA" = 0 ] && [ "${#folders[@]}" -gt 0 ]; then
    [ "${#OTHERS[@]}" -eq 0 ] || fail "containers that are not part of this install use its data in $DATA: ${OTHERS[*]}. Remove them first, or keep the data with --keep-data. Nothing was deleted."
    [ ! -e "$DATA/.git" ] || fail "$DATA is also a Git checkout, so its folders may not be OTdots data. Move the checkout away, or keep the data with --keep-data. Nothing was deleted."
  fi

  if [ "$KEEP_DATA" = 1 ]; then
    # Without them nobody can open the data that stays; the containers still know them.
    for item in OTDOTS_CLICKHOUSE_PASSWORD OTDOTS_POSTGRES_PASSWORD OTDOTS_POSTGRES_APP_PASSWORD; do
      [ -n "$(env_value "$item")" ] || fail "$DIR/.env has no $item, and the data that stays cannot be opened without it. The containers still hold the passwords: write them into $DIR/.env first. Nothing was deleted."
    done
  fi

  say "This removes OTdots from this machine. It deletes:"
  list "Containers" ${OWN_NAMES[@]+"${OWN_NAMES[@]}"}
  list "Networks" ${NETS[@]+"${NETS[@]}"}
  if [ "$KEEP_DATA" = 0 ]; then
    list "Volumes" ${VOLUMES[@]+"${VOLUMES[@]}"}
    list "Data, with the licence and the keys" ${folders[@]+"${folders[@]/#/$DATA/}"}
  fi
  if [ "$KEEP_DATA" = 0 ]; then
    list "Images" ${IMAGES[@]+"${IMAGES[@]}"}
    list "Install folder" "$DIR (otdots-deploy.yml, .env)"
  else
    list "Compose file" "$DIR/otdots-deploy.yml"
    echo
    echo "It keeps:"
    list "Data, with the licence and the keys" ${folders[@]+"${folders[@]/#/$DATA/}"}
    list "Volumes" ${VOLUMES[@]+"${VOLUMES[@]}"}
    list "The passwords that open the data" "$DIR/.env"
    list "Images" ${IMAGES[@]+"${IMAGES[@]}"}
  fi
  if [ "$KEEP_DATA" = 0 ] && [ "${#others[@]}" -gt 0 ]; then
    echo; list "Not touched, not made by this installer" "${others[@]}"
  fi

  if [ "$YES" = 0 ]; then
    { : < /dev/tty; } 2>/dev/null || fail "there is no terminal to ask on. Add --yes to remove without asking. Nothing was deleted."
    if [ "$KEEP_DATA" = 0 ]; then
      printf '\nThe data cannot be brought back. Type yes to delete all of this: ' > /dev/tty
    else
      printf '\nType yes to go on: ' > /dev/tty
    fi
    IFS= read -r answer < /dev/tty || true
    [ "$answer" = yes ] || fail "not confirmed. Nothing was deleted."
  fi

  if [ "$KEEP_DATA" = 0 ] && [ "${#folders[@]}" -gt 0 ] && ! docker image inspect "$CLEANER" >/dev/null 2>&1; then
    say "Downloading $CLEANER, which deletes the data files this user may not"
    if ! out="$(docker pull --quiet "$CLEANER" 2>&1)"; then
      ! limit_reached /dev/stdin <<<"$out" || fail "$LIMIT_REACHED"
      printf '%s\n' "$out" >&2
      fail "could not download $CLEANER. Nothing was deleted."
    fi
    IMAGES+=("$CLEANER")
  fi
  if [ "$KEEP_DATA" = 1 ]; then
    for item in ${VOLUMES[@]+"${VOLUMES[@]}"}; do
      grep -qxF "volume $item" "$RECORD" 2>/dev/null || echo "volume $item" >> "$RECORD"
    done
    # A later --uninstall finds them here: otdots-deploy.yml, which names them, is deleted now.
    for item in ${IMAGES[@]+"${IMAGES[@]}"}; do
      grep -qxF "image $item" "$RECORD" 2>/dev/null || echo "image $item" >> "$RECORD"
    done
  fi

  say "Stopping and removing the containers"
  # Core first, then the edge: each would start again what it looks after. A second look
  # finds what they started meanwhile.
  for pass in 1 2 3; do
    [ "${#OWN_IDS[@]}" -gt 0 ] || break
    for f in datumcore datumedgectrl coreedgenode; do
      for item in "${!OWN_NAMES[@]}"; do
        [ "${OWN_NAMES[$item]}" != "$f" ] || docker stop -t 60 "${OWN_IDS[$item]}" >/dev/null 2>&1 || true
      done
    done
    docker stop -t 60 "${OWN_IDS[@]}" >/dev/null 2>&1 || true
    docker rm -f "${OWN_IDS[@]}" >/dev/null 2>&1 || true
    find_containers
  done
  [ "${#OWN_IDS[@]}" -eq 0 ] || fail "could not remove the containers ${OWN_NAMES[*]}. The data, the images and $DIR are still there; run this again."

  for item in ${NETS[@]+"${NETS[@]}"}; do
    docker network rm "$item" >/dev/null 2>&1 || left+=("network $item (in use)")
  done
  if [ "$KEEP_DATA" = 0 ]; then
    for item in ${VOLUMES[@]+"${VOLUMES[@]}"}; do
      docker volume rm "$item" >/dev/null 2>&1 || left+=("volume $item (in use)")
    done
    if [ "${#folders[@]}" -gt 0 ]; then
      say "Deleting the data in $DATA"
      # One file system: a disk or share mounted inside is not emptied.
      docker run --rm --network none --user 0 --userns host --security-opt label=disable --entrypoint rm \
        --mount "type=bind,source=$DATA,target=/data" "$CLEANER" \
        -rf --one-file-system -- "${folders[@]/#//data/}" || true
      for f in "${folders[@]}"; do [ ! -e "$DATA/$f" ] || left+=("$DATA/$f"); done
    fi
  fi

  if [ "$KEEP_DATA" = 0 ]; then
    say "Deleting the images"
    for item in ${IMAGES[@]+"${IMAGES[@]}"}; do
      # Without force: Docker keeps an image another container uses.
      docker image rm "${item%% *}" >/dev/null 2>&1 || ! docker image inspect "${item%% *}" >/dev/null 2>&1 || left+=("image $item (in use)")
    done
  fi

  if [ "$KEEP_DATA" = 1 ]; then
    rm -f otdots-deploy.yml otdots-deploy.yml.new "$PULL_LOG"
    # "kept" tells the next install that this is no first start.
    [ ! -f "$RECORD" ] || sed -i '/^kept$/d' "$RECORD"
    echo kept >> "$RECORD"
    echo
    echo "OTdots is removed; its data and its images are kept."
    echo "  Data:      $DATA"
    echo "  Passwords: $DIR/.env (the data cannot be opened without them)"
    item="$(env_value OTDOTS_IMAGE_TAG)"
    echo "  To install again on this data, run the installer again: it goes on with ${item:-the version you give with --tag}, or with a newer one you give with --tag."
    echo "  The same version needs no new download: its images are still on this machine."
    echo "  To delete the data and the images too, run it with --uninstall."
  elif [ "${#left[@]}" -gt 0 ] && [[ " ${left[*]} " == *" $DATA/"* ]]; then
    # .env stays while data does: its passwords open it, and a second run needs it.
    warn "some data could not be deleted, so $DIR is kept. Delete it with sudo, or run this again."
    failed=1
  else
    rm -f otdots-deploy.yml otdots-deploy.yml.new .env "$RECORD" "$PULL_LOG" "$EULA_NOTE"
    cd /
    rmdir "$DIR" 2>/dev/null || left+=("$DIR (holds other files)")
    [ ! -d "$DATA" ] || rmdir "$DATA" 2>/dev/null || [ "${#others[@]}" -gt 0 ] || left+=("$DATA")
    echo
    echo "OTdots is removed."
  fi
  [ "${#left[@]}" -eq 0 ] || { echo; list "Left" "${left[@]}"; }
  case " ${folders[*]-} " in
    *" connector-builds "*) echo; echo "Docker may still hold what it downloaded to build connectors; this installer does not delete that." ;;
  esac
  if [ "${#LEFT_IMAGES[@]}" -gt 0 ]; then
    echo
    if [ "$KEEP_DATA" = 1 ]; then
      echo "These images may be used by other software, or are other OTdots versions. They stay too, and --uninstall leaves them; a new install uses those it needs:"
      printf '  %s\n' "${LEFT_IMAGES[@]}"
    else
      echo "These images may be used by other software, or are other OTdots versions, and were left:"
      echo "  docker image rm ${LEFT_IMAGES[*]}"
    fi
  fi
  return "$failed"
}

list() { # title items
  local title="$1"; shift
  [ $# -gt 0 ] || return 0
  printf '  %s:\n' "$title"
  printf '    %s\n' "$@"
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
    --update) UPDATE=1; shift ;;
    --uninstall) UNINSTALL=1; shift ;;
    --keep-data) KEEP_DATA=1; shift ;;
    --yes) YES=1; shift ;;
    --accept-eula) ACCEPT_EULA=1; shift ;;
    -h|--help)
      echo "Options: --host <name>  --dir <folder>  --tag <tag>  --file <otdots-deploy.yml>"
      echo "         --accept-eula               accept the End User Licence Agreement without being asked:"
      echo "                                     $EULA_LINK"
      echo "         --offer-app <address|file>  --offer-description <text>  --offer-connector <address|file>"
      echo "         --build-connector <address>#<tag>"
      echo "         --update                    newest images of the installed version, or of --tag; keeps all data"
      echo "         --uninstall [--keep-data] [--yes]"
      echo "                                     remove OTdots, its data and its images, after you type yes;"
      echo "                                     --keep-data keeps the data and the images"
      echo "See https://github.com/otdots/otdots-deploy#readme"
      exit 0 ;;
    *) fail "unknown option: $1 (see --help)" ;;
  esac
done

[ "$UPDATE$UNINSTALL" != 11 ] || fail "give --update or --uninstall, not both."
[ "$UNINSTALL" = 1 ] || [ "$KEEP_DATA$YES" = 00 ] || fail "--keep-data and --yes go with --uninstall."
if [ "$UNINSTALL" = 1 ]; then
  uninstall
  return 0
fi

# The version and the console name go into .env as they are: only plain names pass.
local TAG_GIVEN="$TAG"
[ "$UPDATE" = 0 ] || [ -n "$TAG" ] || TAG="$(env_value OTDOTS_IMAGE_TAG)"
# Data an --uninstall --keep-data left goes on with its own version, never with an older one.
if [ -z "$TAG" ] && grep -qx kept "$DIR/$RECORD" 2>/dev/null; then TAG="$(env_value OTDOTS_IMAGE_TAG)"; fi
if [ -z "$TAG" ]; then
  [ "$DEFAULT_TAG" != "REPLACE-WITH-RELEASE-TAG" ] \
    || fail "this installer does not name an OTdots version yet. Give one with --tag, e.g.: curl -fsSL --proto '=https' https://raw.githubusercontent.com/otdots/otdots-deploy/main/install.sh | bash -s -- --tag <version>"
  TAG="$DEFAULT_TAG"
fi
[[ "$TAG" =~ ^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$ ]] || fail "not an image tag: $TAG (letters, digits, '.', '_' and '-' only)."
# A name other computers can reach resolves to an address outside 127.0.0.0/8; a name
# only this machine knows (Ubuntu's "<name>.localdomain" in /etc/hosts) resolves to 127.0.1.1.
name_leaves_machine() { getent ahostsv4 "$1" 2>/dev/null | awk '{print $1}' | grep -v '^127\.' >/dev/null; }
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
need_docker
docker compose version >/dev/null 2>&1 || fail "the Docker Compose plugin is missing. Install it: https://docs.docker.com/compose/install/linux/"
command -v curl >/dev/null 2>&1 || [ -n "$LOCAL_FILE" ] || fail "curl is not installed."

if [ "$UPDATE" = 1 ]; then
  enter_install
  find_containers
  check_home
  if [ ! -f .env ] || [ ! -f otdots-deploy.yml ] || [ ! -d "$DATA/datumcore" ]; then
    fail "there is no complete install in $DIR with its data in $DATA. Run the installer without --update, as the user who installed it."
  fi
fi

mem_gb=$(awk '/MemTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo)
[ "$mem_gb" -ge 7 ] || fail "OTdots needs at least 8 GB of memory; this machine has ${mem_gb} GB."
[ "$UPDATE" = 1 ] || accept_eula
mkdir -p "$DATA"
# Before the first start, as this user: Docker would make a missing folder as root.
mkdir -p "$OFFERED/apps" "$OFFERED/connectors" 2>/dev/null || true
chmod 755 "$OFFERED" "$OFFERED/apps" "$OFFERED/connectors" 2>/dev/null || true
disk_gb=$(df -Pk "$DATA" | awk 'NR==2 {printf "%d", $4/1024/1024}')
[ "$disk_gb" -ge 20 ] || fail "OTdots needs at least 20 GB free under $DATA; there are ${disk_gb} GB."

UPGRADE=0
case " $(docker ps --format '{{.Names}}' | tr '\n' ' ') " in *" datumcore "*) UPGRADE=1 ;; esac
# OTdots may be half stopped: its own web server then holds the ports.
[ "$UPDATE" = 0 ] || [ -z "$(docker ps -q --filter "label=com.docker.compose.project=${PROJECT:--}")" ] || UPGRADE=1
if [ "$UPGRADE" = 0 ] && command -v ss >/dev/null 2>&1; then
  for p in 80 443 4222 18883; do
    if [ -n "$(ss -Hltn "sport = :$p")" ]; then
      fail "port $p is already in use on this machine; OTdots needs it (80, 443, 4222, 18883)."
    fi
  done
fi
if [ "$UPDATE" = 1 ] || grep -qx kept "$DIR/$RECORD" 2>/dev/null; then UPGRADE=1; fi
echo "Linux amd64, Docker $(docker version --format '{{.Server.Version}}'), ${mem_gb} GB memory, ${disk_gb} GB free."

# --- 2. The compose file ----------------------------------------------------
mkdir -p "$DIR"
cd "$DIR"
DIR="$PWD"
if [ -n "$LOCAL_FILE" ]; then
  say "Using $LOCAL_FILE"
  cp "$LOCAL_FILE" otdots-deploy.yml.new
else
  say "Downloading otdots-deploy.yml"
  get "$REPO_RAW/otdots-deploy.yml" otdots-deploy.yml.new || fail "could not download $REPO_RAW/otdots-deploy.yml"
fi
grep -q 'datumcore' otdots-deploy.yml.new || fail "the downloaded otdots-deploy.yml is not the OTdots compose file."

# --- 3. The images ----------------------------------------------------------------
# What .env needs is checked first, so that nobody waits for a download that ends in a refusal.
if [ -f .env ]; then
  for k in OTDOTS_CLICKHOUSE_PASSWORD OTDOTS_POSTGRES_PASSWORD OTDOTS_POSTGRES_APP_PASSWORD; do
    grep -q "^$k=." .env || fail "$DIR/.env has no $k. It was not written by this installer; add the database passwords this install was started with, then rerun."
  done
  [ -z "$HOST_NAME" ] || warn "--host is ignored: $DIR/.env keeps the console address it has. Change OTDOTS_CONSOLE_ORIGIN there to move it."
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
fi
download_images

# --- 4. The compose file and .env, once; the version every run ------------------
mv otdots-deploy.yml.new otdots-deploy.yml
random() { head -c 24 /dev/urandom | od -An -tx1 | tr -d ' \n'; }
if [ -f .env ]; then
  say "Keeping $DIR/.env (console address and database passwords unchanged)"
else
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
[ -z "$ACCEPTED" ] || echo "$ACCEPTED" >> "$EULA_NOTE"

# --- 5. Start -----------------------------------------------------------------
say "Starting OTdots"
docker compose up -d --remove-orphans
[ ! -f "$RECORD" ] || sed -i '/^kept$/d' "$RECORD"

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

# --- 6. The offers --------------------------------------------------------------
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
if [ "$UPDATE" = 1 ] && [ -z "$TAG_GIVEN" ] && [ "$TAG" != "$DEFAULT_TAG" ] \
  && [ "$(printf '%s\n' "$TAG" "$DEFAULT_TAG" | sort -V | tail -1)" = "$DEFAULT_TAG" ]; then
  echo "  Version:  still $TAG. There is a newer one, $DEFAULT_TAG; to move to it, add --tag $DEFAULT_TAG."
fi
echo "  Files:    $DIR (keep .env private)   Data: $DATA"
}

main "$@" </dev/null
