#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$SCRIPT_DIR/build"
WORK_DIR="$SCRIPT_DIR/workspace"
CORPUS_DIR="$SCRIPT_DIR/corpus"
CRASH_DIR="$SCRIPT_DIR/crashes"
LOG_FILE="$SCRIPT_DIR/hfuzz_run.log"
TARGET="$BUILD_DIR/elf_reader_hfuzz"
WRAPPER="$BUILD_DIR/run_quiet.sh"

RUN_TIME="${FUZZ_TIME:-28800}"

mkdir -p "$BUILD_DIR" "$WORK_DIR" "$CORPUS_DIR" "$CRASH_DIR"

echo "[*] Compiling ELF reader with hfuzz-clang++ and ASan..."
hfuzz-clang++ -std=c++17 -O1 -g -fsanitize=address -fno-omit-frame-pointer \
    -I"$PROJECT_ROOT/include" \
    "$PROJECT_ROOT/src"/*.cpp \
    -o "$TARGET"

cat <<EOF > "$WRAPPER"
#!/usr/bin/env bash
exec "$TARGET" "\$1" > /dev/null
EOF
chmod +x "$WRAPPER"

export ASAN_OPTIONS="detect_leaks=0:abort_on_error=1:symbolize=1"

echo "[*] Starting Honggfuzz campaign for ${RUN_TIME} seconds..."
honggfuzz \
    -i "$CORPUS_DIR" \
    -o "$WORK_DIR" \
    -W "$WORK_DIR" \
    --crashdir "$CRASH_DIR" \
    --run_time "$RUN_TIME" \
    --logfile "$LOG_FILE" \
    -- "$WRAPPER" ___FILE___
    
# Copy Honggfuzz's auto-generated summary report out of workspace if created
if [ -f "$WORK_DIR/HONGGFUZZ.REPORT.TXT" ]; then
    cp "$WORK_DIR/HONGGFUZZ.REPORT.TXT" "$SCRIPT_DIR/HONGGFUZZ.REPORT.TXT"
fi

echo "[+] Fuzzing campaign complete!"