#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=contract-path.bash
source "$(dirname -- "${BASH_SOURCE[0]}")/contract-path.bash"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
die() { printf '%s\n' "$*" >&2; exit 1; }
if [[ ! -f $contract/checkout.sh ]]; then
    die 'Shared checkout primitives are missing'
fi
source "$contract/checkout.sh"

assert_locked() {
    local status=0
    flock -n -E 75 "$1" true || status=$?
    [[ $status == 75 ]] || die "Expected contention on $1, got status $status"
}

instance="$fixture/instance.lock"
shared="$fixture/shared.lock"
(
    contract_lock "$instance"
    assert_locked "$instance"
)
flock -n "$instance" true

contract_lock "$instance" instance_fd
contract_lock "$shared" shared_fd
assert_locked "$instance"
assert_locked "$shared"
contract_unlock "$shared_fd"
flock -n "$shared" true
assert_locked "$instance"
contract_unlock "$instance_fd"
flock -n "$instance" true

for invalid in 0 1 2 02 -1 abc ""; do
    if (contract_unlock "$invalid"); then die "Accepted descriptor [$invalid]"; fi
done

mkdir "$fixture/state"
ln -s "$fixture/state" "$fixture/alias"
ln -s "$instance" "$fixture/link"
ln -s "$fixture/absent" "$fixture/dangling"
mkfifo "$fixture/pipe"
# Keep the FIFO open for reading so a mistaken append cannot hang the suite.
exec {reader}<>"$fixture/pipe"
for path in missing/lock alias/lock link dangling state pipe; do
    if (contract_lock "$fixture/$path"); then die "Accepted unsafe lock path $path"; fi
done
exec {reader}>&-
[[ ! -e $fixture/missing && ! -e $fixture/state/lock && ! -e $fixture/absent ]] || die 'Created stray lock state'

repo="$fixture/source"
git init -q -b release "$repo"
git -C "$repo" remote add origin "$fixture/upstream"
git -C "$repo" config --local parcelMake.managed true
printf 'tracked\n' > "$repo/tracked"
git -C "$repo" add -- tracked
git -C "$repo" -c user.name=Fixture -c user.email=fixture@example.test commit -qm release
sha=$(git -C "$repo" rev-parse HEAD)
contract_checkout_identity "$repo" "$fixture/upstream" parcelMake.managed
if contract_checkout_identity "$repo" "$fixture/foreign" parcelMake.managed; then die 'Accepted wrong origin'; fi
ln -s "$repo" "$fixture/symlink"
if contract_checkout_identity "$fixture/symlink" "$fixture/upstream" parcelMake.managed; then die 'Accepted symlink'; fi
if contract_remote_contains "$repo" "$sha"; then die 'Accepted unpublished pin'; fi
git -C "$repo" update-ref refs/remotes/origin/release "$sha"
contract_remote_contains "$repo" "$sha"

contract_clean_source "$repo" Parcel
git -C "$repo" update-index --assume-unchanged tracked
if (contract_clean_source "$repo" Parcel) > "$fixture/error" 2>&1; then die 'Accepted hidden changes'; fi
grep -F 'Clear its Git index flags' "$fixture/error"
git -C "$repo" update-index --no-assume-unchanged tracked
touch "$repo/untracked"
if (contract_clean_source "$repo" Parcel) > "$fixture/error" 2>&1; then die 'Accepted untracked file'; fi
grep -F 'local changes' "$fixture/error"
rm -- "$repo/untracked"
ln -s "$fixture/absent" "$repo/.git/MERGE_HEAD"
if (contract_clean_source "$repo" Parcel) > "$fixture/error" 2>&1; then die 'Accepted dangling operation marker'; fi
grep -F 'Git operation in progress (MERGE_HEAD)' "$fixture/error"

mkdir "$fixture/staged" "$fixture/destination"
if contract_publish_checkout "$fixture/staged" "$fixture/destination"; then die 'Replaced an existing destination'; fi
[[ -d $fixture/staged ]]
rmdir "$fixture/destination"
contract_publish_checkout "$fixture/staged" "$fixture/destination"
[[ -d $fixture/destination && ! -e $fixture/staged ]]
echo 'Shared checkout tests passed.'
