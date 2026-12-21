#!/usr/bin/env bash
# 인터넷이 되는 Linux(x86_64, glibc 2.28 이상) 머신에서 실행 -> ares-offline-bundle-linux-x64-v<버전>.tar.gz 생성
# 사용법: bash build-linux.sh                 (출력: offline-bundle/dist, 아카이브는 offline-bundle/)
#         OUT_DIR=/tmp/ares/dist bash build-linux.sh   (다른 폴더에 빌드, 아카이브는 OUT_DIR의 상위 폴더)
# 출력 폴더는 빌드 시작 때 지워진다 - 실제로 쓰고 있는 dist가 있으면 OUT_DIR로 다른 폴더를 지정한다.
# Docker가 있으면 어느 OS에서든 컨테이너 안에서 빌드할 수 있다(README의 "Linux 번들 빌드" 참고).
set -euo pipefail

PYTHON_STANDALONE_TAG="20240814"
PYTHON_VERSION="3.11.9"
NODE_VERSION="20.18.1"
# build-windows.ps1의 기본 목록과 같다.
TOKENIZERS=(
  "ibm-granite/granite-4.0-350m"
  "unsloth/Llama-3.2-3B-Instruct"
  "unsloth/Meta-Llama-3.1-8B-Instruct"
  "unsloth/llama-3-8b-Instruct"
  "Qwen/Qwen2.5-7B-Instruct"
  "Qwen/Qwen3-8B"
  "mistralai/Mistral-7B-Instruct-v0.3"
  "unsloth/gemma-2-9b-it"
  "unsloth/gemma-3-4b-it"
  "microsoft/Phi-3-mini-4k-instruct"
  "microsoft/phi-4"
  "deepseek-ai/DeepSeek-R1-Distill-Qwen-7B"
  "unsloth/codellama-7b"
  "Xenova/gpt-4o"
)

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"   # offline-bundle/
REPO_ROOT="$(cd "$ROOT/.." && pwd)"
DIST="${OUT_DIR:-$ROOT/dist}"
mkdir -p "$(dirname "$DIST")"
DIST="$(cd "$(dirname "$DIST")" && pwd)/$(basename "$DIST")"
ARCHIVE_DIR="$(dirname "$DIST")"
RUNTIME="$DIST/runtime"
HF_CACHE="$DIST/hf_cache"

for tool in curl tar xz find grep sed; do
  command -v "$tool" >/dev/null 2>&1 || { echo "필요한 도구가 없습니다: $tool" >&2; exit 1; }
done

