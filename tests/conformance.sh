#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=contract-path.bash
source "$(dirname -- "${BASH_SOURCE[0]}")/contract-path.bash"
export fixture_contract=$contract
sandbox=$(mktemp -d)
trap 'rm -rf -- "$sandbox"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

git init -qb release "$sandbox/source"
git -C "$sandbox/source" -c user.name=Fixture -c user.email=fixture@example.test commit -qm old --allow-empty
contract_sha=$(git -C "$sandbox/source" rev-parse HEAD)
git -C "$sandbox/source" -c user.name=Fixture -c user.email=fixture@example.test commit -qm tip --allow-empty

cat > "$sandbox/Makefile" <<'MAKE'
ifeq ($(fixture_fault),dry-run)
side_effect := $(shell touch "$$fixture_host/dry-run-mutated")
endif

operations := repo-clone test install uninstall repo-clean members help daemon-reload enable disable start stop restart status logs reset-failed
targets := $(operations) build rebuild
.PHONY: $(targets)
ifneq ($(fixture_fault),env-as)
unexport AS
endif
ifeq ($(origin AS),command line)
ifeq ($(value AS),)
$(error Omit AS to select the default deployment instance)
endif
ifeq ($(fixture_fault),named-dry-run)
side_effect := $(shell touch "$$fixture_host/dry-run-mutated")
endif
shared := $(filter repo-clone repo-clean daemon-reload help test build,$(MAKECMDGOALS))
ifneq ($(filter install,$(MAKECMDGOALS)),)
shared := $(filter-out build,$(shared))
endif
ifneq ($(fixture_fault),accept-shared)
ifeq ($(MAKECMDGOALS),)
$(error AS requires an instance target)
endif
ifneq ($(shared),)
$(error AS cannot select shared targets)
endif
endif
$(targets): private override export AS := $(value AS)
endif
ifneq ($(filter install,$(MAKECMDGOALS)),)
build: install
else
build:
	bash operate build "" "" "$(REBUILD)"
endif
$(operations):
	bash operate $@ "$(COMMIT)" "$(GENERATION)" "$(REBUILD)"
rebuild:
	bash operate rebuild "" "" "" "$(foreach option,COMMIT GENERATION REBUILD,$(if $(filter-out undefined,$(origin $(option))),$(option)))"
MAKE

cat > "$sandbox/operate" <<'OPERATE'
set -euo pipefail
for module in instance checkout generations quadlet-settings members systemd help; do
    source "$fixture_contract/$module.sh"
done
cd -- "$fixture_host"
if [[ $fixture_fault == accept-collision && ${AS-} == foo-worker ]]; then exit 0; fi
if [[ $fixture_fault == accept-invalid && ${AS-} == Bad ]]; then exit 0; fi
if [[ $fixture_fault == accept-shared && $1 == help && -n ${AS-} ]]; then exit 0; fi
case $1 in
    build|repo-clean|repo-clone|daemon-reload|help|test) contract_instance_reject "$1" ;;
    *) contract_instance_resolve parcel web worker schedule ;;
esac
instance=${contract_instance:-parcel}
entry=$instance.target
members=("$instance-web.service" "$instance-worker.service" "$instance-schedule.timer")
runtime=$instance.runtime
case $1 in
    build|repo-clean) contract_lock shared.lock ;;
    help|test|repo-clone|daemon-reload) ;;
    *) contract_lock "$instance.lock" ;;
esac
names=(localhost/parcel-web localhost/parcel-worker)

