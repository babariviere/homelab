# shellcheck shell=bash
# Caller uses errexit. Do not copy Podman's secret or volume store.
cocoon_prepare() {
    local config=$1 work=$2 var=$3 state=$3/lib/cocoon keys mounts target
    [[ -f $config && $(realpath -e "$config") = "$config" ]] || {
        echo 'Invalid Cocoon site.env' >&2; return 1;
    }
    keys=$(dirname "$config")/keys
    [[ -d $keys && ! -L $keys ]] || {
        echo 'Invalid Cocoon keys directory' >&2; return 1;
    }
    # A host mount can hide other data at the same path in the snapshot.
    mounts=$(findmnt -rn -o TARGET)
    while IFS= read -r target; do
        if [[ $target = "$var/lib" || $target = "$state" || $target = "$state/"* ]]; then
            echo 'Cocoon state has a separate mount' >&2; return 1
        fi
    done <<< "$mounts"
    install -d -m 0700 "$work/cocoon/keys"
    for target in "$keys"/*; do
        [[ -f $target && ! -L $target ]] || {
            echo 'Invalid Cocoon key file' >&2; return 1;
        }
        install -m 0600 "$target" "$work/cocoon/keys/$(basename "$target")"
    done
}

# Paths relative to the read-only snapshot of /var. Btrfs does not
# recursively snapshot nested subvolumes (their stubs have inode 2).
cocoon_validate() {
    local state=lib/cocoon/data keys=lib/fleet-backup-work/cocoon/keys unsupported
    [[ -f $state/cocoon.db && -s $keys/rotation.key && -s $keys/jwk.key &&
       ! -L $state && $(stat -c %i "$state") != 2 ]] || {
        echo 'Missing or invalid Cocoon snapshot state' >&2; return 1;
    }
    unsupported=$(find "$state" "$keys" \( -type l -o -inum 2 \) -print -quit)
    [[ -z $unsupported ]] || { echo 'Cocoon links or nested subvolumes are unsupported' >&2; return 1; }
}
