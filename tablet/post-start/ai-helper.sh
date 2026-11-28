#!/bin/sh
# Run the AI helper while XOVI is active. The unit is temporary: it vanishes on reboot.
systemctl stop ai-helper.service 2>/dev/null
systemctl reset-failed ai-helper.service 2>/dev/null
systemd-run --quiet --unit=ai-helper --collect -p Restart=on-failure /home/root/ai/aihelper
