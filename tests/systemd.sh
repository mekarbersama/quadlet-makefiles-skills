#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=contract-path.bash
source "$(dirname -- "${BASH_SOURCE[0]}")/contract-path.bash"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
die() { printf '%s\n' "$*" >&2; exit 1; }
if [[ ! -f $contract/systemd.sh ]]; then die 'Shared systemd helper is missing'; fi
source "$contract/checkout.sh"
source "$contract/systemd.sh"

quadlet=$fixture/parcel.container
boot=$quadlet.d/90-production-boot.conf
printf '[Container]\nImage=localhost/parcel:test\n' > "$quadlet"
entry=parcel.service
mechanism=quadlet
definition=$quadlet
members=()
native_unit=$fixture/native/parcel.target
native_link=$fixture/native/default.target.wants/parcel.target
operator_link=$fixture/native/department.target.wants/parcel.target
mkdir -p -- "${native_link%/*}" "${operator_link%/*}"
printf '[Install]\nWantedBy=default.target\n' > "$native_unit"
touch "$fixture/unrelated.failed"

systemctl() {
    printf '%s\n' "$*" >> "$fixture/systemctl"
    [[ $1 == --user ]] || return 64
    shift
    case "$1" in
        list-jobs)
            [[ "$#" == 3 && $1 == list-jobs && $2 == --no-legend && $3 == --no-pager ]] || return 64
            cat "$fixture/jobs"
            return "${jobs_status:-0}"
            ;;
        daemon-reload)
            [[ $# == 1 ]] || return 64
            if [[ -f $fixture/fail-reload ]]; then
                rm "$fixture/fail-reload"
                return 1
            fi
            ;;
        --no-reload)
            case "$*" in
                '--no-reload enable parcel.target'|'--no-reload add-wants default.target parcel.target')
                    ln -sfn ../parcel.target "$native_link"
                    ;;
                '--no-reload disable parcel.target')
                    # systemctl disable removes operator-created links too.
                    rm -f "$native_link" "$operator_link"
                    ;;
                *) return 64 ;;
            esac
            ;;
        is-enabled)
            [[ $2 == parcel.target ]] || return 64
            if [[ -L $native_link || -L $operator_link ]]; then echo enabled; else echo disabled; return 1; fi
            ;;
        show)
            [[ $2 == parcel.service || $2 == parcel.target ]] || return 64
            if [[ $2 == parcel.service && ( -f $boot || -f $quadlet.d/operator.conf ) ]] ||
                [[ $2 == parcel.target && -L $native_link ]]; then
                echo default.target
            fi
            if [[ $2 == parcel.target && -L $operator_link ]]; then echo department.target; fi
            ;;
        start|restart)
            [[ $# == 2 && $2 == "$entry" ]] || return 64
            touch "$fixture/active"
            if [[ $1 == restart && $2 == parcel.target ]]; then
                touch "$fixture/web-restarted" "$fixture/worker-restarted" "$fixture/timer-active"
            fi
            ;;
        stop)
            [[ $# == 2 && $2 == "$entry" ]] || return 64
            rm -f -- "$fixture/active"
            ;;
        reset-failed)
            shift
            [[ "$*" == "$entry${members[*]:+ ${members[*]}}" ]] || return 64
            for unit in "$@"; do rm -f -- "$fixture/$unit.failed"; done
            ;;
        --no-pager) [[ "$*" == "--no-pager status $entry" ]] ;;
        *) return 64 ;;
    esac
}

journalctl() {
    printf '%s\n' "$*" >> "$fixture/journalctl"
}

run() (
    contract_lock "$fixture/lock"
    contract_systemd "$1" "$entry" "$mechanism" "$definition" "${members[@]}"
)

run enable
grep -Fx '# Managed by the production Makefile boot policy' "$boot"
grep -Fx '[Install]' "$boot"
grep -Fx 'WantedBy=default.target' "$boot"
cp "$boot" "$fixture/policy"
run enable
cmp "$boot" "$fixture/policy"
[[ ! -f $fixture/active ]]
touch "$fixture/active"
touch "$fixture/fail-reload"
if run disable > "$fixture/output" 2>&1; then die 'Ignored failed reload'; fi
grep -F 'systemctl --user daemon-reload' "$fixture/output"
cmp "$boot" "$fixture/policy"
[[ -f $fixture/active ]]

run disable
run disable
[[ ! -e $boot && -f $fixture/active ]]
touch "$fixture/fail-reload"
if run enable > "$fixture/output" 2>&1; then die 'Ignored failed enable reload'; fi
grep -F 'systemctl --user daemon-reload' "$fixture/output"
[[ ! -e $boot && -f $fixture/active ]]

