#!/bin/bash
# Xcode checks only. No device install, automatic provisioning or simulator reset.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
case "${1:-all}" in
  all) families=(iPhone iPad) ;;
  builds) families=() ;;
  iPhone|iPad) families=("$1") ;;
  *) echo "Usage: bash Tools/check-ios.sh [all|builds|iPhone|iPad]" >&2; exit 2 ;;
esac
mkdir -p "$HOME/NAUS-Checks"
report=$(mktemp -d "$HOME/NAUS-Checks/$(date +%Y%m%d-%H%M%S)-XXXXXX")
summary() { printf '%s\n' "$*" | tee -a "$report/summary.txt"; }
summary "検証結果  $report"
if ! command -v xcodebuild >/dev/null || ! xcodebuild -version >"$report/xcode.log" 2>&1; then
  summary '未実行  Mac で Xcode を一度起動し、Settings → Locations で Command Line Tools を選択してください。'
  exit 1
fi

failed=0
run_check() {
  local name=$1 scheme=$2 destination=$3
  shift 3
  summary "実行  $name"
  if xcodebuild -project NAUS.xcodeproj -scheme "$scheme" -configuration Debug \
      -destination "$destination" -resultBundlePath "$report/$name.xcresult" \
      "$@" >"$report/$name.log" 2>&1 && [[ -d "$report/$name.xcresult" ]]; then
    summary "合格  $name"
    grep -E 'Executed [0-9]+ tests?, with' "$report/$name.log" | tail -n 3 || true
  else
    failed=1
    summary "失敗  $name  詳細は $name.log"
    grep -m 12 -E 'error:|failed \(|Failing tests:' "$report/$name.log" >&2 || true
    tail -n 12 "$report/$name.log" >&2
  fi
}

# Compile for physical devices without signing. NAUS also embeds the App Clip.
if [[ "${1:-all}" == all || "${1:-all}" == builds ]]; then
  for scheme in NAUSLocal NAUSClip NAUS; do
    run_check "$scheme-unsigned" "$scheme" 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
  done
  for scheme in NAUSLocal NAUSClip; do
    run_check "$scheme-simulator" "$scheme" 'generic/platform=iOS Simulator' build
  done
fi
if [[ "${1:-all}" == builds ]]; then
  exit "$failed"
fi

# Pin the two test runs to actual simulator IDs, even if their names were edited.
if ! command -v python3 >/dev/null || ! python3 - >"$report/destinations.txt" 2>"$report/simctl.log" <<'PY'
import json, re, subprocess
found = {"iPhone": [], "iPad": []}
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))["devices"]
for runtime, models in devices.items():
    version = re.search(r"\.iOS-(\d+(?:-\d+)*)$", runtime)
    if not version:
        continue
    os_version = tuple(map(int, version[1].split("-")))
    if os_version[0] < 17:
        continue
    for model in models:
        kind = model.get("deviceTypeIdentifier", "").split(".")[-1] or model["name"]
        for family in found:
            if kind.startswith(family) and model.get("isAvailable", True):
                found[family].append((os_version, model.get("state") == "Booted", model["udid"]))
for family, choices in found.items():
    print(family, max(choices)[-1] if choices else "")
PY
then
  summary '未実行  Simulator 検証には Python 3 と Xcode の iOS Simulator が必要です。'
  exit 1
fi
for family in "${families[@]}"; do
  udid=$(awk -v family="$family" '$1 == family {print $2}' "$report/destinations.txt")
  if [[ -z "$udid" ]]; then
    summary "未実行  $family の iOS 17 以降の Simulator を Xcode で追加してください。"
    failed=1
    continue
  fi
  summary "$family  $udid"
  run_check "$family" NAUS "platform=iOS Simulator,id=$udid" -parallel-testing-enabled NO test
  result="$report/$family.xcresult"
  if [[ -d "$result" ]]; then
    if ! xcrun xcresulttool export attachments --path "$result" \
        --output-path "$report/$family-attachments" >"$report/$family-export.log" 2>&1; then
      summary "添付の書き出しを省略  Xcode で $family.xcresult を開いて確認してください。"
    fi
  fi
done

if [[ "$failed" == 0 ]]; then
  summary '完了  指定した検証に合格しました。実機での動作確認は別途必要です。'
else
  summary '要確認  失敗または未実行の項目があります。'
fi
summary "検証結果  $report"
exit "$failed"
