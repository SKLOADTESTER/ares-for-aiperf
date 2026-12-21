#!/usr/bin/env bash
# 오프라인 번들의 mlflow / 제어판 서버를 정지시킨다: ./stop.sh
# start.sh 터미널에서 Ctrl+C를 누르지 않고 창을 닫았거나 백그라운드로 돌린 경우 남은 프로세스를 정리한다.
# 이 번들 폴더의 python / node로 실행된 프로세스만 찾는다. 이미 꺼져 있어도 다시 실행해도 된다.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PY="$ROOT/runtime/bin/python3"
NODE="$ROOT/node/bin/node"

pids=()
for p in /proc/[0-9]*; do
  pid="${p#/proc/}"
  [ "$pid" = "$$" ] && continue
  exe="$(readlink "$p/exe" 2>/dev/null || true)"
  cmd="$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null || true)"
  case "$exe" in
    "$ROOT"/runtime/bin/python3*|"$ROOT"/node/bin/node) pids+=("$pid") ;;
    *) case "$cmd" in "$PY "*|"$NODE "*) pids+=("$pid") ;; esac ;;
  esac
done

if [ "${#pids[@]}" -eq 0 ]; then
  echo "실행 중인 mlflow / 제어판 프로세스를 찾지 못했습니다 (이미 꺼져 있음)."
  exit 0
fi
echo "정지: PID ${pids[*]}"
kill -TERM "${pids[@]}" 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  alive=()
  for pid in "${pids[@]}"; do kill -0 "$pid" 2>/dev/null && alive+=("$pid"); done
  [ "${#alive[@]}" -eq 0 ] && { echo "완료."; exit 0; }
  sleep 0.5
done
echo "응답 없는 프로세스 강제 종료: ${alive[*]}"
kill -KILL "${alive[@]}" 2>/dev/null || true
echo "완료."