printf '[Install]\nWantedBy=default.target\n' > "$quadlet.d/operator.conf"
if run disable > "$fixture/output" 2>&1; then die 'Reported success with operator boot policy'; fi
grep -F default.target "$fixture/output"
grep -Fx 'WantedBy=default.target' "$quadlet.d/operator.conf"
printf '# operator file\n' > "$boot"
if run enable > "$fixture/output" 2>&1; then die 'Claimed operator-owned drop-in'; fi
grep -Fx '# operator file' "$boot"
rm "$boot"
run start
[[ -f $fixture/active ]]
run stop
[[ ! -f $fixture/active ]]
run restart
[[ -f $fixture/active ]]
run status
run logs
[[ $(< "$fixture/journalctl") == '--user --no-pager -n 100 --follow --unit parcel.service' ]]
: > "$fixture/parcel.service.failed"
run reset-failed
[[ ! -f $fixture/parcel.service.failed && -f $fixture/unrelated.failed ]]
run stop
[[ ! -f $fixture/active ]]

entry=parcel.target
mechanism=native
definition=$native_unit
members=(
    parcel-web.service parcel-worker.service parcel-schedule.timer
    parcel-schedule.service parcel-release-check.service
)
run start
[[ -f $fixture/active ]]
run stop
[[ ! -f $fixture/active ]]
run enable
run enable
[[ -L $native_link && ! -f $fixture/active ]]
touch "$fixture/fail-reload"
if run disable > "$fixture/output" 2>&1; then die 'Ignored native target reload failure'; fi
[[ -L $native_link ]]
grep -F 'systemctl --user daemon-reload' "$fixture/output"
run restart
[[ -f $fixture/active && -f $fixture/web-restarted && -f $fixture/worker-restarted && -f $fixture/timer-active ]]
[[ ! -f $fixture/parcel-schedule.service.started ]]
run disable
run disable
[[ ! -L $native_link && -f $fixture/active ]]
ln -s ../parcel.target "$operator_link"
if run disable > "$fixture/output" 2>&1; then die 'Ignored operator native startup policy'; fi
[[ -L $operator_link && ! -e $native_link && -f $fixture/active ]]
grep -F 'department.target' "$fixture/output"
touch "$fixture/fail-reload"
if run disable > "$fixture/output" 2>&1; then die 'Ignored failed reload with operator policy'; fi
[[ $(readlink "$operator_link") == ../parcel.target && ! -e $native_link ]]
grep -F 'systemctl --user daemon-reload' "$fixture/output"
touch "$fixture/fail-reload"
if run enable > "$fixture/output" 2>&1; then die 'Ignored native target enable reload failure'; fi
[[ $(readlink "$operator_link") == ../parcel.target && ! -e $native_link && -f $fixture/active ]]
grep -F 'systemctl --user daemon-reload' "$fixture/output"
run enable
touch "$fixture/fail-reload"
if run disable > "$fixture/output" 2>&1; then die 'Ignored failed reload with both boot links'; fi
[[ $(readlink "$operator_link") == ../parcel.target && -L $native_link ]]
if run disable > "$fixture/output" 2>&1; then die 'Ignored operator policy after dropping default enablement'; fi
[[ -L $operator_link && ! -e $native_link ]]
run status
: > "$fixture/journalctl"
run logs
expected_logs=(
    --user --no-pager -n 100 --follow
    --unit parcel.target --unit parcel-web.service --unit parcel-worker.service
    --unit parcel-schedule.timer --unit parcel-schedule.service --unit parcel-release-check.service
)
[[ $(< "$fixture/journalctl") == "${expected_logs[*]}" ]]
for unit in parcel.target "${members[@]}"; do touch "$fixture/$unit.failed"; done
run reset-failed
for unit in parcel.target "${members[@]}"; do
    [[ ! -e $fixture/$unit.failed ]] || die "Failure state was not reset for $unit"
done
[[ -f $fixture/unrelated.failed ]]
: > "$fixture/systemctl"
run daemon-reload
[[ $(< "$fixture/systemctl") == '--user daemon-reload' ]]

