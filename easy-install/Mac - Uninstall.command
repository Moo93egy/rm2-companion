#!/bin/bash
cd "$(dirname "$0")" || exit 1
bash files/installer.sh uninstall
echo
read -r -p "Press Return to close." _
