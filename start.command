#!/bin/bash
# 双击启动 The tipping point（macOS）。
#
# 在 Finder 中双击本文件：“终端”会打开并运行它，浏览器随后自动打开页面。
# 关闭终端窗口或按 Ctrl+C 即停止服务器。
#
# 在终端中运行时还可附加参数：
#   ./start.command preview   生产构建后本地预览
#   ./start.command test      单元测试 + 类型检查
#   ./start.command check     单元测试 + 生产构建 + Chrome 浏览器验收
# PORT 可改端口（开发默认 5173，预览/验收默认 4173），NO_OPEN=1 不打开浏览器。

cd "$(dirname "$0")" || exit 1
mode="${1:-dev}"
preview_pid=""

say() { printf '\033[1m%s\033[0m\n' "$*"; }

# 出错时停住窗口，避免双击后终端一闪而过、看不到原因。
# 关窗（129）、Ctrl+C（130）和 SIGTERM（143）属于正常停止，不暂停。
on_exit() {
  local status=$?
  [[ -n "$preview_pid" ]] && kill "$preview_pid" 2>/dev/null
  if (( status != 0 && status != 129 && status != 130 && status != 143 )) && [[ -t 0 ]]; then
    echo
    read -n 1 -s -r -p "运行失败（退出码 ${status}）。按任意键关闭窗口……"
    echo
  fi
}
trap on_exit EXIT
trap 'exit 130' INT

fail() { printf '\n%s\n' "$*" >&2; exit 1; }

# --- Node.js -----------------------------------------------------------------
# 双击启动时不一定带上用户的 shell 配置，所以补上 Homebrew 路径并尝试加载 nvm / fnm。
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
wanted="$(tr -d '[:space:]' < .nvmrc)"
if [[ "$(node -v 2>/dev/null)" != "v${wanted}" ]]; then
  nvm_sh="${NVM_DIR:-$HOME/.nvm}/nvm.sh"
  if [[ -s "$nvm_sh" ]]; then
    # nvm 与 set -e 不兼容，因此这一段在 set -e 之前执行。
    . "$nvm_sh"
    nvm use "${wanted}" >/dev/null 2>&1 || nvm install "${wanted}"
  elif command -v fnm >/dev/null; then
    eval "$(fnm env)"
    fnm use --install-if-missing "${wanted}"
  fi
fi
command -v node >/dev/null ||
  fail "没有找到 Node.js。请先安装 Node ${wanted}（https://nodejs.org 或 nvm install ${wanted}），再双击本文件。"
major="$(node -p 'process.versions.node.split(".")[0]')"
(( major >= 22 )) ||
  fail "当前 Node $(node -v) 版本过低。本项目需要 Node ${wanted}（见 .nvmrc）。"
[[ "$(node -v)" == "v${wanted}" ]] || say "使用 Node $(node -v)；.nvmrc 指定的是 ${wanted}。"

set -eo pipefail

# --- 依赖 ----------------------------------------------------------------------
# node_modules 缺失或落后于 package-lock.json 时重新安装。
if [[ ! -f node_modules/.package-lock.json || package-lock.json -nt node_modules/.package-lock.json ]]; then
  say "正在安装依赖（首次运行需要一两分钟）……"
  npm ci
fi

open_flag=()
[[ -n "$NO_OPEN" ]] || open_flag=(--open)

case "${mode}" in
  dev)
    say "正在启动 The tipping point。关闭此窗口或按 Ctrl+C 停止。"
    npx vite --host 127.0.0.1 --port "${PORT:-5173}" "${open_flag[@]}"
    ;;
  preview)
    npm run build
    npx vite preview --host 127.0.0.1 --port "${PORT:-4173}" --strictPort "${open_flag[@]}"
    ;;
  test)
    npm test
    npm run typecheck
    ;;
  check)
    port="${PORT:-4173}"
    npm test
    npm run build
    npx vite preview --host 127.0.0.1 --port "$port" --strictPort &
    preview_pid=$!
    for _ in $(seq 50); do
      curl -fs "http://127.0.0.1:$port/" >/dev/null && break
      sleep 0.2
    done
    if [[ -z "$CHROME_PATH" && -d "/Applications/Google Chrome.app" ]]; then
      export CHROME_PATH="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    fi
    PREVIEW_URL="http://127.0.0.1:$port/" npm run test:browser
    ;;
  *)
    fail "未知参数 '${mode}'。可用：preview、test、check，或不带参数启动开发服务器。"
    ;;
esac
