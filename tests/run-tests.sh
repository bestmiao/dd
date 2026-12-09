#!/bin/bash
# Tests for install-dd.sh — safe: never performs a real DD.
# Uses DD_FAKE_EUID=0 to simulate root, and DD_REINSTALL_SH to substitute a
# fake reinstall script, so the full --yes path can be tested without touching
# the bootloader. The real reinstall logic is embedded in install-dd.sh.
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
run_pipe "T13 menu 3 now invalid, then 1 -> alpine 3.25" 0 "alpine 3.25" "3\n1\n\n" env DD_FAKE_EUID=0 sh "$SCRIPT" --dry-run
run_pipe "T14 menu invalid version rejected" nonzero "不支持" "2\n99\n" env DD_FAKE_EUID=0 sh "$SCRIPT" --dry-run
run_pipe "T15 menu EOF aborts (no infinite loop)" nonzero "已取消" "" env DD_FAKE_EUID=0 sh "$SCRIPT" --dry-run
run_pipe "T16 menu 2 + version 11 -> debian 11" 0 "debian 11" "2\n11\n" env DD_FAKE_EUID=0 sh "$SCRIPT" --dry-run
run_pipe "T17 menu 1 + version 3.24 -> alpine 3.24" 0 "alpine 3.24" "1\n3.24\n" env DD_FAKE_EUID=0 sh "$SCRIPT" --dry-run
run_pipe "T18 menu ubuntu text rejected as invalid" 0 "输入无效" "ubuntu\n1\n\n" env DD_FAKE_EUID=0 sh "$SCRIPT" --dry-run

echo "=== CLI dry-run (URL reachability) ==="
run_case "T20 CLI debian 13" 0 "检查通过" env DD_FAKE_EUID=0 sh "$SCRIPT" debian 13 --dry-run
run_case "T21 CLI debian 12" 0 "检查通过" env DD_FAKE_EUID=0 sh "$SCRIPT" debian 12 --dry-run
run_case "T22 CLI --os ubuntu rejected" nonzero "不支持" env DD_FAKE_EUID=0 sh "$SCRIPT" --os ubuntu --version 24.04 --dry-run
run_case "T23 CLI ubuntu positional rejected" nonzero "不支持" env DD_FAKE_EUID=0 sh "$SCRIPT" ubuntu 22.04 --dry-run
run_case "T24 CLI alpine 3.25" 0 "检查通过" env DD_FAKE_EUID=0 sh "$SCRIPT" alpine 3.25 --dry-run
run_case "T25 CLI alpine 3.24" 0 "检查通过" env DD_FAKE_EUID=0 sh "$SCRIPT" alpine --version 3.24 --dry-run
run_case "T26 uppercase OS normalized" 0 "debian 13" env DD_FAKE_EUID=0 sh "$SCRIPT" Debian 13 --dry-run
run_case "T27 CLI --os=ubuntu rejected" nonzero "不支持" env DD_FAKE_EUID=0 sh "$SCRIPT" --os=ubuntu --dry-run

echo "=== confirmation gate (must not reach download) ==="
run_pipe "T30 confirm 'no' aborts" nonzero "已取消" "no\n" env DD_FAKE_EUID=0 sh "$SCRIPT" debian 13
run_case "T31 confirm EOF aborts" nonzero "已取消" env DD_FAKE_EUID=0 sh "$SCRIPT" debian 13
run_pipe "T32 confirm 'Y' proceeds" 0 "FAKE-UPSTREAM ARGS: debian 13" "Y\n" env DD_FAKE_EUID=0 DD_REINSTALL_SH="$FAKE" sh "$SCRIPT" debian 13
run_pipe "T33 confirm 'YES' proceeds" 0 "FAKE-UPSTREAM ARGS: debian 13" "YES\n" env DD_FAKE_EUID=0 DD_REINSTALL_SH="$FAKE" sh "$SCRIPT" debian 13
run_pipe "T34 confirm 'y' proceeds" 0 "FAKE-UPSTREAM ARGS: debian 13" "y\n" env DD_FAKE_EUID=0 DD_REINSTALL_SH="$FAKE" sh "$SCRIPT" debian 13
run_pipe "T35 confirm empty (Enter) proceeds" 0 "FAKE-UPSTREAM ARGS: debian 13" "\n" env DD_FAKE_EUID=0 DD_REINSTALL_SH="$FAKE" sh "$SCRIPT" debian 13
if grep -q '确认重装请输入 y（其他输入取消）' "$SCRIPT"; then
    ok "T36 confirm prompt shows lowercase y default"
else
    bad "T36 confirm prompt shows lowercase y default"
fi

