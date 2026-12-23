#!/bin/sh
# Adds texts found in the latest build to the String Catalog. Build the app first.
set -e
cd "$(dirname "$0")/.."
find DerivedData/Build/Intermediates.noindex/TravelFriend.build -path '*TravelFriend.build*' -name '*.stringsdata' ! -path '*Tests*' -print0 |
  xargs -0 sh -c 'for f in "$@"; do set -- "$@" --stringsdata "$f"; shift; done; xcrun xcstringstool sync App/Resources/Localizable.xcstrings "$@"' sh
