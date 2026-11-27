#!/usr/bin/env bash

set -euo pipefail

LOCAL_DIR="$HOME/.dotfiles/local"
mkdir -p "$LOCAL_DIR"

LOCAL_FILE="$LOCAL_DIR/zshrc.local"
START_MARKER="# >>> dotfiles zsh proxy"
END_MARKER="# <<< dotfiles zsh proxy"

PROXY_BLOCK=$(cat <<'BLOCK'

# >>> dotfiles zsh proxy
proxy-on() {
    unset HTTPS_PROXY
    unset HTTP_PROXY
    unset ALL_PROXY
    export no_proxy="localhost,127.0.0.1,::1"
    export NO_PROXY="localhost,127.0.0.1,::1"
    export https_proxy="http://127.0.0.1:6152"
    export http_proxy="http://127.0.0.1:6152"
    export all_proxy="socks5://127.0.0.1:6153"
}

proxy-off() {
    unset https_proxy
    unset http_proxy
    unset all_proxy
    unset HTTPS_PROXY
    unset HTTP_PROXY
    unset ALL_PROXY
    unset no_proxy
    unset NO_PROXY
}

proxy-status() {
    if [ -n "${https_proxy:-}" ] || [ -n "${http_proxy:-}" ] || [ -n "${all_proxy:-}" ]; then
        printf 'proxy: on\n'
    else
        printf 'proxy: off\n'
    fi

    printf 'https_proxy=%s\n' "${https_proxy:-}"
    printf 'http_proxy=%s\n' "${http_proxy:-}"
    printf 'all_proxy=%s\n' "${all_proxy:-}"
    printf 'no_proxy=%s\n' "${no_proxy:-}"
    printf 'NO_PROXY=%s\n' "${NO_PROXY:-}"
}

proxy-on
# <<< dotfiles zsh proxy
BLOCK
)

if [ -f "$LOCAL_FILE" ] && grep -Fq "$START_MARKER" "$LOCAL_FILE"; then
    TMP_FILE=$(mktemp "${LOCAL_FILE}.XXXXXX")
    BLOCK_FILE=$(mktemp "${LOCAL_FILE}.block.XXXXXX")
    printf '%s\n' "$PROXY_BLOCK" > "$BLOCK_FILE"
    awk -v start="$START_MARKER" -v end="$END_MARKER" -v block_file="$BLOCK_FILE" '
        $0 == start {
            while ((getline line < block_file) > 0) {
                print line
            }
            close(block_file)
            in_proxy_block = 1
            next
        }
        $0 == end && in_proxy_block {
            in_proxy_block = 0
            next
        }
        !in_proxy_block {
            print
        }
    ' "$LOCAL_FILE" > "$TMP_FILE"
    rm -f "$BLOCK_FILE"
    mv "$TMP_FILE" "$LOCAL_FILE"
    printf 'proxy functions updated in %s\n' "$LOCAL_FILE"
    printf 'open a new terminal or run: source ~/.zshrc\n'
    printf 'proxy is enabled by default for new terminals; use proxy-off to disable it in the current shell\n'
else
    printf '%s\n' "$PROXY_BLOCK" >> "$LOCAL_FILE"
    printf 'proxy functions installed to %s\n' "$LOCAL_FILE"
    printf 'open a new terminal or run: source ~/.zshrc\n'
    printf 'proxy is enabled by default for new terminals; use proxy-off to disable it in the current shell\n'
fi
