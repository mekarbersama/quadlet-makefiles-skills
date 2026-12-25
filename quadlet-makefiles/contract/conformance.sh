# shellcheck shell=bash

# Run this against a fresh, stopped, disposable deployment.
#
# - contract_make ARGS... invokes GNU Make in the consumer deployment checkout.
# - contract_fixture names a writable directory for assertion artifacts.
# - contract_checkout names the initially absent application checkout.
# - contract_remote names a local Git remote that the suite can rename.
# - contract_sha is a published pin that differs from the release branch tip.
# - contract_definitions and contract_image_names are parallel arrays of
#   installed definition paths and image names without tags. Include the entry
#   definition with the pinned image inventory. Use an empty name for a
#   definition without an application Image= line. Rebuilds in the fixture
#   must produce distinct image IDs.
# - contract_entry names the entry unit. contract_members lists the remaining
#   deployment members in order, including units without registered images.
# - contract_as_name defaults to staging. Set contract_as_entry,
#   contract_as_members and contract_as_definitions for that named instance,
#   with definitions parallel to the same contract_image_names array.
# - contract_host_log is an initialized file where systemctl and journalctl
#   doubles append the executable name followed by each argument rendered with
#   Bash %q. The journal double must return immediately when asked to follow.
# - contract_snapshot prints a stable projection of the checkout, local image
#   store, deployment state and installed files, including boot and runtime
#   state. Include path existence and file contents or hashes. Exclude the
#   host log and conformance artifacts. Include stable per-record lines
#   containing <sha>/<generation> and the record contents or hash.
# - Both state hooks receive "" for default, or the instance name.
# - contract_boot_state prints enabled or disabled for startup at boot.
# - contract_runtime_state prints a stable projection of the managed units'
#   runtime state so the same running state compares equal after start or restart.
# - contract_stored_image_id REF prints the local image ID for a complete image
#   reference, with or without the sha256: prefix, and fails when it is absent.
#
# The observation functions must leave the fixture state unchanged.
contract_conformance() (
    local contract_as_name=${contract_as_name:-staging} instance_name=
    local index action unit name headings active stopped output=$contract_fixture/contract-output
    local -a units=("$contract_entry" "${contract_members[@]}") journal_args=()

    cp -- "$contract_host_log" "$contract_fixture/contract-host-before" || exit
    contract_snapshot > "$contract_fixture/contract-before" || exit
    contract_make -n install > "$output" || _contract_case_failure 'Dry-run install failed.'
    _contract_expect_unchanged_state 'Dry-run install'
    cmp -s -- "$contract_host_log" "$contract_fixture/contract-host-before" ||
        _contract_case_failure 'Dry-run install contacted the user manager or journal.'
    [[ ! -e $contract_checkout && ! -L $contract_checkout ]] ||
        _contract_case_failure 'Dry-run install created the application checkout.'
    _contract_check_as_options
    _contract_expect_rejected rebuild RESTART=1

    contract_make install "COMMIT=$contract_sha" || _contract_case_failure 'Pinned install failed.'
    [[ $(git -C "$contract_checkout" rev-parse HEAD) == "$contract_sha" ]] ||
        _contract_case_failure 'Install did not select the published pin.'
    _contract_expect_installed_generation 0
    for index in "${!contract_definitions[@]}"; do
        cp -- "${contract_definitions[index]}" "$contract_fixture/contract-installed-$index" || exit
    done

    _contract_with_offline_remote _contract_offline_build || exit
    contract_make install "COMMIT=$contract_sha" || _contract_case_failure 'Generation 1 install failed.'
    _contract_expect_installed_generation 1
    contract_make -j build install "COMMIT=$contract_sha" REBUILD=1 ||
        _contract_case_failure 'Parallel build and install failed.'
    _contract_expect_installed_generation 2
    contract_make build > "$output" || _contract_case_failure 'Build after parallel build and install failed.'
    for name in "${contract_image_names[@]}"; do
        [[ -n $name ]] || continue
        grep -Fxq -- "Reused $name:$contract_sha-2" "$output" ||
            _contract_case_failure 'Parallel build and install produced an unexpected latest generation.'
    done
    contract_make repo-clean || _contract_case_failure 'Cleanup failed.'
    [[ ! -e $contract_checkout && ! -L $contract_checkout ]] ||
        _contract_case_failure 'Cleanup left the application checkout.'
    _contract_with_offline_remote _contract_exact_install || exit

    contract_snapshot > "$contract_fixture/contract-before" || exit
    AS=as _contract_check_members "$output" "${units[@]}"
    _contract_expect_unchanged_state "Environment AS=as members"
    _contract_check_rebuild
    contract_make help > "$output" || _contract_case_failure 'Help failed.'
    headings=$(sed -nE 's/^[[:space:]]*(Release|Service|Application & Data|Options|Development):?[[:space:]]*$/\1/p' "$output") || exit
    [[ $headings == $'Release\nService\nApplication & Data\nOptions\nDevelopment' ]] ||
        _contract_case_failure 'Help did not print the five groups in order.'
    sed -n '/^[[:space:]]*Release:*[[:space:]]*$/,/^[[:space:]]*Service:*[[:space:]]*$/p' "$output" |
        grep -E '^[[:space:]]+rebuild([[:space:]]|$)' > /dev/null ||
        _contract_case_failure 'Help omitted rebuild under Release.'
    for name in UNSAFE RESTART AS; do
        sed -n '/^[[:space:]]*Options:*[[:space:]]*$/,/^[[:space:]]*Development:*[[:space:]]*$/p' "$output" |
            grep -E "^[[:space:]]+$name(=|[[:space:]]|$)" > /dev/null ||
            _contract_case_failure "Help omitted $name under Options."
    done
    if grep -Eq 'image-prune|DRY_RUN' "$output"; then
        _contract_case_failure 'Help listed a retired image-prune target or DRY_RUN option.'
    fi

    _contract_check_host_call daemon-reload systemctl --user daemon-reload
    _contract_check_boot_policy enable enabled
    stopped=$(contract_runtime_state "$instance_name") || exit
    _contract_check_host_call start systemctl --user start "$contract_entry"
    active=$(contract_runtime_state "$instance_name") || exit
    [[ $active != "$stopped" ]] || _contract_case_failure 'Start did not change the stopped runtime state.'
    _contract_check_boot_policy disable disabled
    _contract_check_host_call restart systemctl --user restart "$contract_entry"
    _contract_check_host_call status systemctl --user status "$contract_entry"
    for unit in "${units[@]}"; do journal_args+=(--unit "$unit"); done
    _contract_check_host_call logs journalctl --user --no-pager -n 100 --follow "${journal_args[@]}"
    _contract_check_host_call reset-failed systemctl --user reset-failed "${units[@]}"
    _contract_check_live_registration 4
    _contract_check_host_call stop systemctl --user stop "$contract_entry"
    _contract_check_unsafe_options
    _contract_check_restart_options "$active"

    contract_make repo-clean || _contract_case_failure 'Cleanup before named install failed.'
    _contract_check_host_call start systemctl --user start "$contract_entry"
    _contract_check_named "$active"
    _contract_check_host_call stop systemctl --user stop "$contract_entry"

    for action in clone clean check-contract image-prune; do
        if LC_ALL=C contract_make "$action" > "$output" 2>&1; then
            _contract_case_failure "Retired Make target still exists: $action."
        fi
        grep -Fq -- "No rule to make target '$action'." "$output" ||
            _contract_case_failure "Make did not reject the retired target $action as unknown."
    done
    printf 'Public production contract passed for %s.\n' "$contract_entry"
)

