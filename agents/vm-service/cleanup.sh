#!/bin/bash
set -e  # Exit on error
# Clear bash history
history -c
cat /dev/null > ~/.bash_history

# Remove SSH host keys (regenerated on first boot)
rm -f /etc/ssh/ssh_host_*

# Clear machine-id (important for unique instances)
truncate -s 0 /etc/machine-id
# Debian-family images can carry a second copy at /var/lib/dbus/machine-id.
# systemd re-seeds an empty /etc/machine-id from it ("Initializing machine ID
# from D-Bus machine ID"), so every clone would get the template's ID back.
# Replace it with the standard symlink to /etc/machine-id.
if [ -d /var/lib/dbus ]; then
  rm -f /var/lib/dbus/machine-id
  ln -s /etc/machine-id /var/lib/dbus/machine-id
fi

# Clear temp files and logs
rm -rf /tmp/* /var/tmp/*
journalctl --rotate --vacuum-time=1s