echo "=== full path with fake reinstall script ==="
run_case "T40 --yes runs fake reinstall" 0 "FAKE-UPSTREAM ARGS: debian 13" env DD_FAKE_EUID=0 DD_REINSTALL_SH="$FAKE" sh "$SCRIPT" debian 13 --yes
run_case "T41 --yes post-run instructions" 0 "已设置重装" env DD_FAKE_EUID=0 DD_REINSTALL_SH="$FAKE" sh "$SCRIPT" debian 13 --yes
run_case "T42 options forwarded" 0 "FAKE-UPSTREAM ARGS: debian 12 --password Secret123 --ssh-port 2222" env DD_FAKE_EUID=0 DD_REINSTALL_SH="$FAKE" sh "$SCRIPT" debian 12 --yes --password Secret123 --ssh-port 2222
run_case "T43 ssh-key forwarded" 0 "--ssh-key ssh-ed25519 AAAA" env DD_FAKE_EUID=0 DD_REINSTALL_SH="$FAKE" sh "$SCRIPT" alpine 3.25 --yes --ssh-key "ssh-ed25519 AAAA"
run_case "T44 missing fake reinstall fails" nonzero "测试覆盖脚本复制失败" env DD_FAKE_EUID=0 DD_REINSTALL_SH="/nonexistent/fake.sh" sh "$SCRIPT" debian 13 --yes

echo "=== embedded self-contained ==="
if grep -q "confhome=https://raw.githubusercontent.com/bestmiao/dd/main/conf" "$SCRIPT"; then
    ok "T45 embedded confhome points to bestmiao/dd"
else
    bad "T45 embedded confhome points to bestmiao/dd"
fi
if grep -q "^confhome=https://raw.githubusercontent.com/bestmiao/dd/main/conf" "$SCRIPT" && grep -q "^confhome_cn=https://raw.githubusercontent.com/bestmiao/dd/main/conf" "$SCRIPT" && ! grep -q "^confhome=https://raw.githubusercontent.com/bin456789" "$SCRIPT" && ! grep -q "^confhome_cn=https://cnb.cool/bin456789" "$SCRIPT"; then
    ok "T46 embedded confhome no longer points to upstream"
else
    bad "T46 embedded confhome no longer points to upstream"
fi
# The embedded reinstall.sh must be intact: extract the heredoc and compare
# against the reference copy (with the confhome redirect applied).
if sed -n "/^    cat > \"\$_target\" <<'DD_EMBEDDED_REINSTALL_EOF'/,/^DD_EMBEDDED_REINSTALL_EOF$/p" "$SCRIPT" | sed '1d;$d' > /tmp/dd-test-extracted.sh && bash -n /tmp/dd-test-extracted.sh && grep -q "SCRIPT_VERSION=" /tmp/dd-test-extracted.sh && grep -q "verify_os_name" /tmp/dd-test-extracted.sh; then
    ok "T47 embedded reinstall.sh extracts and passes bash -n"
else
    bad "T47 embedded reinstall.sh extracts and passes bash -n"
fi
rm -f /tmp/dd-test-extracted.sh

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

echo "=== conf files (vendored, bestmiao/dd) ==="
_conf_ok=1
for _f in trans.sh initrd-network.sh debian.cfg fix-eth-name.sh fix-eth-name.service get-xda.sh ttys.sh; do
    [ -f "$SCRIPT_DIR/conf/$_f" ] || _conf_ok=0
done
if [ "$_conf_ok" = "1" ]; then
    ok "T52 all 7 conf files present"
else
    bad "T52 all 7 conf files present"
fi
if grep -q "SCRIPT_VERSION=4BACD833-A585-23BA-6CBB-9AA4E08E0005" "$SCRIPT_DIR/conf/trans.sh" && grep -q "SCRIPT_VERSION=4BACD833-A585-23BA-6CBB-9AA4E08E0005" "$SCRIPT"; then
    ok "T53 conf/trans.sh SCRIPT_VERSION matches embedded reinstall.sh"
else
    bad "T53 conf/trans.sh SCRIPT_VERSION matches embedded reinstall.sh"
fi

echo "=== post-install basic deps (default on, --no-deps to skip) ==="
run_case "T60 --no-deps forwarded to reinstall" 0 "--no-deps" env DD_FAKE_EUID=0 DD_REINSTALL_SH="$FAKE" sh "$SCRIPT" debian 13 --yes --no-deps
# Default (no --no-deps): fake must receive exactly "debian 13" with no --no-deps
_out=$(env DD_FAKE_EUID=0 DD_REINSTALL_SH="$FAKE" sh "$SCRIPT" debian 13 --yes 2>&1)
if printf '%s' "$_out" | grep -q "FAKE-UPSTREAM ARGS: debian 13" && ! printf '%s' "$_out" | grep -q -- "--no-deps"; then
    ok "T61 default does not pass --no-deps"
