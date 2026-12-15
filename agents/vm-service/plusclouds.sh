#!/bin/bash
# This is the bootup script which is running when the linux servers booted up to configure the machine
#
# - This file should be deployed under /usr/local/bin folder with plusclouds.sh filename. Also you should make chmod +x
#   to the file.
# - Make sure that the plusclouds-on-boot.service is also deployed on the VM.
#
# This runs on every boot (Type=oneshot, WantedBy=multi-user.target), so it
# must be safe to re-run even after a crash or forced power-cycle. set -e makes real failures show up as a
# failed unit in systemctl/journalctl instead of silently exiting 0.
set -e

# Stage the ISO contents in a private, root-only directory with an
# unpredictable name. A fixed path in /tmp lets a local user pre-create it and
# swap the playbook before root runs it, and would leave agent.yaml (agent
# API key) readable to others. The trap removes it even if the run fails.
umask 077
STAGE="$(mktemp -d /run/pc-config.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT

# Leftover from earlier versions that staged in /tmp.
rm -rf /tmp/pc-config

mkdir -p /mnt/tmp-configuration
mount -o ro,nosuid,nodev /dev/sr0 /mnt/tmp-configuration
# trailing /. copies the directory's contents into "$STAGE" regardless
# of whether it already existed - cp without it nests one level deeper
# ($STAGE/tmp-configuration/...) when the destination pre-exists.
cp /mnt/tmp-configuration/. "$STAGE" -R
umount /mnt/tmp-configuration
sleep 1
rm -rf /mnt/tmp-configuration

cd "$STAGE"
ansible-playbook apply-configuration.yml -i localhost, -c local
