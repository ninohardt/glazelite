#!/bin/bash
# On Linux: R CMD check --as-cran of the source package, then a build with
# AddressSanitizer and UndefinedBehaviorSanitizer that runs every test
# script, the TOML and YAML conformance suites (when their paths are given),
# and the parity scripts under gctorture; then valgrind on the test scripts
# when valgrind is installed.
#
#   tools/sanitizers.sh [work directory]
#
# Run from the package root, with g++ and R on the PATH. The work directory
# (default: a new temporary one) receives the tarball, the check, the two
# libraries and one output file per run, in out/. Set TOML_TEST_DIR to a
# checkout of https://github.com/toml-lang/toml-test and YAML_TEST_DIR to
# the data branch of https://github.com/yaml/yaml-test-suite to include them.
#
# Every line "<name>: exit 0 ...; sanitizer reports: 0" is a pass.
set -u
ROOT=$(pwd)
[ -f "$ROOT/DESCRIPTION" ] && [ -d "$ROOT/tools" ] || { echo "run from the package root"; exit 1; }
W=${1:-$(mktemp -d)}
mkdir -p "$W/src" "$W/chk" "$W/libasan" "$W/libplain" "$W/out"
echo "work directory: $W"
export GLAZELITE_REQUIRE_BACKEND=true

cd "$W/chk"
R CMD build "$ROOT" 2>&1 | tail -1
TARBALL=$(ls glazelite_*.tar.gz | tail -1)
tar -xzf "$TARBALL" -C "$W/src"
( time R CMD check --as-cran "$TARBALL" > check.out 2>&1 ) 2>&1 | grep real
grep -E '^\* using R|NOTE|WARNING|ERROR|^Status|Running|checking tests' check.out | cut -c1-170

echo "== sanitizer build"
cat > "$W/Makevars.san" <<'MK'
CXX23 = g++ -fsanitize=address,undefined -fno-omit-frame-pointer
CXX = g++ -fsanitize=address,undefined -fno-omit-frame-pointer
CC = gcc -fsanitize=address,undefined -fno-omit-frame-pointer
CXX23FLAGS = -O1 -g
CFLAGS = -O1 -g
MK
R_MAKEVARS_USER="$W/Makevars.san" R CMD INSTALL --no-test-load --library="$W/libasan" \
  "$TARBALL" > "$W/out/install_san.out" 2>&1
tail -1 "$W/out/install_san.out"

run() {
  local name=$1; shift
  local t0=$SECONDS
  LD_PRELOAD="$(gcc -print-file-name=libasan.so):$(g++ -print-file-name=libstdc++.so.6)" \
  ASAN_OPTIONS=detect_leaks=0:halt_on_error=1:abort_on_error=0:detect_stack_use_after_return=0:quarantine_size_mb=24:malloc_context_size=12 \
  UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=0 R_LIBS="$W/libasan" "$@" > "$W/out/san_$name.out" 2>&1
  local rc=$?
  echo "$name: exit $rc in $((SECONDS - t0)) s; sanitizer reports: $(grep -c -E 'runtime error|AddressSanitizer|SUMMARY' "$W/out/san_$name.out")"
  [ $rc -ne 0 ] && tail -8 "$W/out/san_$name.out" | cut -c1-220
}
cd "$W/src/glazelite/tests"
for f in *.R; do run "${f%.R}" Rscript "$f" & done
[ -n "${YAML_TEST_DIR:-}" ] && run yamlsuite Rscript "$ROOT/tools/yaml-test.R" "$YAML_TEST_DIR" &
[ -n "${TOML_TEST_DIR:-}" ] && run tomlsuite Rscript "$ROOT/tools/toml-test.R" "$TOML_TEST_DIR" &
wait

echo "== sanitizer build under gctorture"
# The parity scripts have a gctorture part; robustness.R, toml.R and yaml.R
# have one too, slower.
for f in parity-*.R; do GLAZELITE_TEST_GCTORTURE=1 run "gct_${f%.R}" Rscript "$f" & done
wait

if command -v valgrind > /dev/null; then
  echo "== valgrind (ordinary build)"
  R CMD INSTALL --library="$W/libplain" "$W/chk/$TARBALL" > "$W/out/install_plain.out" 2>&1
  tail -1 "$W/out/install_plain.out"
  for f in *.R; do
    [ "$f" = robustness.R ] && continue  # too slow under valgrind
    R_LIBS="$W/libplain" R -d "valgrind --error-exitcode=0 --track-origins=no" --vanilla -f "$f" \
      > "$W/out/vg_${f%.R}.out" 2>&1
    echo "valgrind ${f%.R}: $(grep -E 'ERROR SUMMARY' "$W/out/vg_${f%.R}.out" | tail -1 | sed 's/==[0-9]*==//')"
  done
else
  echo "valgrind is not installed; skipped"
fi
echo "done; outputs in $W/out"