else
    bad "T61 default does not pass --no-deps"
    echo "  out: $(printf '%s' "$_out" | tail -3)"
fi
run_pipe "T62 menu deps N skips" 0 "--no-deps" "2\n13\nn\nY\n" env DD_FAKE_EUID=0 DD_REINSTALL_SH="$FAKE" sh "$SCRIPT"
# Menu deps default (Enter) installs: fake args must not contain --no-deps
_out=$(printf '%b' "2\n13\n\nY\n" | env DD_FAKE_EUID=0 DD_REINSTALL_SH="$FAKE" sh "$SCRIPT" 2>&1)
if printf '%s' "$_out" | grep -q "FAKE-UPSTREAM ARGS: debian 13" && ! printf '%s' "$_out" | grep -q -- "--no-deps"; then
    ok "T63 menu deps default installs"
else
    bad "T63 menu deps default installs"
    echo "  out: $(printf '%s' "$_out" | tail -3)"
fi
# Embedded reinstall.sh accepts --no-deps and puts it on the kernel cmdline
if grep -q "no_deps=1" "$SCRIPT" && grep -q "no_lockout_threshold no_deps" "$SCRIPT"; then
    ok "T64 embedded --no-deps parsed and added to extra cmdline"
else
    bad "T64 embedded --no-deps parsed and added to extra cmdline"
fi
# Debian preseed: late_command installs deps, guarded by no_deps
if grep -q 'no_deps' "$SCRIPT_DIR/conf/debian.cfg" && grep -q 'in-target env DEBIAN_FRONTEND=noninteractive apt-get install -y curl wget git vim htop unzip jq socat ca-certificates gnupg openssl iproute2 iptables net-tools dnsutils lsof sudo' "$SCRIPT_DIR/conf/debian.cfg"; then
    ok "T65 debian.cfg late_command installs base deps (guarded)"
else
    bad "T65 debian.cfg late_command installs base deps (guarded)"
fi
# Ubuntu is gone: no ubuntu.yaml, no setos_ubuntu, no ubuntu in verify_os_name
if [ ! -f "$SCRIPT_DIR/conf/deprecated/ubuntu.yaml" ] && [ ! -d "$SCRIPT_DIR/conf/deprecated" ]; then
    ok "T66 ubuntu.yaml removed (no deprecated dir)"
else
    bad "T66 ubuntu.yaml removed (no deprecated dir)"
fi
# Alpine: trans.sh install_alpine installs deps via apk, guarded by no_deps; uses bind-tools not dnsutils
_alp_line=$(grep 'chroot /os apk add curl wget git' "$SCRIPT_DIR/conf/trans.sh" || true)
if [ -n "$_alp_line" ] && printf '%s' "$_alp_line" | grep -q "bind-tools" && ! printf '%s' "$_alp_line" | grep -q "dnsutils" && ! printf '%s' "$_alp_line" | grep -q "net-tools" && grep -q 'no_deps' "$SCRIPT_DIR/conf/trans.sh"; then
    ok "T67 trans.sh Alpine installs base deps via apk (bind-tools, guarded)"
else
    bad "T67 trans.sh Alpine installs base deps via apk (bind-tools, guarded)"
fi
# Wrapper --help documents --no-deps
if sh "$SCRIPT" --help 2>&1 | grep -q -- "--no-deps"; then
    ok "T68 --help documents --no-deps"
else
    bad "T68 --help documents --no-deps"
fi

echo "=== Ubuntu removed + minimal install (small-memory VPS) ==="
# Wrapper --help must not mention ubuntu anywhere
if sh "$SCRIPT" --help 2>&1 | grep -qi ubuntu; then
    bad "T69 --help has no ubuntu"
else
    ok "T69 --help has no ubuntu"
fi
# Wrapper source must not reference UBUNTU versions/defaults
if grep -q "UBUNTU_VERSIONS\|UBUNTU_DEFAULT" "$SCRIPT"; then
    bad "T70 wrapper has no UBUNTU_VERSIONS/UBUNTU_DEFAULT"
else
    ok "T70 wrapper has no UBUNTU_VERSIONS/UBUNTU_DEFAULT"
fi
# Embedded script must not define setos_ubuntu
if grep -q "setos_ubuntu" "$SCRIPT"; then
    bad "T71 embedded has no setos_ubuntu"
else
    ok "T71 embedded has no setos_ubuntu"
fi
# Embedded verify_os_name must not list ubuntu
if grep -q "'ubuntu" "$SCRIPT"; then
    bad "T72 embedded verify_os_name has no ubuntu"
else
    ok "T72 embedded verify_os_name has no ubuntu"
fi
# Debian preseed: tasksel only ssh-server (minimal, no desktop/standard)
if grep -q "tasksel tasksel/first multiselect ssh-server" "$SCRIPT_DIR/conf/debian.cfg"; then
    ok "T73 debian.cfg tasksel ssh-server only"
