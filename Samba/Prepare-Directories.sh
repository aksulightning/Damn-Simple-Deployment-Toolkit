#!/bin/sh
# Fresh standalone Samba installation only. Does not edit users or smb.conf.
set -eu
base=/srv/dsdt
if [ "$(id -u)" != 0 ]; then
    echo 'Run as root on the intended Samba server.' >&2
    exit 1
fi
for account in dsdt-admin dsdt-user; do
    if ! id -Gn "$account" | tr ' ' '\n' | grep -Fxq dsdt; then
        echo "Create $account in the dsdt group first. See Docs/TwoUser.md." >&2
        exit 1
    fi
done
# mkdir without -p also refuses symlinks and existing data.
mkdir -m 0700 "$base" || { echo "Use a fresh directory. Review $base manually." >&2; exit 1; }
install -d -o dsdt-admin -g dsdt -m 2750 "$base/deployment"
install -d -o dsdt-admin -g dsdt -m 2770 "$base/logs" "$base/captures"
chgrp dsdt "$base"
chmod 0750 "$base"
echo "Prepared $base. Configure Samba using Docs/TwoUser.md."
