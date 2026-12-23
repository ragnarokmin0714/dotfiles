#!/usr/bin/env bash
# @desc   Node.js via nvm, plus pnpm, for DEPLOY_USER
# @order  61
#
# nvm (NVM_VERSION) into ~/.nvm, Node (NODE_VERSION, default the current LTS) as the
# default version, and pnpm (PNPM_VERSION) through npm. nvm is a git checkout, moved to
# NVM_VERSION whenever it is at another commit -- installed Node versions stay. The
# commit is pinned too: a tag can be moved, and this code runs in every shell. Nothing
# edits ~/.bashrc: the alias library's .bash_nvm loads nvm for every interactive shell.
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/core.sh"
df_module_start
(( EUID == 0 )) || [[ "$(id -un)" == "$DEPLOY_USER" ]] || df_is_dry || die "Run as ${DEPLOY_USER}, or with sudo"

pkg_install "${DF_N[@]}" curl ca-certificates git

df_as_user "
set -euo pipefail
export NVM_DIR=\"\$HOME/.nvm\"
if [ \"\$(git -C \"\$NVM_DIR\" rev-parse HEAD 2>/dev/null)\" != '${NVM_COMMIT}' ]; then
    [ -d \"\$NVM_DIR/.git\" ] || git init -q \"\$NVM_DIR\"
    cd \"\$NVM_DIR\"
    git fetch -q --depth 1 https://github.com/nvm-sh/nvm.git 'refs/tags/${NVM_VERSION}'
    got=\$(git rev-parse 'FETCH_HEAD^{commit}')
    [ \"\$got\" = '${NVM_COMMIT}' ] || { echo \"nvm ${NVM_VERSION} is commit \$got, not NVM_COMMIT (config.sh) -- not installed\" >&2; exit 1; }
    git checkout -q -f --detach \"\$got\"
    cd - >/dev/null
fi
. \"\$NVM_DIR/nvm.sh\"
nvm install '${NODE_VERSION}'
nvm alias default '${NODE_VERSION}'
npm install -g 'pnpm@${PNPM_VERSION}'
echo \"node \$(node -v), npm \$(npm -v), pnpm \$(pnpm -v)\"
"
log_ok "Node ${NODE_VERSION} and pnpm ready for ${DEPLOY_USER}"