else
    bad "T73 debian.cfg tasksel ssh-server only"
fi
# Debian late_command writes APT no-recommends config before installing deps
if grep -q '99norecommends' "$SCRIPT_DIR/conf/debian.cfg" && grep -q 'APT::Install-Recommends "false"' "$SCRIPT_DIR/conf/debian.cfg"; then
    ok "T74 debian.cfg late_command disables APT recommends"
else
    bad "T74 debian.cfg late_command disables APT recommends"
fi
# Debian install-time swap target raised 512 -> 1024 (small-memory VPS)
if grep -q 'swap_size=$((1024 - mem))' "$SCRIPT_DIR/conf/debian.cfg"; then
    ok "T75 debian.cfg install-time swap target is 1024MB"
else
    bad "T75 debian.cfg install-time swap target is 1024MB"
fi
# Root password: save_password generates a yescrypt hash (Debian 13 native format)
# and the yescrypt block must not be disabled behind "if false"
if grep -q 'password-linux-yescrypt' "$SCRIPT" && ! grep -A3 '# yescrypt' "$SCRIPT" | grep -q 'if false'; then
    ok "T76 install-dd.sh generates yescrypt password hash"
else
    bad "T76 install-dd.sh generates yescrypt password hash"
fi
# Debian preseed: password_hash_for_preseed prefers the yescrypt hash when present
if grep -q 'password_hash_for_preseed=$(cat /configs/password-linux-yescrypt)' "$SCRIPT_DIR/conf/debian.cfg"; then
    ok "T77 debian.cfg preseed prefers yescrypt hash"
else
    bad "T77 debian.cfg preseed prefers yescrypt hash"
fi
# Debian late_command: set the login user's password directly in the target
# via in-target chpasswd -e (does not rely on the preseed/user-setup path,
# which left the installed Debian 13 with a wrong/locked root password)
if grep -q 'in-target chpasswd -e' "$SCRIPT_DIR/conf/debian.cfg" && grep -q 'password-linux-yescrypt' "$SCRIPT_DIR/conf/debian.cfg"; then
    ok "T78 debian.cfg late_command sets password in target via chpasswd -e"
else
    bad "T78 debian.cfg late_command sets password in target via chpasswd -e"
fi
# Debian late_command: explicitly allow password auth in the target sshd config
# (password-login branch must not leave PasswordAuthentication at an uncertain default)
if grep -q 'PasswordAuthentication yes' "$SCRIPT_DIR/conf/debian.cfg"; then
    ok "T79 debian.cfg late_command sets PasswordAuthentication yes in target"
else
    bad "T79 debian.cfg late_command sets PasswordAuthentication yes in target"
fi
# Alpine: install_alpine explicitly installs openssh-server in the target,
# sets the password, and enables sshd (must not rely on setup-disk lbu overlay)
if grep -q 'chroot /os apk add openssh-server' "$SCRIPT_DIR/conf/trans.sh" && grep -q 'change_user_password /os' "$SCRIPT_DIR/conf/trans.sh" && grep -q 'rc-update add sshd default' "$SCRIPT_DIR/conf/trans.sh"; then
    ok "T80 trans.sh Alpine installs openssh, sets password, enables sshd"
else
    bad "T80 trans.sh Alpine installs openssh, sets password, enables sshd"
fi
# Alpine: install_alpine regenerates SSH host keys in the target
# (lbu overlay may copy the live environment's keys)
if grep -q 'rm -f /os/etc/ssh/ssh_host_\*' "$SCRIPT_DIR/conf/trans.sh" && grep -q 'chroot /os /usr/bin/ssh-keygen -A' "$SCRIPT_DIR/conf/trans.sh"; then
    ok "T81 trans.sh Alpine regenerates SSH host keys in target"
else
    bad "T81 trans.sh Alpine regenerates SSH host keys in target"
fi
# Debian preseed: no blank line or comment-only line inside the three
# multi-line command values (preseed/early_command, partman/early_command,
# preseed/late_command). debconf-set-selections joins a multi-line value only
# while each line ends with backslash; a blank line stops the join and the
# REST OF THE VALUE IS DISCARDED (this silently dropped the late_command
# chpasswd fix and left the installed Debian 13 root password unusable).
# A blank/comment line inside any of these values must fail this test.
if awk '/^d-i (preseed\/early_command|partman\/early_command|preseed\/late_command) string/ { in_value=1; next } in_value { if ($0 ~ /^[[:space:]]*$/) { bad++; next } if ($0 ~ /^[[:space:]]*#/) { bad++; next } if ($0 !~ /\\$/) { in_value=0 } } END { exit (bad > 0) }' "$SCRIPT_DIR/conf/debian.cfg"; then
    ok "T82 debian.cfg no blank/comment line inside early/late_command values"