# Keep the existing release history intact while allowing a successful build
# to append one generation. The snapshot can also contain unrelated state.
_contract_shared_records() {
    local generation
    contract_snapshot > "$contract_fixture/contract-shared" || exit
    for ((generation=0; generation<=$1; generation++)); do
        grep -E "$contract_sha/$generation([^0-9]|$)" "$contract_fixture/contract-shared" ||
            _contract_case_failure "Snapshot omitted or changed shared generation records for $contract_sha/$generation."
    done
}

_contract_shared_images() {
    local generation tag image id
    for ((generation=0; generation<=$1; generation++)); do
        tag=$contract_sha
        if ((generation)); then tag+=-$generation; fi
        for image in "${contract_image_names[@]}"; do
            [[ -n $image ]] || continue
            id=$(contract_stored_image_id "$image:$tag") ||
                _contract_case_failure "Missing or changed shared images at $image:$tag."
            printf '%s\n' "$id"
        done
    done
}

_contract_make_instance() {
    if [[ -z $instance_name ]]; then
        contract_make "$@"
        return
    fi

    local result=0 before action="$* AS=$instance_name"
    before=$(wc -l < "$contract_host_log") || exit
    contract_make "$@" "AS=$instance_name" || result=$?
    _contract_check_sibling "$before" "$action"
    return "$result"
}

