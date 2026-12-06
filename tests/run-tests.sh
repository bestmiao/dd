#!/bin/bash
# Tests for install-dd.sh — safe: never performs a real DD.
# Uses DD_FAKE_EUID=0 to simulate root, and DD_UPSTREAM_URL=file://... to
# substitute a fake upstream script, so the full --yes path can be tested
# without touching the bootloader.
# Run: bash tests/run-tests.sh

SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$SCRIPT_DIR/install-dd.sh"
FAKE="$SCRIPT_DIR/tests/fake-reinstall.sh"
README="$SCRIPT_DIR/README.md"

PASS=0
FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; }

# run_case <name> <expect-exit: 0|nonzero> <expect-substring> <cmd...>
# stdin comes from $TEST_STDIN (default /dev/null)
run_case() {
    _name="$1"; _expect="$2"; _substr="$3"; shift 3
    _out=$("${@}" <"${TEST_STDIN:-/dev/null}" 2>&1)
    _rc=$?
    if [ "$_expect" = "0" ]; then
        [ "$_rc" = "0" ] || { bad "$_name (exit=$_rc, expected 0)"; echo "  out: $(printf '%s' "$_out" | tail -3)"; return; }
    else
        [ "$_rc" != "0" ] || { bad "$_name (exit=0, expected non-zero)"; return; }
    fi
    if [ -n "$_substr" ]; then
        if printf '%s' "$_out" | grep -qF -- "$_substr"; then
            ok "$_name"
        else
            bad "$_name (missing: $_substr)"
            echo "  out: $(printf '%s' "$_out" | tail -5)"
        fi
    else
        ok "$_name"
    fi
}

# run_pipe <name> <expect-exit> <expect-substring> <piped-input> <cmd...>
run_pipe() {
    _name="$1"; _expect="$2"; _substr="$3"; _input="$4"; shift 4
    _out=$(printf '%b' "$_input" | "${@}" 2>&1)
    _rc=$?
    if [ "$_expect" = "0" ]; then
        [ "$_rc" = "0" ] || { bad "$_name (exit=$_rc, expected 0)"; echo "  out: $(printf '%s' "$_out" | tail -3)"; return; }
    else
        [ "$_rc" != "0" ] || { bad "$_name (exit=0, expected non-zero)"; return; }
    fi
    if [ -n "$_substr" ]; then
        if printf '%s' "$_out" | grep -qF -- "$_substr"; then
            ok "$_name"
        else
            bad "$_name (missing: $_substr)"
            echo "  out: $(printf '%s' "$_out" | tail -5)"
        fi
    else
        ok "$_name"
    fi
}

echo "=== syntax ==="
if sh -n "$SCRIPT"; then ok "T00 sh -n passes"; else bad "T00 sh -n passes"; fi
if command -v bash >/dev/null 2>&1; then
    if bash -n "$SCRIPT"; then ok "T00b bash -n passes"; else bad "T00b bash -n passes"; fi
fi
if command -v shellcheck >/dev/null 2>&1; then
    if shellcheck -S warning "$SCRIPT" >/dev/null 2>&1; then ok "T00c shellcheck clean"; else bad "T00c shellcheck clean"; fi
else
    echo "SKIP: T00c shellcheck (not installed)"
fi

echo "=== help / root / args ==="
run_case "T01 --help exits 0" 0 "alpine" sh "$SCRIPT" --help
run_case "T02 non-root refused" nonzero "root" env DD_FAKE_EUID=1000 sh "$SCRIPT" debian 13
run_case "T03 invalid OS rejected" nonzero "不支持" env DD_FAKE_EUID=0 sh "$SCRIPT" windows
run_case "T04 invalid version rejected" nonzero "不支持" env DD_FAKE_EUID=0 sh "$SCRIPT" debian 99 --dry-run
run_case "T05 unknown flag rejected" nonzero "未知参数" env DD_FAKE_EUID=0 sh "$SCRIPT" --bogus
run_case "T06 extra positional rejected" nonzero "多余参数" env DD_FAKE_EUID=0 sh "$SCRIPT" debian 13 extra