else
    bad "T82 debian.cfg no blank/comment line inside early/late_command values"
fi
# Debian preseed: debconf stores the FULL early/late_command values.
# The joined late_command must contain chpasswd (sets the target root
# password) and the joined early_command must contain the password/shadow
# setup. Prefer the real debconf-set-selections -v output when available;
# otherwise simulate debconf's line-joining (join while lines end with \).
_dss_ok=0
if command -v debconf-set-selections >/dev/null 2>&1; then
    _dss_out=$(debconf-set-selections -v "$SCRIPT_DIR/conf/debian.cfg" 2>&1 || true)
    if printf '%s' "$_dss_out" | grep "Trying to set 'preseed/late_command'" | grep -q chpasswd && \
       printf '%s' "$_dss_out" | grep "Trying to set 'preseed/early_command'" | grep -q '/etc/shadow'; then
        _dss_ok=1
    fi
fi
if [ "$_dss_ok" = 1 ]; then
    ok "T83 debconf stores full early/late_command (chpasswd + shadow setup present)"
else
    _late=$(awk '/^d-i preseed\/late_command string/ { in_value=1; sub(/^d-i [^ ]+ string /, ""); sub(/\\$/, ""); printf "%s", $0; next } in_value { if (/\\$/) { sub(/\\$/, ""); printf "%s", $0 } else { printf "%s", $0; in_value=0 } }' "$SCRIPT_DIR/conf/debian.cfg")
    _early=$(awk '/^d-i preseed\/early_command string/ { in_value=1; sub(/^d-i [^ ]+ string /, ""); sub(/\\$/, ""); printf "%s", $0; next } in_value { if (/\\$/) { sub(/\\$/, ""); printf "%s", $0 } else { printf "%s", $0; in_value=0 } }' "$SCRIPT_DIR/conf/debian.cfg")
    if printf '%s' "$_late" | grep -q chpasswd && printf '%s' "$_early" | grep -q '/etc/shadow'; then
        ok "T83 debconf stores full early/late_command (chpasswd + shadow setup present)"
    else
        bad "T83 debconf stores full early/late_command (chpasswd + shadow setup present)"
    fi
fi

# T84: Debian auto-reboot — the preseed directive must be present as a
# standalone uncommented line (not inside a backslash-continued value).
# Without it, finish-install's 20final-message shows the "Installation
# complete" note and waits, so a headless install stalls at the main menu
# instead of rebooting (seen in retest 3, 2026-12-06: finish-install
# succeeded but the installer sat at the menu for over an hour).
if grep -q '^d-i finish-install/reboot_in_progress note$' "$SCRIPT_DIR/conf/debian.cfg"; then
    ok "T84 debian.cfg has standalone auto-reboot preseed (finish-install/reboot_in_progress)"
else
    bad "T84 debian.cfg has standalone auto-reboot preseed (finish-install/reboot_in_progress)"
fi
# T85: debconf actually loads the auto-reboot directive (the question is set
# and marked seen, so 20final-message skips the final note and 99reboot
# reboots). Prefer the real debconf-set-selections -v output when available;
# otherwise verify the directive line is a standalone preseed entry (the
# previous line does not end with a backslash, so it is not a continuation
# of a multi-line value).
_dss_rb=0
if command -v debconf-set-selections >/dev/null 2>&1; then
    if debconf-set-selections -v "$SCRIPT_DIR/conf/debian.cfg" 2>&1 | grep -q "Trying to set 'finish-install/reboot_in_progress'"; then
        _dss_rb=1
    fi
else
    if awk '/^d-i finish-install\/reboot_in_progress note$/ { if (prev !~ /\\$/) found=1 } { prev=$0 } END { exit !found }' "$SCRIPT_DIR/conf/debian.cfg"; then
        _dss_rb=1
    fi
fi
if [ "$_dss_rb" = 1 ]; then
    ok "T85 debconf loads auto-reboot directive (finish-install/reboot_in_progress set)"
else
    bad "T85 debconf loads auto-reboot directive (finish-install/reboot_in_progress set)"
fi
# T86: Alpine auto-reboot — after a successful install, trans.sh must sync
# and reboot (unless hold=2, which exits first). Guards the existing
# behaviour so it is not accidentally removed.
if tail -n 12 "$SCRIPT_DIR/conf/trans.sh" | grep -q '^sync$' && tail -n 12 "$SCRIPT_DIR/conf/trans.sh" | grep -q '^reboot$' && grep -q 'if \[ "$hold" = 2 \]; then' "$SCRIPT_DIR/conf/trans.sh"; then
    ok "T86 trans.sh Alpine auto-reboots after install (sync + reboot, hold=2 exits first)"