CONTRACT_SYSTEMD_USER_CONFIG_DIR=$fixture/native
CONTRACT_SYSTEMD_SYSTEM_ROOT=$fixture/system
user=$CONTRACT_SYSTEMD_USER_CONFIG_DIR
vendor=$CONTRACT_SYSTEMD_SYSTEM_ROOT/usr/lib/systemd/user
exact=parcel-stage-web.service.d
prefix=parcel-stage-.service.d
shared=parcel-.service.d
mkdir -p "$user"/{"$exact","$prefix","$shared",service.d} "$vendor/$exact"
touch "$user/$exact"/{.hidden,40}.conf "$user/$prefix"/{30,40}.conf \
    "$user/$shared"/{20,30}.conf "$vendor/$exact"/{10,20}.conf "$user/service.d"/{10,50}.conf
touch "$vendor/$exact/60.conf"
ln -s /dev/null "$user/$prefix/60.conf"
contract_systemd_dropins parcel-stage-web.service files
expected=("$vendor/$exact/10.conf" "$user/$shared/20.conf" "$user/$prefix/30.conf"
    "$user/$exact/40.conf" "$user/service.d/50.conf")
[[ ${files[*]} == "${expected[*]}" ]] || die "Unexpected drop-ins: ${files[*]}"
check_dropin_output() {
    local -a "$1"
    local -n output=$1
    output=(stale)
    contract_systemd_dropins parcel-stage-web.service "$1"
    [[ ${output[*]} == "${expected[*]}" ]] || die "Unexpected drop-ins for $1: ${output[*]}"
}
for array in dirs selected roots unit file _systemd_result _cs_dirs; do
    check_dropin_output "$array"
done
for type in target timer service; do
    mkdir -p "$user/parcel-.$type.d"
    touch "$user/parcel-.$type.d/01.conf"
    contract_systemd_dropins "parcel-stage.$type" files
    [[ ${files[0]} == "$user/parcel-.$type.d/01.conf" ]]
done

cat > "$user/$shared/20.conf" <<'CONF'
[Unit]
ExecStart=irrelevant
[Service]
# EnvironmentFile=ignored
; ExecStart=ignored
EnvironmentFile = \
    # skip this comment
    /shared.env
ExecStart=/shared
CONF
printf '[Service]\nExecStart=\nExecStart=/exact\n' > "$user/$exact/40.conf"
printf '[Service]\nEnvironmentFile=/global\n' > "$user/service.d/50.conf"
if IFS=, contract_systemd_reject_prefix_values parcel-stage-web.service Service EnvironmentFile ExecStart 2>"$fixture/error"; then
    die 'Accepted shared environment'
fi
grep -F "$user/$shared/20.conf" "$fixture/error"
printf 'EnvironmentFile= \nEnvironmentFile=/exact.env\n' >> "$user/$exact/40.conf"
contract_systemd_reject_prefix_values parcel-stage-web.service Service EnvironmentFile ExecStart
printf '[Install]\nAlso=parcel.service\nWantedBy=default.target\n' >> "$user/$shared/20.conf"
contract_systemd_reject_prefix_values parcel-stage-web.service Install "WantedBy Also"
contract_systemd_reject_prefix_values parcel-stage-web.service Install ''
if contract_systemd_reject_prefix_values parcel-stage-web.service Install 2>"$fixture/error"; then
    die 'Accepted inherited install policy'
fi
grep -Fx 'Inherited [Install] Also from prefix drop-ins.' "$fixture/error"
grep -Fx 'Inherited [Install] WantedBy from prefix drop-ins.' "$fixture/error"
(
    sort() { return 1; }
    if contract_systemd_reject_prefix_values parcel-stage-web.service Service ExecStart; then
        die "Ignored failed drop-in sort"
    fi
)
(
    find() { return 1; }
    if contract_systemd_reject_prefix_values parcel-stage-web.service Service ExecStart; then
        die "Ignored failed drop-in search"
    fi
)

printf '%s\n' '  4 parcel.target start waiting' '5 parcel-stage-canary.service stop running' > "$fixture/jobs"
members=(parcel-stage.target parcel-stage.service)
contract_systemd_check_pending_jobs "${members[@]}"
printf '%s\n' '  6 parcel-stage.service start waiting' '7 parcel-stage.target stop running' >> "$fixture/jobs"
if IFS=$'\n\t' contract_systemd_check_pending_jobs "${members[@]}" 2>"$fixture/error"; then die 'Missed member jobs'; fi
grep -F '6 parcel-stage.service start waiting' "$fixture/error"
grep -F '7 parcel-stage.target stop running' "$fixture/error"
if grep -Eq 'canary|parcel\.target' "$fixture/error"; then die 'Reported sibling jobs'; fi
status=0
jobs_status=42 contract_systemd_check_pending_jobs "${members[@]}" || status=$?
[[ $status == 42 ]]
echo 'Shared systemd tests passed.'
