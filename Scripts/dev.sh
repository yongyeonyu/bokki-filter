#!/bin/bash
# BOKKI Filter 개발 보조: 외장 볼륨 규칙·빌드 잠금·시뮬레이터 고정을 한 번에 지킨다.
#
#   Scripts/dev.sh generate            xcodegen generate
#   Scripts/dev.sh unit [-only-testing:BOKKIFilterTests/이름 ...]   단위 테스트(기본 전체)
#   Scripts/dev.sh ui   [-only-testing:BOKKIFilterUITests/이름 ...] UI 테스트(기본 전체)
#   Scripts/dev.sh clean               외장 볼륨의 재생성 가능한 빌드 산출물 정리(시험 기록 보존)
#
# 결과 요약(통과/실패/건너뜀)을 마지막에 출력하고, 전체 로그는 $WORK/tmp/<종류>-last.txt에 둔다.
set -u
cd "$(dirname "$0")/.."

WORK=/Volumes/BOKKIFilterWork
SIM=${BOKKI_SIM:-E5284FAB-C400-4484-9D02-BCE1794633F4}   # BOKKI-Filter-Test (iPhone 18 Pro, iOS 27.0). 다른 시뮬레이터는 쓰지 않는다.
LOCK=/tmp/bokki-filter-build.lock

need_volume() {
  if ! mount | grep -Fq " on $WORK (" || [ -L "$WORK/tmp" ]; then
    echo "외장 볼륨이 없습니다. 마운트: hdiutil attach \"/Volumes/외장형HDD/BOKKIFilterWork3.sparsebundle\"" >&2
    exit 2
  fi
  mkdir -p "$WORK/tmp" || exit 2
  export TMPDIR="$WORK/tmp/"
}

acquire_build_lock() {
  until mkdir "$LOCK" 2>/dev/null; do sleep 20; done
  trap 'rmdir "$LOCK"' EXIT
  need_volume
}

run_tests() {
  local kind="$1" target="$2"; shift 2
  local only=("$@")
  [ ${#only[@]} -eq 0 ] && only=("-only-testing:$target")
  need_volume
  acquire_build_lock
  local log="$WORK/tmp/$kind-last.txt"
  if [ "$kind" = ui ]; then
    # Wait for SpringBoard before XCTest starts its application launch timeout.
    xcrun simctl bootstatus "$SIM" -b || exit 1
    only=(-parallel-testing-enabled NO "${only[@]}")
  fi
  TMPDIR="$WORK/tmp/" xcodebuild test -project BOKKIFilter.xcodeproj -scheme BOKKIFilter \
    -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath "$WORK/DerivedData" \
    "${only[@]}" > "$log" 2>&1
  local status=$?
  grep -E "error:|✘|Test run with|Executed [0-9]+ tests|TEST (SUCCEEDED|FAILED)|skipped" "$log" | tail -30
  echo "log: $log (exit $status)"
  exit $status
}

case "${1:-}" in
  generate) need_volume; acquire_build_lock; xcodegen generate ;;
  unit) shift; run_tests unit BOKKIFilterTests "$@" ;;
  ui)   shift; run_tests ui BOKKIFilterUITests "$@" ;;
  clean)
    if [ "$#" -gt 2 ] || { [ "$#" -eq 2 ] && [ "$2" != "--scratch-only" ]; }; then
      echo "Usage: Scripts/dev.sh clean [--scratch-only]" >&2
      exit 2
    fi
    need_volume
    if ! mkdir "$LOCK" 2>/dev/null; then
      echo "Filter 빌드 잠금 사용 중. 정리를 건너뜁니다." >&2
      exit 2
    fi
    trap 'rmdir "$LOCK"' EXIT
    # 볼륨 최상위 폴더째 rm -rf 하면 안전 검사에 막힌다. 한 단계 아래를 전체 경로로 지운다.
    for d in DerivedData DerivedData-device DerivedData-release; do
      [ "${2:-}" = "--scratch-only" ] && break
      [ -d "$WORK/$d" ] && [ ! -L "$WORK/$d" ] || continue
      for c in Build CompilationCache.noindex Index.noindex ModuleCache.noindex \
               SDKExplicitPrecompiledModules SDKStatCaches.noindex SourcePackages; do
        [ -e "$WORK/$d/$c" ] && rm -rf "$WORK/$d/$c"
      done
    done
    # Test evidence, shared scratch files and SwiftPM locks are not disposable build products.
    for e in "$WORK"/tmp/filter-build.*; do
      [ -d "$e" ] && [ ! -L "$e" ] && rm -rf "$e"
    done
    du -sh "$WORK"/DerivedData* "$WORK/tmp" ;;
  *) sed -n '2,9p' "$0"; exit 1 ;;
esac