log_call() {
    {
        printf '%s' "$1"
        shift
        printf ' %q' "$@"
        printf '\n'
    } >> "$fixture_calls"
}
systemctl() {
    log_call systemctl "$@"
    shift
    case "$1" in
        daemon-reload) ;;
        --no-reload) mkdir -p units/default.target.wants; ln -s "../$entry" "units/default.target.wants/$entry" ;;
        is-enabled)
            if [[ -L units/default.target.wants/$entry ]]; then echo enabled; else echo disabled; return 1; fi ;;
        show)
            if [[ $3 == --property=ActiveState,UnitFileState ]]; then
                state=disabled
                if [[ -L units/default.target.wants/$entry ]]; then state=enabled; fi
                printf 'ActiveState=%s\nUnitFileState=%s\n' "$(cat "$runtime")" "$state"
            elif [[ -L units/default.target.wants/$entry ]]; then
                printf 'default.target\n'
            fi ;;
        start|restart)
            if [[ $1 == restart && $fixture_operation != restart && $fixture_fault == restart-leaves-failed ]]; then
                echo failed > "$runtime"
            else
                echo active > "$runtime"
            fi ;;
        stop) echo inactive > "$runtime" ;;
        --no-pager) [[ "$(cat "$runtime")" == active ]] ;;
        reset-failed) ;;
        *) return 64 ;;
    esac
}
journalctl() { log_call journalctl "$@"; }
podman() {
    case "$1 $2" in
        'image exists') [[ -f "images/${3#localhost/}" ]] ;;
        'image inspect') cat "images/${5#localhost/}" ;;
        'tag '*) printf '%s\n' "$2" > "images/${3#localhost/}" ;;
        'untag '*) [[ $(cat "images/${3#localhost/}") == "$2" ]]; rm -- "images/${3#localhost/}" ;;
        'ps --all') ;;
        *) return 64 ;;
    esac
}
build_images() {
    shift
    local tag count
    for tag; do
        read -r count < builds
        echo "$((count + 1))" > builds
        printf '%064x\n' "$((count + 1))" > "images/${tag#localhost/}"
    done
}
prepare() {
    local sha
    contract_clean_source "$fixture_checkout" Parcel
    sha=$(git -C "$fixture_checkout" rev-parse HEAD)
    contract_prepare_images "$sha" "$1" generations podman build_images no "${names[@]}"
}
restart_entry() {
    contract_systemd restart "$entry" native "$fixture_host/units/$entry" "${members[@]}"
}

if [[ $instance != parcel && $1 == restart ]]; then
    case $fixture_fault in
        sibling-definition) echo corrupt >> units/parcel.target ;;
        sibling-runtime) echo inactive > parcel.runtime ;;
        sibling-boot) ln -s ../parcel.target units/default.target.wants/parcel.target ;;
    esac
