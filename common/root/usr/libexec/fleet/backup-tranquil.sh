# shellcheck shell=bash
# Caller uses errexit. Do not copy Podman's secret or volume store.
tranquil_prepare() {
    local config=$1 work=$2 var=$3 mounts target state=$3/lib/tranquil-pds
    [[ -f $config && $(realpath -e "$config") = "$config" ]] || {
        echo 'Invalid Tranquil site.env' >&2; return 1;
    }
    # A host mount can hide other data at the same path in the snapshot.
    mounts=$(findmnt -rn -o TARGET)
    while IFS= read -r target; do
        if [[ $target = "$var/lib" || $target = "$state" || $target = "$state/"* ]]; then
            echo 'Tranquil state has a separate mount' >&2; return 1
        fi
    done <<< "$mounts"
    install -d -m 0700 "$work/tranquil"
    install -m 0600 "$config" "$work/tranquil/site.env"
}

# Paths relative to the read-only snapshot of /var. Btrfs does not
# recursively snapshot nested subvolumes (their stubs have inode 2).
tranquil_validate() {
    local state=lib/tranquil-pds pg=lib/tranquil-pds/postgres/18/docker unsupported segments
    [[ -f lib/fleet-backup-work/tranquil/site.env && -d $state/blobs &&
       -d $pg/pg_wal && -s $pg/global/pg_control && -f $pg/PG_VERSION &&
       $(<"$pg/PG_VERSION") = 18 && ! -L $state &&
       $(stat -c %i "$state") != 2 ]] || {
        echo 'Missing or invalid Tranquil snapshot state (expected PostgreSQL 18)' >&2; return 1;
    }
    unsupported=$(find "$state/postgres" "$state/blobs" \( -type l -o -inum 2 \) -print -quit)
    [[ -z $unsupported ]] || { echo 'Tranquil links or nested subvolumes are unsupported' >&2; return 1; }
    segments=$(find "$pg/pg_wal" -maxdepth 1 -regextype posix-extended -type f -regex '.*/[0-9A-F]{24}' -size +0c -print -quit)
    [[ -n $segments ]] || { echo 'Missing Tranquil WAL segments' >&2; return 1; }
}
