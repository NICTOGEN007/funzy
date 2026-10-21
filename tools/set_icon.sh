#!/bin/sh
# Makes one of the icon concepts in branding/icons/ the app's icon on Android
# and Linux:
#
#   tools/set_icon.sh a      # the clay F
#   tools/set_icon.sh d      # the buddy
#
# The sets come from `flutter test tool/gen_logos_test.dart` (run in app/).
set -e
root="$(cd "$(dirname "$0")/.." && pwd)"
id="$1"
src="$root/branding/icons/$id"
if [ -z "$id" ] || [ ! -d "$src" ]; then
  echo "usage: $0 a|d" >&2
  exit 1
fi
cp -r "$src/android/." "$root/app/android/app/src/main/res/"
cp "$src/linux/funzy.png" "$root/app/linux/runner/funzy.png"
echo "App icon is now concept '$id'. Rebuild to see it."