else
    bad "T86 trans.sh Alpine auto-reboots after install (sync + reboot, hold=2 exits first)"
fi

echo "=== kernel upgrade to repo-latest (install time, before first boot) ==="
# T87: Debian cloud image — modify_linux must explicitly --only-upgrade the
# kernel metapackage AFTER installing it and BEFORE autoremove.
# (chroot_apt_install only installs not-yet-installed packages, so a cloud
# image that already ships linux-image-cloud-amd64 would otherwise keep its
# baked, stale kernel.)
_t87_ok=0
if grep -q 'upgrade_kernel_debian "$os_dir" "$kernel_package"' "$SCRIPT_DIR/conf/trans.sh"; then
    _i_install=$(awk 'index($0, "modify_linux() {") == 1 { in_fn=1 } in_fn && index($0, "chroot_apt_install $os_dir \"$kernel_package\"") { print NR; exit }' "$SCRIPT_DIR/conf/trans.sh" | head -1)
    _i_upgrade=$(grep -n 'upgrade_kernel_debian "$os_dir" "$kernel_package"' "$SCRIPT_DIR/conf/trans.sh" | head -1 | cut -d: -f1)
    _i_remove=$(awk 'index($0, "modify_linux() {") == 1 { in_fn=1 } in_fn && index($0, "chroot_apt_autoremove $os_dir") { print NR; exit }' "$SCRIPT_DIR/conf/trans.sh" | head -1)
    if [ -n "$_i_install" ] && [ -n "$_i_upgrade" ] && [ -n "$_i_remove" ] && [ "$_i_install" -lt "$_i_upgrade" ] && [ "$_i_upgrade" -lt "$_i_remove" ]; then
        _t87_ok=1
    fi
fi
if [ "$_t87_ok" = 1 ]; then ok "T87 Debian cloud upgrades kernel metapackage (install -> upgrade -> autoremove)"; else bad "T87 Debian cloud upgrades kernel metapackage (install -> upgrade -> autoremove)"; fi
# T87b: the upgrade reuses $kernel_package (cloud vs plain flavour follows
# the --no-cloud-kernel choice, never hardcoded).
if grep -q 'apt-get install -y --only-upgrade "$kernel_package"' "$SCRIPT_DIR/conf/trans.sh"; then
    ok "T87b Debian kernel upgrade uses \$kernel_package (flavour follows choice)"
else
    bad "T87b Debian kernel upgrade uses \$kernel_package (flavour follows choice)"
fi
# T88: Alpine — install_alpine must upgrade linux-$kernel_flavor, and the
# call must sit OUTSIDE the no_deps guard (kernel upgrade is not a base dep).
if grep -q 'upgrade_kernel_alpine "$kernel_flavor"' "$SCRIPT_DIR/conf/trans.sh"; then
    _fi_line=$(awk 'index($0, "install_alpine() {") == 1 { in_fn=1 } in_fn && index($0, "if [ \"${no_deps:-}\" != 1 ]; then") { inblock=1; next } inblock && $0 == "    fi" { print NR; exit }' "$SCRIPT_DIR/conf/trans.sh")
    _call_line=$(grep -n 'upgrade_kernel_alpine "$kernel_flavor"' "$SCRIPT_DIR/conf/trans.sh" | head -1 | cut -d: -f1)
    if [ -n "$_fi_line" ] && [ -n "$_call_line" ] && [ "$_call_line" -gt "$_fi_line" ]; then
        ok "T88 Alpine kernel upgrade runs even with --no-deps (outside no_deps guard)"
    else
        bad "T88 Alpine kernel upgrade runs even with --no-deps (outside no_deps guard)"
    fi
else
    bad "T88 Alpine kernel upgrade runs even with --no-deps (outside no_deps guard)"
fi
# T88b: the Alpine helper upgrades exactly linux-$kernel_flavor after apk update.
if awk 'index($0, "upgrade_kernel_alpine() {") == 1 { in_fn=1 } in_fn && /^}$/ { exit } in_fn' "$SCRIPT_DIR/conf/trans.sh" | grep -q 'apk upgrade "linux-$kernel_flavor"'; then
    _u_upd=$(awk 'index($0, "upgrade_kernel_alpine() {") == 1 { in_fn=1 } in_fn && /apk update/ { print NR; exit }' "$SCRIPT_DIR/conf/trans.sh" | head -1)
    _u_upg=$(awk 'index($0, "upgrade_kernel_alpine() {") == 1 { in_fn=1 } in_fn && /apk upgrade/ { print NR; exit }' "$SCRIPT_DIR/conf/trans.sh" | head -1)
    if [ -n "$_u_upd" ] && [ -n "$_u_upg" ] && [ "$_u_upd" -lt "$_u_upg" ]; then
        ok "T88b Alpine helper runs apk update then apk upgrade linux-\$kernel_flavor"
    else
        bad "T88b Alpine helper runs apk update then apk upgrade linux-\$kernel_flavor"
    fi