_contract_check_sibling() {
    local before=$1 action=$2
    sha256sum --check --status "$contract_fixture/contract-default" ||
        _contract_case_failure "$action changed default definitions."
    [[ $(contract_boot_state '') == "$default_boot" ]] ||
        _contract_case_failure "$action changed default boot policy."
    [[ $(contract_runtime_state '') == "$default_runtime" ]] ||
        _contract_case_failure "$action changed default runtime."
    if _contract_runtime_calls "$before" | tr ' ' '\n' | grep -Fx -f "$contract_fixture/contract-default-units" > /dev/null; then
        _contract_case_failure "$action requested a default runtime change."
    fi
    _contract_shared_records "$latest" > "$contract_fixture/contract-current" || exit
    cmp -s "$contract_fixture/contract-records" "$contract_fixture/contract-current" ||
        _contract_case_failure "$action changed shared generation records."
    _contract_shared_images "$latest" > "$contract_fixture/contract-current" || exit
    cmp -s "$contract_fixture/contract-images" "$contract_fixture/contract-current" ||
        _contract_case_failure "$action changed shared images."
}

_contract_check_named() {
    local default_boot default_runtime latest=6 active stopped unit path
    default_boot=$(contract_boot_state '') || exit
    default_runtime=$(contract_runtime_state '') || exit
    [[ $default_runtime == "$1" ]] || _contract_case_failure 'Default instance is not running.'
    sha256sum -- "${contract_definitions[@]}" > "$contract_fixture/contract-default" || exit
    printf '%s\n' "$contract_entry" "${contract_members[@]}" > "$contract_fixture/contract-default-units" || exit
    _contract_shared_records "$latest" > "$contract_fixture/contract-records" || exit
    _contract_shared_images "$latest" > "$contract_fixture/contract-images" || exit

    # Bind the same lifecycle assertions to the named fixture for this scope.
    local instance_name=$contract_as_name contract_entry=$contract_as_entry
    local -a contract_definitions=("${contract_as_definitions[@]}")
    local -a units=("$contract_entry" "${contract_as_members[@]}") journal_args=()
    (( ${#contract_definitions[@]} == ${#contract_image_names[@]} )) ||
        _contract_case_failure 'Expected contract_as_definitions parallel to contract_image_names.'
    _contract_with_offline_remote _contract_make_instance install "COMMIT=$contract_sha" GENERATION=0 ||
        _contract_case_failure "Offline exact install AS=$instance_name failed."
    [[ ! -e $contract_checkout && ! -L $contract_checkout ]] ||
        _contract_case_failure "Offline install AS=$instance_name recreated the application checkout."
    _contract_expect_installed_generation 0
    [[ $(contract_boot_state "$instance_name") == disabled ]] ||
        _contract_case_failure "Install AS=$instance_name did not start disabled at boot."
    _contract_check_members "$output" "${units[@]}"
    _contract_make_instance -j build install "COMMIT=$contract_sha" REBUILD=1 ||
        _contract_case_failure "Parallel build and install AS=$instance_name failed."
    _contract_expect_installed_generation 7
    _contract_check_boot_policy enable enabled
    _contract_check_boot_policy disable disabled
    stopped=$(contract_runtime_state "$instance_name") || exit
    _contract_check_host_call start systemctl --user start "$contract_entry"
    active=$(contract_runtime_state "$instance_name") || exit
    [[ $active != "$stopped" ]] || _contract_case_failure "Start AS=$instance_name did not change runtime state."
    _contract_check_host_call restart systemctl --user restart "$contract_entry"
    _contract_check_host_call status systemctl --user status "$contract_entry"
    for unit in "${units[@]}"; do journal_args+=(--unit "$unit"); done
    _contract_check_host_call logs journalctl --user --no-pager -n 100 --follow "${journal_args[@]}"
    _contract_check_host_call reset-failed systemctl --user reset-failed "${units[@]}"
    _contract_check_live_registration 8
    _contract_expect_restart "$active" install "COMMIT=$contract_sha" GENERATION=0 UNSAFE=1 RESTART=1
    _contract_expect_installed_generation 0
    _contract_expect_restart "$active" rebuild UNSAFE=1 RESTART=1
    _contract_expect_installed_generation 9
    _contract_check_host_call stop systemctl --user stop "$contract_entry"
    [[ $(contract_runtime_state "$instance_name") == "$stopped" ]] ||
        _contract_case_failure "Stop AS=$instance_name did not restore stopped runtime state."
    _contract_make_instance rebuild || _contract_case_failure "Rebuild AS=$instance_name failed."
    _contract_expect_installed_generation 10
    _contract_make_instance uninstall || _contract_case_failure "Uninstall AS=$instance_name failed."
    for path in "${contract_definitions[@]}"; do
        [[ ! -e $path && ! -L $path ]] || _contract_case_failure "Uninstall AS=$instance_name left $path."
    done
}

_contract_check_as_options() {
    local selector="AS=$contract_as_name" option member suffix app=${contract_entry%.*}
    contract_make -n install "$selector" > "$output" ||
        _contract_case_failure "Dry-run install $selector failed."
    _contract_expect_unchanged_state "Dry-run install $selector"
    cmp -s -- "$contract_host_log" "$contract_fixture/contract-host-before" ||
        _contract_case_failure "Dry-run install $selector contacted the user manager or journal."
    AS=as contract_make help > "$output" || _contract_case_failure 'Environment AS=as broke help.'
    _contract_expect_unchanged_state 'Environment AS=as help'

    for option in '' default Bad a_b -a a--b '$(shell true)' network foo-release-check \
        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; do
        _contract_expect_rejected_option install "AS=$option"
    done
    for member in "${contract_members[@]}"; do
        [[ $member == "$app"-?*.* ]] || continue
        suffix=${member#"$app"-}
        suffix=${suffix%.*}
        _contract_expect_rejected_option install "AS=$suffix"
        _contract_expect_rejected_option install "AS=foo-$suffix"
    done
    for option in repo-clone repo-clean build daemon-reload help test; do
        _contract_expect_rejected_option "$option" "$selector"
    done
    _contract_expect_rejected_option "$selector"
    _contract_expect_rejected_option repo-clean install "$selector"
}

_contract_expect_unchanged_state() {
    local action=$1
    contract_snapshot > "$contract_fixture/contract-after" || exit
    cmp -s -- "$contract_fixture/contract-before" "$contract_fixture/contract-after" ||
        _contract_case_failure "$action changed deployment fixture state."
}

_contract_expect_rejected() {
    local before output=$contract_fixture/contract-output runtime
    before=$(wc -l < "$contract_host_log") || exit
    runtime=$(contract_runtime_state "$instance_name") || exit
    if contract_make "$@" ${instance_name:+"AS=$instance_name"} > "$output" 2> "$contract_fixture/contract-error"; then
        _contract_case_failure "Make accepted a request that should fail: $*."
    fi
    if [[ -n $instance_name ]]; then _contract_check_sibling "$before" "$* AS=$instance_name"; fi
    _contract_expect_unchanged_runtime "$before" "$runtime" "$* (rejected)"
}

_contract_expect_rejected_option() {
    contract_snapshot > "$contract_fixture/contract-before" || exit
    _contract_expect_rejected "$@"
    _contract_expect_unchanged_state "$* (rejected)"
}

_contract_check_rebuild() {
    local old_ids new_ids option before runtime
    for option in "COMMIT=$contract_sha" GENERATION=0 REBUILD=0 COMMIT= GENERATION= REBUILD=; do
        _contract_expect_rejected_option rebuild "$option"
    done
    LC_ALL=C _contract_with_offline_remote _contract_expect_rejected rebuild RESTART=1 || exit
    # A progress message may name the remote even when the helper hides Git's error.
    grep '^fatal: ' "$contract_fixture/contract-error" | grep -F -- "$contract_remote" > /dev/null ||
        _contract_case_failure "Rebuild did not surface the Git error for $contract_remote."
    _contract_expect_original_registration 'Rejected rebuild'
    old_ids=$(_contract_registered_ids 0) || exit

    before=$(wc -l < "$contract_host_log") || exit
    runtime=$(contract_runtime_state "$instance_name") || exit
    contract_make rebuild UNSAFE=0 RESTART=0 || _contract_case_failure 'Rebuild failed.'
    _contract_expect_unchanged_runtime "$before" "$runtime" 'Rebuild with RESTART=0'
    [[ $(git -C "$contract_checkout" rev-parse HEAD) == "$contract_sha" ]] ||
        _contract_case_failure 'Rebuild did not recreate the application checkout at the installed source revision.'
    _contract_expect_installed_generation 3
    new_ids=$(_contract_registered_ids 3) || exit
    awk 'NR == FNR {previous[NR] = $0; next} $0 == previous[FNR] {exit 1}' \
        <(printf '%s\n' "$old_ids") <(printf '%s\n' "$new_ids") ||
        _contract_case_failure 'Rebuild did not update every pinned image ID.'
}

_contract_check_live_registration() {
    local before runtime generation action
    local -a args
    _contract_expect_rejected uninstall
    for action in install rebuild; do
        args=("$action")
        generation=$1
        if [[ $action == install ]]; then
            args+=("COMMIT=$contract_sha" GENERATION=0)
            generation=0
        fi
        _contract_expect_rejected "${args[@]}"
        _contract_expect_rejected "${args[@]}" UNSAFE=0

        before=$(wc -l < "$contract_host_log") || exit
        runtime=$(contract_runtime_state "$instance_name") || exit
        _contract_make_instance "${args[@]}" UNSAFE=1 RESTART=0 ||
            _contract_case_failure "Live $action with UNSAFE=1 failed."
        _contract_expect_installed_generation "$generation"
        _contract_expect_unchanged_runtime "$before" "$runtime" "Live $action with RESTART=0"
    done
}

_contract_check_unsafe_options() {
    local option
    for option in UNSAFE=2 UNSAFE=; do
        _contract_expect_rejected_option install "COMMIT=$contract_sha" GENERATION=0 "$option"
        _contract_expect_rejected_option rebuild "$option"
    done
    _contract_expect_rejected_option uninstall UNSAFE=1
}

_contract_check_restart_options() {
    local active=$1 option
    local -a install_args=(install "COMMIT=$contract_sha" GENERATION=0)
    for option in RESTART=2 RESTART=; do
        _contract_expect_rejected_option "${install_args[@]}" "$option"
        _contract_expect_rejected_option rebuild "$option"
    done
    _contract_expect_rejected_option uninstall RESTART=1
    _contract_expect_rejected install "COMMIT=$contract_sha" GENERATION=999 RESTART=1

    _contract_expect_restart "$active" "${install_args[@]}" RESTART=1
    _contract_expect_installed_generation 0
    _contract_expect_restart "$active" "${install_args[@]}" UNSAFE=1 RESTART=1
    _contract_expect_installed_generation 0
    _contract_check_host_call stop systemctl --user stop "$contract_entry"

    _contract_expect_restart "$active" rebuild RESTART=1
    _contract_expect_installed_generation 5
    _contract_expect_restart "$active" rebuild UNSAFE=1 RESTART=1
    _contract_expect_installed_generation 6
    _contract_check_host_call stop systemctl --user stop "$contract_entry"
}

_contract_expect_restart() {
    local active=$1 before expected current
    local -a registration_calls
    shift
    before=$(wc -l < "$contract_host_log") || exit
    _contract_make_instance "$@" || _contract_case_failure "Make failed with RESTART=1: $*."
    printf -v expected 'systemctl --user restart %q' "$contract_entry"
    [[ $(_contract_runtime_calls "$before") == "$expected" ]] ||
        _contract_case_failure "Expected one restart of the entry unit: $*."
    mapfile -t registration_calls < <(tail -n "+$((before + 1))" "$contract_host_log" |
        grep -E '^systemctl --user (daemon-reload|restart)( |$)')
    if ((${#registration_calls[@]} < 2)) || [[ ${registration_calls[-1]} != "$expected" ]]; then
        _contract_case_failure "Expected restart after the registration reload: $*."
    fi
    current=$(contract_runtime_state "$instance_name") || exit
    [[ $current == "$active" ]] ||
        _contract_case_failure "Expected a running deployment after restart: $*."
}

_contract_runtime_calls() {
    local before=$1
    tail -n "+$((before + 1))" "$contract_host_log" |
        grep -E '^systemctl (.* )?(--now|start|stop|restart|try-restart|reload-or-restart|reload-or-try-restart|kill|isolate)( |$)' || :
}

_contract_expect_unchanged_runtime() {
    local before=$1 runtime=$2 action=$3 current
    current=$(contract_runtime_state "$instance_name") || exit
    [[ $current == "$runtime" ]] || _contract_case_failure "$action changed runtime state."
    [[ -z $(_contract_runtime_calls "$before") ]] ||
        _contract_case_failure "$action requested a runtime change."
}

_contract_registered_ids() {
    local generation=$1 tag=$contract_sha name image id stored_id
    local -A checked=()
    if ((generation > 0)); then tag+=-$generation; fi
    for name in "${contract_image_names[@]}"; do
        [[ -n $name && ! ${checked[$name]+checked} ]] || continue
        checked[$name]=1
        image=$name:$tag
        id=$(awk -v pin="Image=$image" '$1 == "#" && $2 == pin && NF == 3 {print $3}' \
            "${contract_definitions[@]}") || exit
        [[ $id =~ ^[0-9a-f]{64}$ ]] ||
            _contract_case_failure "Expected one pinned image ID for $image."
        stored_id=$(contract_stored_image_id "$image") ||
            _contract_case_failure "Could not inspect the stored image ID for $image."
        [[ ${stored_id#sha256:} == "$id" ]] ||
            _contract_case_failure "Pinned image ID did not match the stored image for $image."
        printf '%s\n' "$id"
    done
}

_contract_check_members() {
    local output=$1 unit listed image name
    shift
    _contract_make_instance members > "$output" || _contract_case_failure 'Member inventory failed.'
    grep -Fxq $'UNIT\tACTIVE\tENABLEMENT\tPODMAN RESOURCE\tREGISTERED IMAGE\tOBSERVED IMAGE ID' "$output" ||
        _contract_case_failure 'Member inventory did not print the expected columns.'
    listed=$(awk -F '\t' 'NF == 6 {print $1}' "$output") || exit
    for unit; do
        grep -Fxq -- "$unit" <<< "$listed" ||
            _contract_case_failure "Member inventory omitted $unit."
    done
    for name in "${contract_image_names[@]}"; do
        [[ -n $name ]] || continue
        image=$name:$contract_sha
        awk -F '\t' -v image="$image" 'NF == 6 && $5 == image {found = 1} END {exit !found}' "$output" ||
            _contract_case_failure "Member inventory omitted registered image $image."
    done
}

_contract_check_host_call() {
    local action=$1 command=$2 expected args before actual
    shift 2
    printf -v args ' %q' "$@"
    expected=$command$args
    before=$(wc -l < "$contract_host_log") || exit
    _contract_make_instance "$action" || _contract_case_failure "Make target $action failed."
    if [[ $command == journalctl ]]; then
        actual=$(tail -n "+$((before + 1))" "$contract_host_log" | grep -E "^$command( |$)") || :
    else
        actual=$(tail -n "+$((before + 1))" "$contract_host_log" |
            grep -E "^$command (.* )?$action( |$)") || :
    fi
    if [[ $action == status ]]; then
        actual=${actual/#systemctl --user --no-pager status /systemctl --user status }
    fi
    [[ $actual == "$expected" ]] ||
        _contract_case_failure "$action did not make the expected host call: $expected."
}

_contract_check_boot_policy() {
    local action=$1 expected=$2 runtime before attempt boot
    runtime=$(contract_runtime_state "$instance_name") || exit
    for attempt in 1 2; do
        before=$(wc -l < "$contract_host_log") || exit
        _contract_make_instance "$action" || _contract_case_failure "Make target $action failed on attempt $attempt."
        boot=$(contract_boot_state "$instance_name") || exit
        [[ $boot == "$expected" ]] ||
            _contract_case_failure "$action did not leave boot policy $expected on attempt $attempt."
        _contract_expect_unchanged_runtime "$before" "$runtime" "$action on attempt $attempt"
    done
}

_contract_with_offline_remote() (
    local offline=$contract_remote.offline
    [[ ! -e $offline && ! -L $offline ]] ||
        _contract_case_failure "Offline remote path already exists: $offline"
    mv -T -- "$contract_remote" "$offline" || exit
    trap 'mv -T -- "$offline" "$contract_remote" || exit 1' EXIT
    "$@"
)

_contract_offline_build() {
    contract_make build || _contract_case_failure 'Offline build failed.'
    _contract_expect_original_registration 'Offline build'
    contract_make build REBUILD=1 || _contract_case_failure 'Offline forced build failed.'
    _contract_expect_original_registration 'Offline forced build'
}

_contract_exact_install() {
    contract_make install "COMMIT=$contract_sha" GENERATION=0 ||
        _contract_case_failure 'Exact install of generation 0 failed with the remote offline.'
    [[ ! -e $contract_checkout && ! -L $contract_checkout ]] ||
        _contract_case_failure 'Exact install recreated the application checkout.'
    _contract_expect_original_registration 'Exact generation 0 install'
}

_contract_expect_original_registration() {
    local action=$1 index
    for index in "${!contract_definitions[@]}"; do
        cmp -s -- "${contract_definitions[index]}" "$contract_fixture/contract-installed-$index" ||
            _contract_case_failure "$action did not preserve the generation 0 definition at ${contract_definitions[index]}."
    done
}

_contract_expect_installed_generation() {
    local generation=$1 index image tag=$contract_sha
    if ((generation > 0)); then tag+=-$generation; fi
    for index in "${!contract_definitions[@]}"; do
        [[ -f ${contract_definitions[index]} ]] ||
            _contract_case_failure "Missing installed definition at ${contract_definitions[index]}."
        [[ -n ${contract_image_names[index]} ]] || continue
        image=${contract_image_names[index]}:$tag
        grep -Fxq -- "Image=$image" "${contract_definitions[index]}" ||
            _contract_case_failure "Expected registration from $image."
    done
    if [[ -n $instance_name ]]; then
        _contract_registered_ids "$generation" > /dev/null || exit
        if ((generation > latest)); then
            latest=$generation
            _contract_shared_records "$latest" > "$contract_fixture/contract-records" || exit
            _contract_shared_images "$latest" > "$contract_fixture/contract-images" || exit
        fi
    fi
}

_contract_case_failure() {
    printf 'FAIL: %s\n' "$*" >&2
    exit 1
}
