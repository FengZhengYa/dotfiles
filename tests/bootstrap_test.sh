#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

assert_file_contains() {
    local path="$1"
    local needle="$2"
    local message="$3"

    if ! grep -Fq -- "$needle" "$path"; then
        printf 'ASSERTION FAILED: %s\nmissing text: %s\nfile: %s\n' "$message" "$needle" "$path" >&2
        exit 1
    fi
}

test_bootstrap_extends_homebrew_download_tolerance() {
    assert_file_contains \
        "$ROOT_DIR/bootstrap.sh" \
        'HOMEBREW_CURL_RETRIES=' \
        "bootstrap.sh should set explicit Homebrew curl retries"

    assert_file_contains \
        "$ROOT_DIR/bootstrap.sh" \
        'HOMEBREW_CURL_SPEED_TIME=' \
        "bootstrap.sh should extend Homebrew low-speed timeout"
}

test_bootstrap_retries_failed_cask_installs_after_cleanup() {
    assert_file_contains \
        "$ROOT_DIR/bootstrap.sh" \
        'brew cleanup --prune=all --scrub "${cask}"' \
        "bootstrap.sh should scrub cask downloads before retrying a failed cask install"

    assert_file_contains \
        "$ROOT_DIR/bootstrap.sh" \
        'brew install --cask "${cask}"' \
        "bootstrap.sh should still install casks through brew install --cask"
}

test_bootstrap_installs_jetbrains_mono_font_with_resumable_download() {
    assert_file_contains \
        "$ROOT_DIR/bootstrap.sh" \
        'JetBrainsMono.zip' \
        "bootstrap.sh should install JetBrains Mono Nerd Font from the official zip asset"

    assert_file_contains \
        "$ROOT_DIR/bootstrap.sh" \
        '--continue-at -' \
        "font download should resume partial files instead of restarting from zero"

    assert_file_contains \
        "$ROOT_DIR/bootstrap.sh" \
        'cp "$stage_dir"/*.ttf "$font_dir"/' \
        "bootstrap.sh should install downloaded font files into the fonts directory"
}

test_bootstrap_installs_just_for_project_tasks() {
    assert_file_contains \
        "$ROOT_DIR/bootstrap.sh" \
        'git just neovim' \
        "bootstrap.sh should install just so the project justfile is usable"
}

test_bootstrap_extends_homebrew_download_tolerance
test_bootstrap_retries_failed_cask_installs_after_cleanup
test_bootstrap_installs_jetbrains_mono_font_with_resumable_download
test_bootstrap_installs_just_for_project_tasks

printf 'bootstrap tests passed\n'
