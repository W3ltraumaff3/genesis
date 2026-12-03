#!/bin/sh
# GENESIS dedicated server (Linux). Stop it with Ctrl+C (the world is saved).
#   ./start_server.sh                                   defaults below
#   ./start_server.sh --port=24713 --password=secret    your own flags
# All flags: see README.md, section "Dedicated server".
# Open UDP 24713 in your firewall (e.g. "sudo ufw allow 24713/udp"), and UDP 24714
# for LAN discovery if friends on your network should see the server in their list.

NAME="${GENESIS_NAME:-My GENESIS server}"
WORLD="${GENESIS_WORLD:-server}"
MODE="${GENESIS_MODE:-coop}"

cd "$(dirname "$0")" || exit 1
chmod +x ./GENESISServer.x86_64 2>/dev/null
if [ "$#" -eq 0 ]; then
	exec ./GENESISServer.x86_64 --server "--name=$NAME" "--world=$WORLD" "--mode=$MODE"
fi
exec ./GENESISServer.x86_64 --server "$@"
