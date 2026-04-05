#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_FILE="${SCRIPT_DIR}/threaded_server.cpp"
OUTPUT_FILE="${SCRIPT_DIR}/threaded_server"

if [[ ! -f "${SOURCE_FILE}" ]]; then
  echo "Source file not found: ${SOURCE_FILE}" >&2
  exit 1
fi

if [[ $# -ge 1 ]]; then
  OUTPUT_FILE="$1"
fi

if command -v clang++ >/dev/null 2>&1; then
  CXX_BIN="clang++"
elif command -v g++ >/dev/null 2>&1; then
  CXX_BIN="g++"
else
  echo "No C++ compiler found. Please install clang++ or g++." >&2
  exit 1
fi

mkdir -p "$(dirname "${OUTPUT_FILE}")"

echo "Using compiler: ${CXX_BIN}"
echo "Building: ${SOURCE_FILE}"
echo "Output: ${OUTPUT_FILE}"

"${CXX_BIN}" \
  -std=c++17 \
  -O2 \
  -Wall \
  -Wextra \
  -pedantic \
  -pthread \
  "${SOURCE_FILE}" \
  -o "${OUTPUT_FILE}"

echo "Build completed."