# 버전 기준은 저장소 루트 VERSION 파일 하나다(build-windows.ps1과 같음).
APP_VERSION="$(tr -d '[:space:]' < "$REPO_ROOT/VERSION")"
[[ "$APP_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]] || { echo "VERSION 값이 SemVer 형식이 아닙니다: '$APP_VERSION'" >&2; exit 1; }
echo "  번들 버전: v$APP_VERSION / 출력: $DIST"

echo "[1/7] 번들 디렉토리 준비"
rm -rf "$DIST"
mkdir -p "$DIST" "$HF_CACHE"

echo "[2/7] 독립 실행형 Python $PYTHON_VERSION (python-build-standalone) 다운로드"
PY_URL="https://github.com/indygreg/python-build-standalone/releases/download/${PYTHON_STANDALONE_TAG}/cpython-${PYTHON_VERSION}+${PYTHON_STANDALONE_TAG}-x86_64-unknown-linux-gnu-install_only.tar.gz"
curl -fsSL "$PY_URL" -o "$DIST/python-standalone.tar.gz"
tar xzf "$DIST/python-standalone.tar.gz" -C "$DIST"
mv "$DIST/python" "$RUNTIME"
rm "$DIST/python-standalone.tar.gz"
PYBIN="$RUNTIME/bin/python3"

echo "[3/7] requirements-lock.txt 설치 (aiperf + mlflow 전체 의존성, 1GB+ 다운로드 - 시간 소요)"
"$PYBIN" -m pip install --upgrade pip --quiet --no-warn-script-location
"$PYBIN" -m pip install -r "$REPO_ROOT/control-panel/data/requirements-lock.txt" --no-warn-script-location

echo "[4/7] 토크나이저 캐시 사전 다운로드 (오프라인 실행 시 HuggingFace Hub 접근 불필요하게)"
# build-windows.ps1 [5/7]의 주석과 같은 이유로: cache_dir을 지정하지 않고(HF_HOME/hub 기본 경로를 써야 aiperf가 찾는다),
# 받은 뒤 trees/ 목록 캐시를 지운다(가중치 파일을 일부러 안 받은 캐시를 "불완전"으로 거부하지 않게).
export HF_HOME="$HF_CACHE"
for repo in "${TOKENIZERS[@]}"; do
  echo "  - $repo"
  "$PYBIN" - "$repo" <<'PYEOF'
import os, shutil, sys
from huggingface_hub import snapshot_download
path = snapshot_download(repo_id=sys.argv[1], allow_patterns=["*.json", "*.txt", "*.model"])
trees_dir = os.path.join(os.path.dirname(os.path.dirname(path)), "trees")
if os.path.isdir(trees_dir):
    shutil.rmtree(trees_dir)
PYEOF
done
unset HF_HOME

echo "[5/7] 휴대용 Node.js 다운로드 (control-panel 실행용, Node 설치 불필요)"
NODE_URL="https://nodejs.org/dist/v${NODE_VERSION}/node-v${NODE_VERSION}-linux-x64.tar.xz"
curl -fsSL "$NODE_URL" -o "$DIST/node.tar.xz"
tar xJf "$DIST/node.tar.xz" -C "$DIST"
mv "$DIST/node-v${NODE_VERSION}-linux-x64" "$DIST/node"
rm "$DIST/node.tar.xz"

echo "[6/7] control-panel / datasets 복사, 실행 스크립트 포함"
mkdir -p "$DIST/control-panel"
# node_modules(Windows용 바이너리가 들어 있을 수 있음)와 운영 상태 파일은 복사하지 않는다.
tar -C "$REPO_ROOT/control-panel" \
  --exclude=./node_modules \
  --exclude=./data/runtime-settings.json --exclude=./data/schedules.json \
  --exclude=./data/credentials.json --exclude=./data/access-token.txt \
  --exclude='./data/*.tmp' --exclude=./data/a2a-attachments --exclude=./artifacts \
  -cf - . | tar -C "$DIST/control-panel" -xf -
find "$DIST/control-panel/data/recorded-configs" -mindepth 1 ! -name .gitkeep -exec rm -rf {} + 2>/dev/null || true
# 실행 화면 대시보드(PTY)용 node-pty를 Linux용 사전 빌드 바이너리로 설치한다(번들 Node와 같은 ABI).
(cd "$DIST/control-panel" && PATH="$DIST/node/bin:$PATH" "$DIST/node/bin/npm" ci --omit=dev --no-audit --no-fund)
[ -d "$ROOT/datasets" ] && cp -r "$ROOT/datasets" "$DIST/datasets"
cp "$ROOT/scripts/start-linux.sh" "$DIST/start.sh"
cp "$ROOT/scripts/stop-linux.sh" "$DIST/stop.sh"
chmod +x "$DIST/start.sh" "$DIST/stop.sh"
cp "$REPO_ROOT/VERSION" "$DIST/VERSION"
for doc in CHANGELOG.md README.md LICENSE NOTICE; do
  [ -f "$REPO_ROOT/$doc" ] && cp "$REPO_ROOT/$doc" "$DIST/$doc"
done
GIT_COMMIT="$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)"
"$PYBIN" "$ROOT/scripts/bundle_info.py" "$DIST" "$APP_VERSION" "$NODE_VERSION" "$GIT_COMMIT" "linux-x64" "runtime/lib/python3.11/site-packages"

echo "[7/7] 스키마 검사 및 압축"
# 번들 aiperf CLI가 UI 옵션 스키마/requirements-lock과 맞는지 확인 - 어긋나면 배포본을 만들지 않는다.
"$DIST/node/bin/node" "$DIST/control-panel/tools/check-cli-schema.js" "$PYBIN"
TARBALL="$ARCHIVE_DIR/ares-offline-bundle-linux-x64-v$APP_VERSION.tar.gz"
rm -f "$TARBALL" "$TARBALL.sha256"
EXCLUDE_FILE="$ROOT/scripts/bundle-exclude.txt"
PATTERNS="$(grep -v '^[[:space:]]*#' "$EXCLUDE_FILE" | grep -v '^[[:space:]]*$')"
# 결과/로그/운영 설정/인증 정보는 bundle-exclude.txt로 걸러서 파일 목록을 만든 뒤 그 목록만 압축한다.
# 번들은 ares-<버전>/ 폴더 하나로 풀리게 한다(현재 폴더에 파일이 흩어지지 않게).
LIST="$(mktemp)"
(cd "$DIST" && find . \( -type f -o -type l \) | sed 's|^\./||' | grep -viE -f <(printf '%s\n' "$PATTERNS") || true) > "$LIST"
PREFIX="ares-$APP_VERSION"
# flags=r: 항목 이름에만 접두어를 붙인다. 기본값(rsh)은 심볼릭 링크의 대상 경로까지 바꿔서
# runtime/bin/python3 -> python3.11, hf_cache의 snapshots -> blobs 같은 링크가 전부 깨졌다.
tar czf "$TARBALL" -C "$DIST" --transform "flags=r;s|^|$PREFIX/|" -T "$LIST"
INCLUDED="$(wc -l < "$LIST")"
rm -f "$LIST"
# 링크 대상에 접두어가 들어갔으면(깨진 링크) 실패시킨다.
BROKEN="$(tar tvzf "$TARBALL" | grep ' -> ' | grep -F -- "-> $PREFIX/" || true)"
if [ -n "$BROKEN" ]; then
  rm -f "$TARBALL"
  echo "아카이브의 심볼릭 링크 대상이 잘못 바뀌었습니다:" >&2
  echo "$BROKEN" | head -5 >&2
  exit 1
fi
# 완성된 아카이브를 다시 검사해 민감 경로가 하나라도 있으면 지우고 실패시킨다.
BAD="$(tar tzf "$TARBALL" | sed "s|^$PREFIX/||" | grep -iE -f <(printf '%s\n' "$PATTERNS") || true)"
if [ -n "$BAD" ]; then
  rm -f "$TARBALL"
  echo "배포 아카이브에 민감 파일이 포함되어 삭제했습니다:" >&2
  echo "$BAD" >&2
  exit 1
fi
(cd "$ARCHIVE_DIR" && sha256sum "$(basename "$TARBALL")" > "$(basename "$TARBALL").sha256")
echo "  압축: 포함 $INCLUDED 개"
echo "완료: $TARBALL"