else
    bad "T88b Alpine helper runs apk update then apk upgrade linux-\$kernel_flavor"
fi
# T89/T90: functional simulation with a fake chroot — extract the two helpers
# (plus chroot_apt_update) from trans.sh, stub `chroot`, and check the exact
# commands and their order for both flavours. No network, no real install.
_sim=$(mktemp -d)
for _fn in chroot_apt_update upgrade_kernel_debian upgrade_kernel_alpine; do
    awk -v fn="$_fn() {" 'index($0, fn) == 1 { in_fn=1 } in_fn { print } in_fn && /^}$/ { exit }' "$SCRIPT_DIR/conf/trans.sh" >> "$_sim/funcs.sh"
done
mkdir -p "$_sim/root/etc/apt/sources.list.d"
printf 'deb http://deb.debian.org/debian trixie main\n' > "$_sim/root/etc/apt/sources.list"
chroot() { printf 'CHROOT: %s\n' "$*" >> "$_sim/log"; }
# shellcheck disable=SC1091
. "$_sim/funcs.sh"
: > "$_sim/log"
upgrade_kernel_debian "$_sim/root" "linux-image-cloud-amd64"
if grep -q 'apt-get update' "$_sim/log" && grep -q 'apt-get install -y --only-upgrade linux-image-cloud-amd64' "$_sim/log"; then
    ok "T89 Debian sim: cloud flavour upgrades linux-image-cloud-amd64"
else
    bad "T89 Debian sim: cloud flavour upgrades linux-image-cloud-amd64"
fi
: > "$_sim/log"
upgrade_kernel_debian "$_sim/root" "linux-image-amd64"
if grep -q 'apt-get install -y --only-upgrade linux-image-amd64' "$_sim/log" && ! grep -q 'cloud' "$_sim/log"; then
    ok "T89b Debian sim: plain flavour upgrades linux-image-amd64 (no cloud mix-up)"
else
    bad "T89b Debian sim: plain flavour upgrades linux-image-amd64 (no cloud mix-up)"
fi
: > "$_sim/log"
upgrade_kernel_alpine "virt"
_upd=$(grep -n 'apk update' "$_sim/log" | head -1 | cut -d: -f1)
_upg=$(grep -n 'apk upgrade linux-virt' "$_sim/log" | head -1 | cut -d: -f1)
if [ -n "$_upd" ] && [ -n "$_upg" ] && [ "$_upd" -lt "$_upg" ]; then
    ok "T90 Alpine sim: virt flavour runs apk update then apk upgrade linux-virt"
else
    bad "T90 Alpine sim: virt flavour runs apk update then apk upgrade linux-virt"
fi
: > "$_sim/log"
upgrade_kernel_alpine "lts"
if grep -q 'apk upgrade linux-lts' "$_sim/log" && ! grep -q 'linux-virt' "$_sim/log"; then
    ok "T90b Alpine sim: lts flavour upgrades linux-lts (no virt mix-up)"
else
    bad "T90b Alpine sim: lts flavour upgrades linux-lts (no virt mix-up)"
fi
unset -f chroot
rm -rf "$_sim"

echo "=== Debian preseed embedded in initrd (no boot-time fetch) ==="
# T91: Debian cmdline 不再带 preseed 的 url=（开机不再联网拉 preseed，
# 也就没有“拉取失败 → 卡主菜单”这条路）。
if grep -q 'url=\$nextos_ks' "$SCRIPT"; then
    bad "T91 Debian cmdline has no preseed url="
else
    ok "T91 Debian cmdline has no preseed url="
fi
# T92: mod_initrd 里对 debian 系下载、校验并嵌入 preseed。
if grep -q 'curl -fsSL --retry 3 --retry-delay 5 -o "$preseed_tmp" "$confhome/debian.cfg"' "$SCRIPT" && \
   grep -q 'check_preseed_file "$preseed_tmp"' "$SCRIPT" && \
   grep -q 'embed_preseed_file "$initrd_dir" "$preseed_tmp"' "$SCRIPT"; then
    ok "T92 mod_initrd downloads, validates and embeds debian.cfg as /preseed.cfg"
else
    bad "T92 mod_initrd downloads, validates and embeds debian.cfg as /preseed.cfg"
fi
# T93-T98: 从内嵌脚本里抽出 check_preseed_file / embed_preseed_file，
# 直接跑功能测试（不联网、不真装）。
_sim2=$(mktemp -d)
for _fn in check_preseed_file embed_preseed_file; do
    awk -v fn="$_fn() {" 'index($0, fn) == 1 { in_fn=1 } in_fn { print } in_fn && /^}$/ { exit }' "$SCRIPT" >> "$_sim2/funcs.sh"
