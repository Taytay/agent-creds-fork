#!/bin/bash
# Build the one-shot-token LD_PRELOAD library
# Adapted from GitHub Agentic Workflow Firewall (MIT License)
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCE_FILE="${SCRIPT_DIR}/one-shot-token.c"
OUTPUT_FILE="${1:-${SCRIPT_DIR}/one-shot-token.so}"

echo "[build] Compiling one-shot-token..."

# Compile as a shared library with hardened build flags:
# -shared: create a shared library
# -fPIC: position-independent code (required for shared libs)
# -fvisibility=hidden: hide all symbols by default (only getenv/secure_getenv exported)
# -ldl: link with libdl for dlsym
# -lpthread: link with pthread for mutex
# -O2: optimize for performance
# -Wall -Wextra: enable warnings
# -s: strip symbol table and relocation info at link time
gcc -shared -fPIC \
    -fvisibility=hidden \
    -O2 -Wall -Wextra -s \
    -o "${OUTPUT_FILE}" \
    "${SOURCE_FILE}" \
    -ldl -lpthread

# Remove remaining unneeded symbols (debug sections, build metadata)
if command -v strip >/dev/null 2>&1; then
    strip --strip-unneeded "${OUTPUT_FILE}" 2>/dev/null || true
fi

echo "[build] Built: ${OUTPUT_FILE}"

# Verify it's a valid shared library
if file "${OUTPUT_FILE}" | grep -qE "shared object|dynamically linked"; then
    echo "[build] Verified: valid shared library"
else
    echo "[build] ERROR: Output is not a valid shared library"
    exit 1
fi
