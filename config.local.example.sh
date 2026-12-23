#!/usr/bin/env bash
# @file config.local.example.sh
# @brief Template for config.local.sh: this host's settings and secrets.
# @description
#   install -m 600 config.local.example.sh config.local.sh   # gitignored -- never committed
#   0600: it holds passwords, and install.sh runs it as root.
#   Sourced after config.sh, so anything set here wins. Only set what differs.

# DEPLOY_USER=roger

# STATIC_IP=192.168.1.100
# GATEWAY=192.168.1.1
# DNS_SERVERS="1.1.1.1 8.8.8.8"

# FIREWALL_ALLOW_PORTS="22 80 443 5432"

# NGINX_SERVER_NAME=example.com

# DB_PASSWORD='change-me'
