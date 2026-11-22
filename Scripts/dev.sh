#!/bin/bash
# BOKKI Filter 개발 보조: 외장 볼륨 규칙·빌드 잠금·시뮬레이터 고정을 한 번에 지킨다.
#
#   Scripts/dev.sh generate            xcodegen generate
#   Scripts/dev.sh unit [-only-testing:BOKKIFilterTests/이름 ...]   단위 테스트(기본 전체)
#   Scripts/dev.sh ui   [-only-testing:BOKKIFilterUITests/이름 ...] UI 테스트(기본 전체)
#   Scripts/dev.sh clean               외장 볼륨의 DerivedData·tmp 내용 삭제(한 단계 아래 전체 경로로)
#
# 결과 요약(통과/실패/건너뜀)을 마지막에 출력하고, 전체 로그는 $WORK/tmp/<종류>-last.txt에 둔다.
set -u
cd "$(dirname "$0")/.."

WORK=/Volumes/BOKKIFilterWork
SIM=${BOKKI_SIM:-DCAAAB62-0561-446E-AF6D-1BD0F5D8DC22}   # BOKKI-Filter-Test (iPhone 18 Pro, iOS 27.0). 다른 시뮬레이터는 쓰지 않는다.
LOCK=/tmp/bokki-filter-build.lock

need_volume() {
  if [ ! -d "$WORK" ]; then
    echo "외장 볼륨이 없습니다. 마운트: hdiutil attach \"/Volumes/외장형HDD/BOKKIFilterWork3.sparsebundle\"" >&2
    exit 2
  fi
  mkdir -p "$WORK/tmp"
}

run_tests() {
  local kind="$1" target="$2"; shift 2
  local only=("$@")
  [ ${#only[@]} -eq 0 ] && only=("-only-testing:$target")
  need_volume
  until mkdir "$LOCK" 2>/dev/null; do sleep 20; done
  trap 'rmdir "$LOCK"' EXIT
  local log="$WORK/tmp/$kind-last.txt"
  TMPDIR="$WORK/tmp/" xcodebuild test -project BOKKIFilter.xcodeproj -scheme BOKKIFilter \
    -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath "$WORK/DerivedData" \
    "${only[@]}" > "$log" 2>&1
  local status=$?
  grep -E "error:|✘|Test run with|Executed [0-9]+ tests|TEST (SUCCEEDED|FAILED)|skipped" "$log" | tail -30
  echo "log: $log (exit $status)"
  exit $status
}

case "${1:-}" in
  generate) xcodegen generate ;;
  unit) shift; run_tests unit BOKKIFilterTests "$@" ;;
  ui)   shift; run_tests ui BOKKIFilterUITests "$@" ;;
  clean)
    need_volume
    # 볼륨 최상위 폴더째 rm -rf 하면 안전 검사에 막힌다. 한 단계 아래를 전체 경로로 지운다.
    for d in DerivedData DerivedData-device DerivedData-release; do
      [ -d "$WORK/$d" ] || continue
      for c in Build CompilationCache.noindex Index.noindex Logs ModuleCache.noindex \
               SDKExplicitPrecompiledModules SDKStatCaches.noindex SourcePackages TestResults; do
        [ -e "$WORK/$d/$c" ] && rm -rf "$WORK/$d/$c"
      done
    done
    for e in "$WORK"/tmp/*; do
      case "$e" in *.lock) continue ;; esac   # 다른 프로젝트의 SwiftPM 잠금 파일은 남긴다
      [ -e "$e" ] && rm -rf "$e"
    done
    du -sh "$WORK" ;;
  *) sed -n '2,9p' "$0"; exit 1 ;;
esac
