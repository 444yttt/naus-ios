#!/bin/bash
# Run from Finder or Terminal. Keep the result visible when opened from Finder.
cd "$(dirname "$0")" || exit 1
/bin/bash Tools/check-ios.sh
status=$?
if [[ -t 0 ]]; then
  read -r -p "Return キーで終了します。" _
fi
exit "$status"
