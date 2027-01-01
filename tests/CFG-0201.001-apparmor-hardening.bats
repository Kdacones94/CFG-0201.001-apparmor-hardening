#!/usr/bin/env bats

SCRIPT="${BATS_TEST_DIRNAME}/../bin/CFG-0201.001-apparmor-hardening.sh"

setup() {
    TEST_TMP="$(mktemp -d)"
    SHIM_BIN="${TEST_TMP}/bin"
    mkdir -p "${SHIM_BIN}"
    export CALLS_LOG="${TEST_TMP}/calls.log"
    : > "${CALLS_LOG}"

    cat <<'SHIM' > "${SHIM_BIN}/logger"
#!/usr/bin/env bash
printf 'logger %s
' "$*" >> "${CALLS_LOG}"
exit 0
SHIM
    chmod +x "${SHIM_BIN}/logger"

    export LOG_FILE="${TEST_TMP}/logs/automation.log"
    export STATE_DIR="${TEST_TMP}/state"
}

teardown() {
    rm -rf "${TEST_TMP}"
}

@test "script exists, is executable, and passes bash syntax check" {
    [ -f "${SCRIPT}" ]
    [ -x "${SCRIPT}" ]
    run bash -n "${SCRIPT}"
    [ "${status}" -eq 0 ]
}

@test "--help prints usage and exits 0" {
    run "${SCRIPT}" --help
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Usage:"* ]]
}

@test "unknown option exits non-zero with error message" {
    run "${SCRIPT}" --unknown-flag
    [ "${status}" -ne 0 ]
    [[ "${output}" == *"Unknown option"* ]]
}

@test "non-root execution is rejected with exit code 1" {
    if [[ "${EUID}" -eq 0 ]]; then
        skip "test runner is already root"
    fi
    run "${SCRIPT}" --dry-run
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"must run as root"* ]]
}

@test "--dry-run logs enforcement plan without invoking aa-enforce" {
    cat <<'SHIM' > "${SHIM_BIN}/aa-status"
#!/usr/bin/env bash
printf 'complain mode: usr.sbin.nginx
'
exit 0
SHIM
    cat <<'SHIM' > "${SHIM_BIN}/aa-enforce"
#!/usr/bin/env bash
printf 'aa-enforce %s
' "$*" >> "${CALLS_LOG}"
exit 0
SHIM
    chmod +x "${SHIM_BIN}/aa-status" "${SHIM_BIN}/aa-enforce"

    run env PATH="${SHIM_BIN}:${PATH}" TARGET_PROFILES="usr.sbin.nginx" fakeroot "${SCRIPT}" --dry-run
    [ "${status}" -eq 0 ]
    [ ! -d "${STATE_DIR}" ]
    [ ! -f "${LOG_FILE}" ]
    [[ "${output}" == *"[DRY-RUN] Would enforce usr.sbin.nginx"* ]]
    ! grep -q "^aa-enforce " "${CALLS_LOG}"
}

@test "apply path invokes aa-enforce for profiles in complain mode" {
    cat <<'SHIM' > "${SHIM_BIN}/aa-status"
#!/usr/bin/env bash
printf 'complain mode: usr.sbin.nginx
'
exit 0
SHIM
    cat <<'SHIM' > "${SHIM_BIN}/aa-enforce"
#!/usr/bin/env bash
printf 'aa-enforce %s
' "$*" >> "${CALLS_LOG}"
exit 0
SHIM
    chmod +x "${SHIM_BIN}/aa-status" "${SHIM_BIN}/aa-enforce"

    run env PATH="${SHIM_BIN}:${PATH}" TARGET_PROFILES="usr.sbin.nginx" fakeroot "${SCRIPT}"
    [ "${status}" -eq 0 ]
    grep -q "aa-enforce /etc/apparmor.d/usr.sbin.nginx" "${CALLS_LOG}"
}