echo "=== menu parsing (dry-run) ==="
run_pipe "T10 menu 1 + default -> alpine 3.25" 0 "alpine 3.25" "1\n\n" env DD_FAKE_EUID=0 sh "$SCRIPT" --dry-run
run_pipe "T11 menu invalid then 2 -> debian 13" 0 "debian 13" "9\n2\n\n" env DD_FAKE_EUID=0 sh "$SCRIPT" --dry-run
run_pipe "T12 menu 2 + version 12 -> debian 12" 0 "debian 12" "2\n12\n" env DD_FAKE_EUID=0 sh "$SCRIPT" --dry-run
run_pipe "T13 menu 3 + version 22.04 -> ubuntu 22.04" 0 "ubuntu 22.04" "3\n22.04\n" env DD_FAKE_EUID=0 sh "$SCRIPT" --dry-run
run_pipe "T14 menu invalid version rejected" nonzero "不支持" "2\n99\n" env DD_FAKE_EUID=0 sh "$SCRIPT" --dry-run
run_pipe "T15 menu EOF aborts (no infinite loop)" nonzero "已取消" "" env DD_FAKE_EUID=0 sh "$SCRIPT" --dry-run

echo "=== CLI dry-run (URL reachability) ==="
run_case "T20 CLI debian 13" 0 "检查通过" env DD_FAKE_EUID=0 sh "$SCRIPT" debian 13 --dry-run
run_case "T21 CLI debian 12" 0 "检查通过" env DD_FAKE_EUID=0 sh "$SCRIPT" debian 12 --dry-run
run_case "T22 CLI ubuntu 24.04" 0 "检查通过" env DD_FAKE_EUID=0 sh "$SCRIPT" --os ubuntu --version 24.04 --dry-run
run_case "T23 CLI ubuntu 22.04" 0 "检查通过" env DD_FAKE_EUID=0 sh "$SCRIPT" ubuntu 22.04 --dry-run
run_case "T24 CLI alpine 3.25" 0 "检查通过" env DD_FAKE_EUID=0 sh "$SCRIPT" alpine 3.25 --dry-run
run_case "T25 CLI alpine 3.24" 0 "检查通过" env DD_FAKE_EUID=0 sh "$SCRIPT" alpine --version 3.24 --dry-run
run_case "T26 uppercase OS normalized" 0 "debian 13" env DD_FAKE_EUID=0 sh "$SCRIPT" Debian 13 --dry-run
run_case "T27 CLI ubuntu bad version" nonzero "不支持" env DD_FAKE_EUID=0 sh "$SCRIPT" ubuntu 99.99 --dry-run

echo "=== confirmation gate (must not reach download) ==="
run_pipe "T30 confirm 'no' aborts" nonzero "已取消" "no\n" env DD_FAKE_EUID=0 sh "$SCRIPT" debian 13
run_case "T31 confirm EOF aborts" nonzero "已取消" env DD_FAKE_EUID=0 sh "$SCRIPT" debian 13

echo "=== full path with fake upstream ==="
run_case "T40 --yes runs fake upstream" 0 "FAKE-UPSTREAM ARGS: debian 13" env DD_FAKE_EUID=0 DD_UPSTREAM_URL="file://$FAKE" sh "$SCRIPT" debian 13 --yes
run_case "T41 --yes post-run instructions" 0 "已设置重装" env DD_FAKE_EUID=0 DD_UPSTREAM_URL="file://$FAKE" sh "$SCRIPT" debian 13 --yes
run_case "T42 options forwarded" 0 "FAKE-UPSTREAM ARGS: ubuntu 22.04 --password Secret123 --ssh-port 2222" env DD_FAKE_EUID=0 DD_UPSTREAM_URL="file://$FAKE" sh "$SCRIPT" ubuntu 22.04 --yes --password Secret123 --ssh-port 2222
run_case "T43 ssh-key forwarded" 0 "--ssh-key ssh-ed25519 AAAA" env DD_FAKE_EUID=0 DD_UPSTREAM_URL="file://$FAKE" sh "$SCRIPT" alpine 3.25 --yes --ssh-key "ssh-ed25519 AAAA"
run_case "T44 bad upstream file fails verification" nonzero "下载失败" env DD_FAKE_EUID=0 DD_UPSTREAM_URL="file:///etc/hostname" sh "$SCRIPT" debian 13 --yes

echo "=== README ==="
if grep -q "raw.githubusercontent.com/bestmiao/dd/main/install-dd.sh" "$README"; then
    ok "T50 README has dd one-click URL"
else
    bad "T50 README has dd one-click URL"
fi
if [ "$(grep -vc '```' "$README")" -eq 1 ]; then
    ok "T51 README only the one-click command"
else
    bad "T51 README only the one-click command"
fi

# 清理测试产生的 wrapper 工作目录（下次运行会重建）
rm -rf /root/.dd

echo ""
echo "PASS=$PASS FAIL=$FAIL TOTAL=$((PASS+FAIL))"
[ "$FAIL" = "0" ]
