# shellcheck shell=bash

contract_instance_resolve() {
    local app=$1 supplied=${AS+set} name=${AS-}
    unset AS
    if [[ -z $supplied ]]; then
        contract_instance=$app
        contract_instance_name=''
        return 0
    fi

    local LC_ALL=C
    if ! [ "$name" = "${name,,}" ] || [[ ! $name =~ ^[a-z0-9]+(-[a-z0-9]+)*$ ]]; then
        printf 'AS must contain lowercase letters or digits separated by single hyphens (got %q).\n' "$name" >&2
        return 1
    fi

    if [[ $name == default ]]; then
        printf 'Omit AS to select the default deployment instance.\n' >&2
        return 1
    fi

    shift
    local suffix
    local -a forbidden=(network volume pod image build artifact release-check "$@")
    # A name ending in api-v2 plus worker would shadow api-v2-worker.
    local member
    for member in "$@"; do
        for suffix in "$@"; do
            if [[ $member == *-"$suffix" ]]; then
                forbidden+=("${member%-"$suffix"}")
            fi
        done
    done

    for suffix in "${forbidden[@]}"; do
        if [[ $name == "$suffix" || $name == *-"$suffix" ]]; then
            printf 'AS=%s conflicts with reserved suffix %s.\n' "$name" "$suffix" >&2
            return 1
        fi
    done

    local stem
    for suffix in '' "$@"; do
        stem=$app-$name${suffix:+-$suffix}
        if (( ${#stem} > 55 )); then
            printf 'AS=%s makes unit stem %s longer than 55 bytes.\n' "$name" "$stem" >&2
            return 1
        fi
    done

    contract_instance=$app-$name
    contract_instance_name=$name
}

contract_instance_reject() {
    local supplied=${AS+set}
    unset AS
    if [[ $supplied ]]; then
        printf '%s is shared across deployment instances. Omit AS.\n' "$1" >&2
        return 1
    fi
}