done
# shellcheck disable=SC1091
. "$_sim2/funcs.sh"
if check_preseed_file "$SCRIPT_DIR/conf/debian.cfg" 2>/dev/null; then
    ok "T93 check_preseed_file accepts real conf/debian.cfg"
else
    bad "T93 check_preseed_file accepts real conf/debian.cfg"
fi
: > "$_sim2/empty.cfg"
if check_preseed_file "$_sim2/empty.cfg" 2>/dev/null; then
    bad "T94 check_preseed_file rejects empty file"
else
    ok "T94 check_preseed_file rejects empty file"
fi
printf '%s\n' '#_preseed_V1' 'd-i debian-installer/locale string en_US.UTF-8' 'd-i finish-install/reboot_in_progress note' 'd-i preseed/late_command string echo hi \' ' ' '    echo bye' > "$_sim2/blank.cfg"
if check_preseed_file "$_sim2/blank.cfg" 2>/dev/null; then
    bad "T95 check_preseed_file rejects blank line inside late_command"
else
    ok "T95 check_preseed_file rejects blank line inside late_command"
fi
printf '%s\n' 'd-i debian-installer/locale string en_US.UTF-8' 'd-i finish-install/reboot_in_progress note' > "$_sim2/nomarker.cfg"
if check_preseed_file "$_sim2/nomarker.cfg" 2>/dev/null; then
    bad "T96 check_preseed_file rejects file without #_preseed_V1 marker"
else
    ok "T96 check_preseed_file rejects file without #_preseed_V1 marker"
fi
mkdir -p "$_sim2/initrd"
embed_preseed_file "$_sim2/initrd" "$SCRIPT_DIR/conf/debian.cfg"
if cmp -s "$_sim2/initrd/preseed.cfg" "$SCRIPT_DIR/conf/debian.cfg"; then
    ok "T97 embed writes /preseed.cfg byte-identical to conf/debian.cfg"
else
    bad "T97 embed writes /preseed.cfg byte-identical to conf/debian.cfg"
fi
mkdir -p "$_sim2/initrd2"
printf '%s\n' '# kali built-in preseed' 'd-i passwd/root-login boolean false' > "$_sim2/initrd2/preseed.cfg"
embed_preseed_file "$_sim2/initrd2" "$SCRIPT_DIR/conf/debian.cfg"
if grep -q '^d-i passwd/root-login boolean false$' "$_sim2/initrd2/preseed.cfg" && \
   grep -q '^d-i debian-installer/locale string en_US.UTF-8$' "$_sim2/initrd2/preseed.cfg" && \
   [ "$(grep -n '^d-i passwd/root-login boolean false$' "$_sim2/initrd2/preseed.cfg" | head -1 | cut -d: -f1)" -lt "$(grep -n '^d-i debian-installer/locale string en_US.UTF-8$' "$_sim2/initrd2/preseed.cfg" | head -1 | cut -d: -f1)" ]; then
    ok "T98 embed appends after existing (kali) preseed.cfg, ours wins on conflicts"
else
    bad "T98 embed appends after existing (kali) preseed.cfg, ours wins on conflicts"
fi
rm -rf "$_sim2"
# T99/T100: wrapper --dry-run 会先检查 preseed 地址（debian 查、alpine 不查）。
_out=$(env DD_FAKE_EUID=0 sh "$SCRIPT" debian 13 --dry-run 2>&1)
if printf '%s' "$_out" | grep -q "preseed 地址可达"; then
    ok "T99 dry-run debian checks preseed URL reachable"
else
    bad "T99 dry-run debian checks preseed URL reachable"
    echo "  out: $(printf '%s' "$_out" | tail -3)"
fi
_out=$(env DD_FAKE_EUID=0 sh "$SCRIPT" alpine 3.25 --dry-run 2>&1)
if printf '%s' "$_out" | grep -q "preseed"; then
    bad "T100 dry-run alpine does not check preseed"
else
    ok "T100 dry-run alpine does not check preseed"
fi
# T101: wrapper 里写死的 preseed 地址须与内嵌脚本的 confhome 一致。
if grep -q 'https://raw.githubusercontent.com/bestmiao/dd/main/conf/debian.cfg' "$SCRIPT" && grep -q '^confhome=https://raw.githubusercontent.com/bestmiao/dd/main/conf$' "$SCRIPT"; then
    ok "T101 wrapper preseed URL matches embedded confhome"
else
    bad "T101 wrapper preseed URL matches embedded confhome"
fi

# 清理测试产生的 wrapper 工作目录（下次运行会重建）
rm -rf /root/.dd

echo ""
echo "PASS=$PASS FAIL=$FAIL TOTAL=$((PASS+FAIL))"
[ "$FAIL" = "0" ]