fi
fixture_operation=$1
action=$fixture_operation
case $action in
    install|rebuild)
        unsafe=${UNSAFE-0} restart=${RESTART-0}
        if [[ $unsafe != 0 && $unsafe != 1 ]]; then
            printf 'UNSAFE must be 0 or 1.\n' >&2
            exit 1
        fi
        if [[ $restart != 0 && $restart != 1 ]]; then
            printf 'RESTART must be 0 or 1.\n' >&2
            exit 1
        fi
        if [[ $unsafe == 0 && $(< "$runtime") == active && $fixture_fault != unsafe-by-default ]]; then
            printf 'Stop the deployment before %s.\n' "$action" >&2
            exit 1
        fi
        sha=$2 generation=$3 force=${4:-0}
        if [[ $action == rebuild ]]; then
            if [[ ${5// /} ]]; then
                if [[ $fixture_fault == rejected-option-mutates ]]; then touch images/rejected-option; fi
                printf 'rebuild rejects supplied options: %s.\n' "$5" >&2
                exit 1
            fi
            if [[ ! -f units/$entry ]]; then
                printf 'rebuild requires an existing registration.\n' >&2
                exit 1
            fi
            sha=$(sed -nE 's/^# Image=[^:]+:([0-9a-f]{40})(-[0-9]+)? .*/\1/p' "units/$entry" | sort -u)
            [[ $sha =~ ^[0-9a-f]{40}$ ]]
            if [[ $fixture_fault == rebuild-branch-tip ]]; then
                sha=$(git --git-dir="$fixture_remote" rev-parse release)
            fi
            if [[ $fixture_fault == rebuild-hidden-git-error ]]; then
                printf 'Using remote %s\n' "$fixture_remote" >&2
                git() {
                    command git "$@" 2>/dev/null || {
                        printf 'fatal: Check GitHub SSH access and retry.\n' >&2
                        return 1
                    }
                }
            fi
            force=1
        fi
        if [[ -n $generation ]]; then
            if ! contract_select_generation "$sha" "$generation" "$force" generations podman "${names[@]}"; then
                if [[ $restart == 1 && $fixture_fault == restart-after-failure ]]; then restart_entry; fi
                exit 1
            fi
        else
            contract_lock shared.lock shared_fd
            if [[ ! -d $fixture_checkout ]]; then git clone -q "$fixture_remote" "$fixture_checkout"; fi
            git -C "$fixture_checkout" fetch -q --prune origin
            contract_remote_contains "$fixture_checkout" "$sha"
            git -C "$fixture_checkout" checkout -q --detach "$sha"
            prepare "$force"
            contract_unlock "$shared_fd"
        fi
        if [[ $restart == 1 && $fixture_fault == restart-before-registration ]]; then restart_entry; fi
        mkdir -p units quadlets
        {
            for index in "${!contract_images[@]}"; do
                id=${contract_image_ids[index]}
                if [[ $action == rebuild && $fixture_fault == rebuild-wrong-pin ]]; then
                    printf -v id '%064d' 999
                fi
                printf '# Image=%s %s\n' "${contract_images[index]}" "$id"
            done
            printf '[Unit]\nDescription=Parcel\n'
        } > "units/$entry"
        printf '[Timer]\nOnCalendar=daily\n' > "units/$instance-schedule.timer"
        printf '[Container]\nImage=%s\n' "${contract_images[0]}" > "quadlets/$instance-web.container"
        printf '[Container]\nImage=%s\n' "${contract_images[1]}" > "quadlets/$instance-worker.container"
        systemctl --user daemon-reload
        if [[ $restart == 1 && $fixture_fault != restart-before-registration ]]; then restart_entry; fi ;;
    uninstall)
        if [[ ${UNSAFE-0} != 0 || ${RESTART-0} != 0 || $(< "$runtime") == active ]]; then exit 1; fi
        rm -- "units/$entry" "units/$instance-schedule.timer" "quadlets/$instance-web.container" "quadlets/$instance-worker.container"
        if [[ $fixture_fault == remove-record ]]; then rm -- generations/*/0; fi
        if [[ $fixture_fault == remove-image ]]; then rm -- images/*:"$fixture_pin"; fi
        systemctl --user daemon-reload ;;
    build) prepare "${4:-0}" ;;
    repo-clean) rm -rf -- "$fixture_checkout" ;;
    members) contract_members podman "units/$entry" "quadlets/$instance-web.container" "quadlets/$instance-worker.container" "units/$instance-schedule.timer" ;;
    help)
        contract_help_width width
        for group in Release Service 'Application & Data' Options Development; do
            printf '%s\n' "$group"
            case "$group" in
                Release) contract_help_entry "$width" rebuild 'Build and register the installed source revision' ;;
                Options)
                    if [[ $fixture_fault != missing-as ]]; then contract_help_entry "$width" "AS=<name>" "Select a deployment instance"; fi
                    contract_help_entry "$width" 'UNSAFE=0|1' 'Permit live changes (default 0)'
                    contract_help_entry "$width" 'RESTART=0|1' 'Restart after success (default 0)' ;;
                Development) contract_help_entry "$width" test 'Check the Quadlet Makefile contract' ;;
            esac
        done ;;
    enable|disable)
        contract_systemd "$action" "$entry" native "$fixture_host/units/$entry" "${members[@]}"
        if [[ $action == enable && $fixture_fault == boot-runtime ]]; then echo active > "$runtime"; fi ;;
    *)
        case "$fixture_fault:$action" in
            status-members:status) systemctl --user --no-pager status "$entry" "${members[@]}" ;;
            reset-entry:reset-failed) contract_systemd "$action" "$entry" native "$fixture_host/units/$entry" ;;
            *) contract_systemd "$action" "$entry" native "$fixture_host/units/$entry" "${members[@]}" ;;
        esac ;;
esac
OPERATE

# shellcheck source=../quadlet-makefiles/contract/conformance.sh
source "$fixture_contract/conformance.sh"
contract_make() {
    printf '%s\n' "$*" >> "$contract_fixture/make.calls"
    make --no-print-directory -C "$project" "$@"
}
contract_snapshot() (
    cd -- "$project"
    find . -printf '%P\t%y\t%m\t%l\n' | LC_ALL=C sort
    find . -type f -exec sha256sum -- {} + | LC_ALL=C sort
)
contract_runtime_state() { cat "$fixture_host/parcel${1:+-$1}.runtime"; }
contract_stored_image_id() {
    local stored
    read -r stored < "$fixture_host/images/${1#localhost/}" || return
    printf '%s\n' "$stored"
}
contract_boot_state() {
    local entry=$contract_entry
    if [[ -n $1 ]]; then entry=$contract_as_entry; fi
    if [[ -L $fixture_host/units/default.target.wants/$entry ]]; then
        echo enabled
    else
        echo disabled
    fi
}

setup_fixture() {
    export fixture_fault=$1 fixture_pin=$contract_sha
    project=$sandbox/$1/project
    contract_fixture=$sandbox/$1/observations
    contract_checkout=$project/application
    contract_remote=$project/remote.git
    contract_host_log=$sandbox/$1/host.log
    contract_entry=parcel.target
    contract_members=(parcel-web.service parcel-worker.service parcel-schedule.timer)
    export fixture_host=$project/host fixture_calls=$contract_host_log fixture_checkout=$contract_checkout fixture_remote=$contract_remote
    export CONTRACT_QUADLET_CONFIG_DIR=$fixture_host/quadlets
    export CONTRACT_QUADLET_SYSTEM_ROOT=$project/system
    export XDG_RUNTIME_DIR=$project/runtime
    export CONTRACT_QUADLET_PODMAN_MAJOR=6
    contract_definitions=(
        "$fixture_host/quadlets/parcel-web.container"
        "$fixture_host/quadlets/parcel-worker.container"
        "$fixture_host/units/$contract_entry"
        "$fixture_host/units/parcel-schedule.timer"
    )
    local named=parcel-${contract_as_name:-staging}
    contract_as_entry=$named.target
    contract_as_members=("$named-web.service" "$named-worker.service" "$named-schedule.timer")
    contract_as_definitions=(
        "$fixture_host/quadlets/$named-web.container"
        "$fixture_host/quadlets/$named-worker.container"
        "$fixture_host/units/$contract_as_entry"
        "$fixture_host/units/$named-schedule.timer"
    )
    contract_image_names=(localhost/parcel-web localhost/parcel-worker '' '')
    mkdir -p -- "$contract_fixture" "$fixture_host/images"
    cp -- "$sandbox/Makefile" "$sandbox/operate" "$project"
    git clone -q --bare "$sandbox/source" "$contract_remote"
    printf 'inactive\n' > "$fixture_host/parcel.runtime"
    printf 'inactive\n' > "$fixture_host/$named.runtime"
    printf '0\n' > "$fixture_host/builds"
    : > "$contract_host_log"
}

setup_fixture good
if make -n -C "$project" install AS= > /dev/null 2>&1; then
    printf "Make accepted empty AS= during a dry run.\n" >&2
    exit 1
fi
contract_conformance
cat > "$sandbox/expected-make.calls" <<EXPECTED
-n install
-n install AS=staging
help
install AS=
install AS=default
install AS=Bad
install AS=a_b
install AS=-a
install AS=a--b
install AS=\$(shell true)
install AS=network
install AS=foo-release-check
install AS=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
install AS=web
install AS=foo-web
install AS=worker
install AS=foo-worker
install AS=schedule
install AS=foo-schedule
repo-clone AS=staging
repo-clean AS=staging
build AS=staging
daemon-reload AS=staging
help AS=staging
test AS=staging
AS=staging
repo-clean install AS=staging
rebuild RESTART=1
install COMMIT=$contract_sha
build
build REBUILD=1
install COMMIT=$contract_sha
-j build install COMMIT=$contract_sha REBUILD=1
build
repo-clean
install COMMIT=$contract_sha GENERATION=0
members
rebuild COMMIT=$contract_sha
rebuild GENERATION=0
rebuild REBUILD=0
rebuild COMMIT=
rebuild GENERATION=
rebuild REBUILD=
rebuild RESTART=1
rebuild UNSAFE=0 RESTART=0
help
daemon-reload
enable
enable
start
disable
disable
restart
status
logs
reset-failed
uninstall
install COMMIT=$contract_sha GENERATION=0
install COMMIT=$contract_sha GENERATION=0 UNSAFE=0
install COMMIT=$contract_sha GENERATION=0 UNSAFE=1 RESTART=0
rebuild
rebuild UNSAFE=0
rebuild UNSAFE=1 RESTART=0
stop
install COMMIT=$contract_sha GENERATION=0 UNSAFE=2
rebuild UNSAFE=2
install COMMIT=$contract_sha GENERATION=0 UNSAFE=
rebuild UNSAFE=
uninstall UNSAFE=1
install COMMIT=$contract_sha GENERATION=0 RESTART=2
rebuild RESTART=2
install COMMIT=$contract_sha GENERATION=0 RESTART=
rebuild RESTART=
uninstall RESTART=1
install COMMIT=$contract_sha GENERATION=999 RESTART=1
install COMMIT=$contract_sha GENERATION=0 RESTART=1
install COMMIT=$contract_sha GENERATION=0 UNSAFE=1 RESTART=1
stop
rebuild RESTART=1
rebuild UNSAFE=1 RESTART=1
stop
repo-clean
start
install COMMIT=$contract_sha GENERATION=0 AS=staging
members AS=staging
-j build install COMMIT=$contract_sha REBUILD=1 AS=staging
enable AS=staging
enable AS=staging
disable AS=staging
disable AS=staging
start AS=staging
restart AS=staging
status AS=staging
logs AS=staging
reset-failed AS=staging
uninstall AS=staging
install COMMIT=$contract_sha GENERATION=0 AS=staging
install COMMIT=$contract_sha GENERATION=0 UNSAFE=0 AS=staging
install COMMIT=$contract_sha GENERATION=0 UNSAFE=1 RESTART=0 AS=staging
rebuild AS=staging
rebuild UNSAFE=0 AS=staging
rebuild UNSAFE=1 RESTART=0 AS=staging
install COMMIT=$contract_sha GENERATION=0 UNSAFE=1 RESTART=1 AS=staging
rebuild UNSAFE=1 RESTART=1 AS=staging
stop AS=staging
rebuild AS=staging
uninstall AS=staging
stop
clone
clean
check-contract
image-prune
EXPECTED
diff -u -- <(LC_ALL=C sort "$sandbox/expected-make.calls") <(LC_ALL=C sort "$contract_fixture/make.calls")

expect_rejected() {
    local fault=$1 diagnostic=$2
    setup_fixture "$fault"
    # Earlier host traffic must never satisfy a later target's assertion.
    {
        printf 'systemctl --user --no-pager status parcel.target\n'
        printf 'systemctl --user reset-failed parcel.target parcel-web.service parcel-worker.service parcel-schedule.timer\n'
    } > "$contract_host_log"
    if contract_conformance > "$contract_fixture/failure" 2>&1; then
        printf 'Fixture fault %s was accepted.\n' "$fault" >&2
        exit 1
    fi
    if ! grep -Fq -- "$diagnostic" "$contract_fixture/failure"; then
        cat -- "$contract_fixture/failure" >&2
        exit 1
    fi
}

expect_rejected named-dry-run 'Dry-run install AS=staging changed deployment fixture state.'
expect_rejected accept-collision 'should fail: install AS=foo-worker'
expect_rejected env-as 'Environment AS=as broke help'
expect_rejected accept-invalid 'should fail: install AS=Bad'
expect_rejected accept-shared 'should fail: help AS=staging'
expect_rejected missing-as "Help omitted AS under Options."
expect_rejected dry-run 'Dry-run install changed deployment fixture state.'
expect_rejected rejected-option-mutates '(rejected) changed deployment fixture state.'
expect_rejected rebuild-hidden-git-error 'Rebuild did not surface the Git error for'
expect_rejected rebuild-branch-tip 'Rebuild did not recreate the application checkout at the installed source revision.'
expect_rejected rebuild-wrong-pin 'Pinned image ID did not match the stored image for'
expect_rejected boot-runtime 'enable on attempt 1 changed runtime state'
expect_rejected status-members 'status did not make the expected host call'
expect_rejected reset-entry 'reset-failed did not make the expected host call'
expect_rejected unsafe-by-default 'Make accepted a request that should fail: install'
expect_rejected restart-after-failure 'GENERATION=999 RESTART=1 (rejected) changed runtime state.'
expect_rejected restart-before-registration 'Expected restart after the registration reload: install'
expect_rejected restart-leaves-failed 'Expected a running deployment after restart: install'
contract_as_name=qa-parcel
expect_rejected sibling-definition 'changed default definitions'
expect_rejected sibling-boot 'changed default boot policy'
expect_rejected sibling-runtime 'changed default runtime'
expect_rejected remove-image 'changed shared images'
expect_rejected remove-record 'changed shared generation records'
printf 'Consumer conformance tests passed.\n'
