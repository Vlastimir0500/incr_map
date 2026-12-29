#!/usr/bin/env bash
# base: unchanged upstream; before: plus the new tests; after: plus the fix
set -u
unset CLICOLOR_FORCE
M=main; V=main/.validation
echo "== toolchain"; ocamlfind ocamlopt -version; opam list --short --columns=name,version | grep -E "^(base|core|bignum|hardcaml|zarith|ppx_expect)" || true
echo "== files changed from upstream 8abacaa17592c0a7224abbd6bfce3bc1d0ef3125 outside .github and .validation (must be empty)"
if git -C $M diff --stat 8abacaa17592c0a7224abbd6bfce3bc1d0ef3125 HEAD -- . ':!.github' ':!.validation' | grep .; then exit 9; fi
printf '(lang dune 3.17)\n(env (_ (flags (:standard -w -a))))\n' > dune-workspace
# A test module refers to Incr_map_collate_test, which public dune rejects as a cycle if the library has the same name.
sed -i 's/(name incr_map_collate_test)/(name incr_map_collate_all_tests)/' main/collate/test/dune
# The public dune files omit (inline_tests), so without this the tests would not run at all.
python3 - <<'P'
import re
for d in "collate/test collate_shared/test collate_protocol/test".split():
    p=f"main/{d}/dune"; s=open(p).read()
    if "inline_tests" not in s: open(p,"w").write(re.sub(r"(\(name [a-z_0-9]+\))",r"\1\n (inline_tests)",s,count=1))
P
DIRECT=
stage() {
  if [ -n "$DIRECT" ]; then direct $1; return; fi
  timeout 1500 dune build --root . --display quiet --diff-command "diff -u" @main/collate/test/runtest @main/collate_shared/test/runtest @main/collate_protocol/test/runtest > $1.raw 2>&1; local rc=$?
  sed -E 's/\x1b\[[0-9;]*m//g; s#/[0-9a-f]{32}/#/HASH/#g; s/20[0-9-]{8} [0-9:.]+ [+]0000/TIME/' $1.raw > $1.log
  echo "== stage $1: dune exit $rc; files with differences or errors:"; grep -oE '^File "[^"]+"' $1.log | sort -u | tee $1.files.log
}
# With this older ppx_expect the runner cannot find the sources through dune, so it is run directly
# in the test directory. It writes a [*.corrected] file for every test file; only those that differ count.
direct() {
  local rc; dune build --root . --display quiet ./main/test/.$DIRECT.inline-tests/inline-test-runner.exe > $1.raw 2>&1; rc=$?
  rm -f main/test/*.corrected
  if [ $rc = 0 ]; then
    (cd main/test && timeout 1500 ../../_build/default/main/test/.$DIRECT.inline-tests/inline-test-runner.exe inline-test-runner $DIRECT -source-tree-root . -diff-cmd -) >> $1.raw 2>&1; rc=$?
    for c in main/test/*.corrected; do [ -e "$c" ] || continue; cmp -s "${c%.corrected}" "$c" && continue; printf 'File "%s", line 1:\n' "${c%.corrected}"; diff -u "${c%.corrected}" "$c"; done >> $1.raw
  fi
  sed -E 's/\[[0-9;]*m//g; s/20[0-9-]{8} [0-9:.]+ [+]0000/TIME/' $1.raw > $1.log
  echo "== stage $1 (runner called directly): exit $rc; files with differences or errors:"; grep -oE '^File "[^"]+"' $1.log | sort -u | tee $1.files.log
}
stage base; sed -n 1,60p base.log
cp -r $V/tests/. .
stage before
true
cp -r $V/fix/. main/
echo "== fix"; git -C $M diff --stat -- $(cd $V/fix && find . -type f | sed 's#^./##')
stage after
true
echo "== output of the new tests on UNCHANGED code"; grep -A70 -E 'test_fold_finalize' before.log | sed -n 1,400p
echo "== output of the new tests WITH THE FIX"; grep -A70 -E 'test_fold_finalize' after.log | sed -n 1,120p
echo "== files with differences only after the fix (must be empty)"; comm -13 base.files.log after.files.log | tee new.log
echo "== base log against after log"; diff base.log after.log | sed -n 1,60p
grep -q . base.files.log && echo "note: differences already present on unchanged upstream"
test ! -s new.log || { echo RESULT-REGRESSION; exit 1; }
grep -qE 'test_fold_finalize' before.files.log || { echo "RESULT-NEW-TESTS-DID-NOT-FAIL"; exit 2; }
echo RESULT-OK
