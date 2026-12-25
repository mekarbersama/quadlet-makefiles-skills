#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=contract-path.bash
source "$(dirname -- "${BASH_SOURCE[0]}")/contract-path.bash"
# shellcheck source=../quadlet-makefiles/contract/instance.sh
source "$contract/instance.sh"

unset AS
contract_instance_resolve parcel
[[ $contract_instance == parcel && -z $contract_instance_name && ! -v AS ]]

resolve() {
    local expected=$1
    shift
    export AS=$expected
    contract_instance_resolve parcel "$@"
    [[ $contract_instance == "parcel-$expected" && $contract_instance_name == "$expected" && ! -v AS ]]
}

resolve staging-canary2
resolve non-default

diagnostic=$(mktemp)
trap 'rm -f -- "$diagnostic"' EXIT

invalid() {
    export AS=$1
    shift
    contract_instance=parcel-old
    contract_instance_name=old
    if contract_instance_resolve parcel "$@" 2>"$diagnostic"; then
        printf 'Unexpected success for %s\n' "$contract_instance" >&2
        exit 1
    fi
    [[ ! -v AS && $contract_instance == parcel-old && $contract_instance_name == old ]]
    grep -q 'AS.*[.]$' "$diagnostic"
}

for bad in '' Bad a_b a.b 'a b' ' a' -a a- a--b '$(shell true)' é; do
    invalid "$bad"
done
(
    shopt -s nocasematch
    invalid Staging
    resolve staging
    shopt -q nocasematch
)
invalid default
grep -qi omit "$diagnostic"

for suffix in network volume pod image build artifact release-check worker api-job; do
    invalid "$suffix" worker api-job
    invalid "qa-$suffix" worker api-job
done
resolve reimage worker api-job

invalid api-v2 worker api-v2-worker
invalid qa-api-v2 api-v2-worker worker
resolve api worker api-v2-worker

# parcel- leaves 48 bytes, and -worker takes another seven.
printf -v base '%048d' 1
resolve "$base"
invalid "${base}0"
printf -v with_worker '%041d' 1
resolve "$with_worker" db worker
invalid "${with_worker}0" db worker
invalid "$with_worker" db 'workér'

unset AS
contract_instance_reject repo-clean
[[ ! -v AS ]]
for value in '' staging; do
    export AS=$value
    if contract_instance_reject repo-clean 2>"$diagnostic"; then
        exit 1
    fi
    [[ ! -v AS ]]
    grep -q repo-clean "$diagnostic"
    grep -q 'shared across deployment instances.*[.]$' "$diagnostic"
done

echo 'Shared instance tests passed.'
