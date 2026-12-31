#!/usr/bin/env bash
# =====================================================================
# Cloudflare Pages 构建脚本：在线下载 Godot 4.7 Linux headless + 导出模板，
# 导出 Web 版产物到 build/web/。
# CF Pages 构建命令只需填：bash tools/cf_build_web.sh
# 部署命令：npx wrangler pages deploy build/web --project-name godot-pid --branch main --commit-dirty=true
# =====================================================================
set -euo pipefail

GODOT_VER="4.7-stable"
BASE_URL="https://github.com/godotengine/godot/releases/download/${GODOT_VER}"
BIN_ZIP="Godot_v${GODOT_VER}_linux.x86_64.zip"
TPL_TPZ="Godot_v${GODOT_VER}_export_templates.tpz"

# 模板安装目录约定：版本号连字符转点（4.7-stable -> 4.7.stable）
TPL_DIR="${HOME}/.local/share/godot/export_templates/${GODOT_VER/-/.}"
BIN_DIR="/tmp/godot-bin"

echo "[cf-build] 1/3 下载编辑器与导出模板（约 1GB，首次较慢）"
curl -fsSL -o /tmp/tpl.tpz "${BASE_URL}/${TPL_TPZ}"
curl -fsSL -o /tmp/godot.zip "${BASE_URL}/${BIN_ZIP}"

echo "[cf-build] 2/3 安装模板与编辑器"
mkdir -p "${TPL_DIR}" "${BIN_DIR}" /tmp/tpl
unzip -oq /tmp/tpl.tpz -d /tmp/tpl
cp -r /tmp/tpl/templates/* "${TPL_DIR}"/
unzip -oq /tmp/godot.zip -d "${BIN_DIR}"
chmod +x "${BIN_DIR}/Godot_v${GODOT_VER}_linux.x86_64"

echo "[cf-build] 3/3 导入资源并导出 Web 版"
# ⚠️ Godot 导出器不会自动创建目标目录（报 "Target folder does not exist"），必须先 mkdir
mkdir -p build/web
GODOT="${BIN_DIR}/Godot_v${GODOT_VER}_linux.x86_64"
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . --export-release "Web" build/web/index.html

# ---------------------------------------------------------------------
# wasm 超出 Workers 静态资产单文件 25 MiB 硬限制（实测 38 MB）→ 走 R2：
# 1) gzip 预压缩（38 MB -> ~10 MB）
# 2) .assetsignore 排除原始 wasm（否则 wrangler deploy 校验阶段即失败）
# 3) 上传 gzip 包到 R2 桶（worker.js 运行时流式转发并带 Content-Encoding）
# ---------------------------------------------------------------------
echo "[cf-build] 4/4 压缩 wasm 并上传 R2"
gzip -9 -c build/web/index.wasm > build/web/index.wasm.gz
printf 'index.wasm\n' > build/web/.assetsignore
npx wrangler r2 object put "godot-pid-assets/index.wasm.gz" --file build/web/index.wasm.gz --remote
ls -lh build/web/

echo "[cf-build] 完成"
