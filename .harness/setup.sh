#!/bin/bash
# Download the stock upstream packages the test harness needs from ContentDB
# (content.luanti.org) into upstream/, skipping any that are already there:
#   upstream/minetest_game   Minetest Game
#   upstream/mobs            Mobs Redo (mod name "mobs")
#   upstream/mobs_monster    Mobs Redo monsters
# Downloaded zips are kept in downloads/. Neither folder is committed.
set -eu

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
ROOT=$(dirname "$SCRIPT_DIR")
UPSTREAM=$ROOT/upstream
DOWNLOADS=$ROOT/downloads
API=https://content.luanti.org/api/packages

mkdir -p "$UPSTREAM" "$DOWNLOADS"

# fetch <author>/<name> <folder>
fetch() {
  local pkg=$1 folder=$2 url
  if [ -d "$UPSTREAM/$folder" ]; then
    echo "$folder: already in upstream/, skipping"
    return 0
  fi
  # The releases list is newest first; take the latest release's zip.
  url=$(curl -fsSL "$API/$pkg/releases/" | python3 -c 'import json, sys; print(json.load(sys.stdin)[0]["url"])')
  echo "$folder: downloading $url"
  curl -fsSL -o "$DOWNLOADS/$folder.zip" "$url"
  local tmp
  tmp=$(mktemp -d "$UPSTREAM/.extract-$folder.XXXXXX")
  unzip -q "$DOWNLOADS/$folder.zip" -d "$tmp"
  if [ ! -d "$tmp/$folder" ]; then
    echo "$folder: unexpected archive layout" >&2
    rm -rf "$tmp"
    return 1
  fi
  mv "$tmp/$folder" "$UPSTREAM/$folder"
  rm -rf "$tmp"
  echo "$folder: installed in upstream/$folder"
}

fetch Luanti/minetest_game minetest_game
fetch TenPlus1/mobs mobs
fetch TenPlus1/mobs_monster mobs_monster
