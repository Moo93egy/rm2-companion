#!/bin/sh
# Stop the AI helper when returning to the standard interface.
systemctl stop ai-helper.service 2>/dev/null
