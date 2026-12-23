#!/bin/bash
# Only run in the disposable test image, with no external network or host volumes.
set -euo pipefail
if [[ ! -e /.dockerenv || "$PWD" != /opt/dsdt || -e /sys/class/net/eth0 ]]; then
    echo 'Use the network-isolated container in Docs/TwoUser.md.' >&2
    exit 1
fi

cat > /etc/samba/smb.conf <<'CONF'
[global]
    server role = standalone server
    interfaces = lo
    bind interfaces only = yes
    smb ports = 445
    map to guest = Never
    load printers = no
    disable spoolss = yes
    include = /etc/samba/dsdt.conf
CONF
testparm -s >/dev/null
groupadd --system dsdt
declare -A secrets
for account in dsdt-admin dsdt-user; do
    useradd --system --no-create-home --gid dsdt --shell /usr/sbin/nologin "$account"
    # Disposable values never go through an executable's command line or the log.
    secrets[$account]=$(cat /proc/sys/kernel/random/uuid)
    printf '%s\n%s\n' "${secrets[$account]}" "${secrets[$account]}" | smbpasswd -s -a "$account"
done
sh Prepare-Directories.sh
if sh Prepare-Directories.sh 2>/dev/null; then
    echo 'Setup unexpectedly reused existing data.' >&2
    exit 1
fi
smbd -D

client() {
    local account=$1 share=$2 operation=$3
    PASSWD_FD=3 smbclient "//127.0.0.1/$share" -U "$account" --client-protection=encrypt \
        -c "$operation" 3<<<"${secrets[$account]}"
}
deny_change() {
    local response
    response=$(client dsdt-user DSDT "$1" 2>&1 || true)
    if ! grep -Eq 'NT_STATUS_ACCESS_DENIED|NT_STATUS_MEDIA_WRITE_PROTECTED' <<<"$response"; then
        echo "Expected a denied catalog operation. Got $response" >&2
        exit 1
    fi
}
for attempt in {1..15}; do
    if client dsdt-admin DSDT ls >/dev/null 2>&1; then break; fi
    sleep 1
done

printf 'initial\n' > /tmp/first
printf 'modified\n' > /tmp/second
client dsdt-admin DSDT 'mkdir OperatingSystems'
client dsdt-admin DSDT 'put /tmp/first OperatingSystems/sample.wim'
client dsdt-admin DSDT 'get OperatingSystems/sample.wim /tmp/copied'
cmp /tmp/first /tmp/copied
client dsdt-admin DSDT 'put /tmp/second OperatingSystems/sample.wim'
client dsdt-user DSDT 'get OperatingSystems/sample.wim /tmp/download'
cmp /tmp/second /tmp/download
echo 'PASS Samba administrator create, read, copy and modify. Operator read succeeded.'

deny_change 'put /tmp/first another.wim'
deny_change 'put /tmp/first OperatingSystems/sample.wim'
deny_change 'del OperatingSystems/sample.wim'
deny_change 'mkdir NewFolder'
test ! -e /srv/dsdt/deployment/another.wim
test ! -e /srv/dsdt/deployment/NewFolder
cmp /tmp/second /srv/dsdt/deployment/OperatingSystems/sample.wim
echo 'PASS Samba operator cannot create, modify or delete catalog content.'

# Verify execute permission on a trusted fixture without running a remote script.
install -o dsdt-admin -g dsdt -m 0750 /tmp/first /srv/dsdt/deployment/trusted.cmd
for account in dsdt-admin dsdt-user; do
    runuser -u "$account" -- test -x /srv/dsdt/deployment/trusted.cmd
    access=$(PASSWD_FD=3 smbcacls //127.0.0.1/DSDT trusted.cmd --numeric --maximum-access \
        --client-protection=encrypt -U "$account" 3<<<"${secrets[$account]}")
    # Windows FILE_READ_DATA and FILE_EXECUTE on the approved tool.
    mask=$(printf '%s\n' "$access" | awk 'tolower($0) ~ /maximum.*access/ {print $NF}')
    if [[ ! $mask =~ ^0x[[:xdigit:]]+$ ]] || (( (mask & 0x21) != 0x21 )); then
        echo "Unexpected maximum access for $account"
        printf '%s\n' "$access"
        exit 1
    fi
    echo "PASS Samba $account can read and execute the approved tool ($mask)."
    client "$account" DSDT-Logs "mkdir $account"
    client "$account" DSDT-Logs "put /tmp/second $account/Deployment.log"
    client "$account" DSDT-Captures "put /tmp/first $account.partial.wim"
    client "$account" DSDT-Captures "rename $account.partial.wim $account.wim"
    client "$account" DSDT-Captures "put /tmp/second $account.wim.json"
    client "$account" DSDT-Captures "get $account.wim /tmp/$account.wim"
    client "$account" DSDT-Captures "put /tmp/first $account.aborted"
    client "$account" DSDT-Captures "del $account.aborted"
    test ! -e "/srv/dsdt/captures/$account.aborted"
    cmp /tmp/first "/tmp/$account.wim"
    cmp /tmp/second "/srv/dsdt/logs/$account/Deployment.log"
    cmp /tmp/second "/srv/dsdt/captures/$account.wim.json"
done
client dsdt-admin DSDT-Captures 'get dsdt-user.wim /tmp/review'
cmp /tmp/first /tmp/review
echo 'PASS Both accounts have POSIX execute access to the trusted fixture and can save logs and publish to capture intake.'
