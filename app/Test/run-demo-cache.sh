#!/bin/bash
# 编译并用真实 HKU GenAI 接口生成演示用 LLM 缓存（开发期工具）
set -euo pipefail
cd "$(dirname "$0")/.."

SDK=$(xcrun --show-sdk-path)
mkdir -p .cache build

echo "▸ 编译 DemoCache 生成器…"
xcrun swiftc -O -module-cache-path .cache -parse-as-library -sdk "$SDK" \
  -target arm64-apple-macos13.0 \
  Sources/Core/*.swift Test/DemoCache/Generate.swift \
  -framework Security -o build/democache

echo "▸ 运行…"
./build/democache "$@"
