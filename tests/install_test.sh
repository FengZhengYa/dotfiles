#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

load_install_functions() {
    # Load function definitions only, without running the script's main flow.
    eval "$(
        awk '
        /^capture_existing_configs$/ && seen_tail == 0 {
            seen_tail = 1
            exit
        }
        { print }
    ' "$ROOT_DIR/install.sh"
    )"
}

assert_equals() {
    local expected="$1"
    local actual="$2"
    local message="$3"

    if [ "$expected" != "$actual" ]; then
        printf 'ASSERTION FAILED: %s\nexpected: %s\nactual: %s\n' "$message" "$expected" "$actual" >&2
        exit 1
    fi
}

assert_file_exists() {
    local path="$1"
    local message="$2"

    if [ ! -e "$path" ]; then
        printf 'ASSERTION FAILED: %s\nmissing: %s\n' "$message" "$path" >&2
        exit 1
    fi
}

assert_file_contains() {
    local path="$1"
    local needle="$2"
    local message="$3"

    if ! grep -Fq -- "$needle" "$path"; then
        printf 'ASSERTION FAILED: %s\nmissing text: %s\nfile: %s\n' "$message" "$needle" "$path" >&2
        exit 1
    fi
}

assert_file_not_contains() {
    local path="$1"
    local needle="$2"
    local message="$3"

    if grep -Fq -- "$needle" "$path"; then
        printf 'ASSERTION FAILED: %s\nunexpected text: %s\nfile: %s\n' "$message" "$needle" "$path" >&2
        exit 1
    fi
}

assert_file_not_exists() {
    local path="$1"
    local message="$2"

    if [ -e "$path" ]; then
        printf 'ASSERTION FAILED: %s\nfile exists: %s\n' "$message" "$path" >&2
        exit 1
    fi
}

test_zsh_plugin_install_retries_until_success() (
    local test_tmp
    test_tmp="$(mktemp -d)"
    trap 'rm -rf "$test_tmp"' EXIT

    mkdir -p "$test_tmp/bin"
    cat > "$test_tmp/bin/git" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

state_file="${GIT_STUB_STATE:?}"
count=0
if [ -f "$state_file" ]; then
    count="$(cat "$state_file")"
fi

while [ "${1:-}" = "-c" ]; do
    shift 2
done

if [ "${1:-}" = "clone" ]; then
    count=$((count + 1))
    printf '%s' "$count" > "$state_file"
    if [ "$count" -lt 3 ]; then
        exit 1
    fi

    target="${5:?}"
    mkdir -p "$target/.git"
    touch "$target/fzf-tab.plugin.zsh"
    exit 0
fi

if [ "${1:-}" = "-C" ] && [ "${4:-}" = "pull" ]; then
    exit 0
fi

printf 'unexpected git invocation: %s\n' "$*" >&2
exit 1
EOF
    chmod +x "$test_tmp/bin/git"

    export PATH="$test_tmp/bin:$PATH"
    export GIT_STUB_STATE="$test_tmp/git-clone-count"

    load_install_functions
    TARGET_HOME="$test_tmp/home"
    DRY_RUN=0

    if ! install_or_update_zsh_plugin "fzf-tab" "https://example.com/fzf-tab.git" "fzf-tab.plugin.zsh"; then
        printf 'ASSERTION FAILED: zsh plugin install should retry and eventually succeed\n' >&2
        exit 1
    fi

    assert_equals "3" "$(cat "$GIT_STUB_STATE")" "zsh plugin install should retry twice before succeeding on the third attempt"
    assert_file_exists "$TARGET_HOME/.zsh/plugins/fzf-tab/fzf-tab.plugin.zsh" "plugin file should exist after retries succeed"
)

test_nvim_lazy_manager_is_bootstrapped_by_install_script() (
    local test_tmp
    test_tmp="$(mktemp -d)"
    trap 'rm -rf "$test_tmp"' EXIT

    mkdir -p "$test_tmp/bin"
    cat > "$test_tmp/bin/git" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail

while [ "${1:-}" = "-c" ]; do
    shift 2
done

if [ "${1:-}" = "clone" ]; then
    target="${@: -1}"
    mkdir -p "$target/.git" "$target/lua/lazy"
    touch "$target/lua/lazy/init.lua"
    exit 0
fi

exit 1
EOF
    chmod +x "$test_tmp/bin/git"

    export PATH="$test_tmp/bin:$PATH"

    load_install_functions
    TARGET_HOME="$test_tmp/home"
    DRY_RUN=0

    if ! declare -F install_nvim_lazy_manager >/dev/null; then
        printf 'ASSERTION FAILED: install_nvim_lazy_manager function should exist\n' >&2
        exit 1
    fi

    if ! install_nvim_lazy_manager; then
        printf 'ASSERTION FAILED: lazy.nvim installation should succeed when git clone is available\n' >&2
        exit 1
    fi

    assert_file_exists "$TARGET_HOME/.local/share/nvim/lazy/lazy.nvim/lua/lazy/init.lua" "install.sh should bootstrap lazy.nvim into the Neovim data directory"
)

test_starship_uses_gruvbox_palette() {
    assert_file_contains \
        "$ROOT_DIR/starship/.config/starship.toml" \
        "palette = 'catppuccin_latte'" \
        "starship theme should use the catppuccin_latte palette"

    assert_file_contains \
        "$ROOT_DIR/starship/.config/starship.toml" \
        'crust = "#dce0e8"' \
        "starship palette should include full Catppuccin Latte color set"
}

test_install_script_extends_download_timeouts() {
    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'CURL_MAX_TIME_SECONDS=' \
        "install.sh should define an explicit curl max-time timeout"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        '--max-time "$CURL_MAX_TIME_SECONDS"' \
        "curl downloads should use the extended max-time timeout"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'GIT_HTTP_LOW_SPEED_TIME_SECONDS=' \
        "install.sh should define an explicit git low-speed timeout"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        '-c http.lowSpeedTime="$GIT_HTTP_LOW_SPEED_TIME_SECONDS"' \
        "git downloads should use the extended low-speed timeout"
}

test_install_script_links_shell_config_before_optional_network_steps() {
    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'if ! install_catppuccin_terminal_themes; then' \
        "install.sh should treat Catppuccin asset downloads as non-fatal"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'if ! install_zsh_plugins; then' \
        "install.sh should treat zsh plugin downloads as non-fatal"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'install_nvim_lazy_manager' \
        "install.sh should bootstrap lazy.nvim during installation"
}

test_install_script_verifies_new_zsh_session() {
    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        "verify_zsh_runtime()" \
        "install.sh should define a post-install zsh verification step"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        "whence -w z >/dev/null 2>&1" \
        "post-install verification should check that z is available in a fresh zsh session"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'exec zsh -l' \
        "post-install verification should remind the user to refresh the shell session"
}

test_filter_zsh_local_removes_legacy_oh_my_zsh_and_autojump() {
    local test_tmp old_file managed_file output_file
    test_tmp="$(mktemp -d)"
    trap 'rm -rf "$test_tmp"' RETURN

    old_file="$test_tmp/old.zshrc"
    managed_file="$ROOT_DIR/zsh/.zshrc"
    output_file="$test_tmp/output.zshrc"

    cat > "$old_file" <<'EOF'
export ZSH="$HOME/.oh-my-zsh"
ZSH_THEME="robbyrussell"
plugins=(git autojump)
source $ZSH/oh-my-zsh.sh
[[ -s /opt/homebrew/etc/profile.d/autojump.sh ]] && . /opt/homebrew/etc/profile.d/autojump.sh
eval "$(autojump init zsh)"
export CUSTOM_FLAG="keep-me"
EOF

    load_install_functions
    filter_zsh_local "$old_file" "$managed_file" "$output_file"

    assert_file_not_contains "$output_file" 'oh-my-zsh' "legacy oh-my-zsh lines should not be preserved"
    assert_file_not_contains "$output_file" 'plugins=(git autojump)' "legacy oh-my-zsh plugin declarations should not be preserved"
    assert_file_not_contains "$output_file" 'autojump init zsh' "legacy autojump initialization should not be preserved"
    assert_file_contains "$output_file" 'export CUSTOM_FLAG="keep-me"' "unrelated local zsh settings should still be preserved"
}

test_filter_zsh_local_keeps_only_env_assignments_for_preserve_mode() {
    local test_tmp old_file output_file
    test_tmp="$(mktemp -d)"
    trap 'rm -rf "$test_tmp"' RETURN

    old_file="$test_tmp/old.zshrc"
    output_file="$test_tmp/output.zshrc"

    cat > "$old_file" <<'EOF'
export JAVA_HOME="/tmp/java"
PATH="/tmp/bin:$PATH"
    HOMEBREW_PREFIX="$(brew --prefix)"
alias gs="git status"
hello() { echo hi; }
export FZF_DEFAULT_OPTS=" \
source "$HOME/.custom.sh"
EOF

    load_install_functions
    filter_env_only_zsh_local "$old_file" "$output_file"

    assert_file_contains "$output_file" 'export JAVA_HOME="/tmp/java"' "preserve mode should keep export assignments"
    assert_file_contains "$output_file" 'PATH="/tmp/bin:$PATH"' "preserve mode should keep PATH assignments"
    assert_file_not_contains "$output_file" 'HOMEBREW_PREFIX=' "preserve mode should skip indented function-local assignments"
    assert_file_not_contains "$output_file" 'FZF_DEFAULT_OPTS=' "preserve mode should skip malformed assignments"
    assert_file_not_contains "$output_file" 'alias gs=' "preserve mode should not keep aliases"
    assert_file_not_contains "$output_file" 'hello()' "preserve mode should not keep functions"
    assert_file_not_contains "$output_file" 'source "$HOME/.custom.sh"' "preserve mode should not keep sourced scripts"
}

test_merge_env_assignments_preserves_existing_local_config() {
    local test_tmp source_file destination_file
    test_tmp="$(mktemp -d)"
    trap 'rm -rf "$test_tmp"' RETURN

    source_file="$test_tmp/captured.zshrc"
    destination_file="$test_tmp/zshrc.local"

    cat > "$source_file" <<'EOF'
export JAVA_HOME="/tmp/new-java"
export BAT_THEME="new-theme"
EOF
    cat > "$destination_file" <<'EOF'
export BAT_THEME="existing-theme"
proxy-on() { export https_proxy=http://127.0.0.1:7890; }
EOF

    load_install_functions
    DRY_RUN=0
    merge_env_assignments "$source_file" "$destination_file"

    assert_file_contains "$destination_file" 'export BAT_THEME="existing-theme"' "existing local env values should remain authoritative"
    assert_file_not_contains "$destination_file" 'export BAT_THEME="new-theme"' "captured env should not replace an existing local env value"
    assert_file_contains "$destination_file" 'proxy-on()' "existing local functions should not be truncated"
    assert_file_contains "$destination_file" 'export JAVA_HOME="/tmp/new-java"' "missing captured env values should be appended"
}

test_capture_existing_configs_merges_without_truncating_local_file() {
    local test_tmp
    test_tmp="$(mktemp -d)"
    trap 'rm -rf "$test_tmp"' RETURN

    mkdir -p "$test_tmp/home/.dotfiles/zsh" "$test_tmp/home/.dotfiles/local"
    cat > "$test_tmp/home/.dotfiles/zsh/.zshrc" <<'EOF'
export LANG="en_US.UTF-8"
export JAVA_HOME="/tmp/java"
[ -r "$HOME/.dotfiles/local/zshrc.local" ] && source "$HOME/.dotfiles/local/zshrc.local"
EOF
    cat > "$test_tmp/home/.dotfiles/local/zshrc.local" <<'EOF'
export BAT_THEME="Catppuccin Mocha"
proxy-off() { unset https_proxy; }
EOF
    ln -s "$test_tmp/home/.dotfiles/zsh/.zshrc" "$test_tmp/home/.zshrc"

    load_install_functions
    SOURCE_DIR="$ROOT_DIR"
    TARGET_HOME="$test_tmp/home"
    TARGET_DOTFILES="$TARGET_HOME/.dotfiles"
    LOCAL_DIR="$TARGET_DOTFILES/local"
    BACKUP_DIR="$TARGET_DOTFILES/backups/test"
    PRESERVE_ENV=1
    DRY_RUN=0

    capture_existing_configs
    capture_existing_configs

    assert_file_contains "$LOCAL_DIR/zshrc.local" 'proxy-off()' "capture should preserve existing local functions"
    assert_file_contains "$LOCAL_DIR/zshrc.local" 'export BAT_THEME="Catppuccin Mocha"' "capture should preserve existing local env values"
    assert_file_contains "$LOCAL_DIR/zshrc.local" 'export JAVA_HOME="/tmp/java"' "capture should merge unmanaged env values from the old zshrc"
    assert_file_not_contains "$LOCAL_DIR/zshrc.local" 'export LANG="en_US.UTF-8"' "capture should not preserve env values already managed by the project"
    assert_equals "1" "$(grep -c '^export JAVA_HOME=' "$LOCAL_DIR/zshrc.local")" "repeated capture should not duplicate merged env values"
    assert_equals "1" "$(grep -c '^proxy-off()' "$LOCAL_DIR/zshrc.local")" "repeated capture should not duplicate existing local functions"
}

test_new_mode_is_fresh_and_dry_run_is_non_destructive() {
    local test_tmp
    test_tmp="$(mktemp -d)"
    trap 'rm -rf "$test_tmp"' RETURN

    mkdir -p "$test_tmp/home/.dotfiles/local/ghostty" "$test_tmp/home/.dotfiles/local/nvim"
    touch "$test_tmp/home/.dotfiles/local/zshrc.local"
    touch "$test_tmp/home/.dotfiles/local/starship.toml.local"
    touch "$test_tmp/home/.dotfiles/local/ghostty/config.local"
    touch "$test_tmp/home/.dotfiles/local/nvim/init.lua"

    load_install_functions
    TARGET_HOME="$test_tmp/home"
    TARGET_DOTFILES="$TARGET_HOME/.dotfiles"
    LOCAL_DIR="$TARGET_DOTFILES/local"
    BACKUP_DIR="$TARGET_DOTFILES/backups/test"
    PRESERVE_ENV=0
    DRY_RUN=1

    capture_existing_configs
    assert_file_exists "$LOCAL_DIR/zshrc.local" "--new --dry-run should not remove zsh local config"
    assert_file_exists "$LOCAL_DIR/nvim/init.lua" "--new --dry-run should not remove nvim local config"

    DRY_RUN=0
    capture_existing_configs
    assert_file_not_exists "$LOCAL_DIR/zshrc.local" "--new should remove zsh local config"
    assert_file_not_exists "$LOCAL_DIR/starship.toml.local" "--new should remove starship local config"
    assert_file_not_exists "$LOCAL_DIR/ghostty/config.local" "--new should remove ghostty local config"
    assert_file_not_exists "$LOCAL_DIR/nvim/init.lua" "--new should not carry old nvim config into a fresh install"
}

test_starship_preset_is_generated_before_preserved_config_is_applied() {
    local order
    order="$(awk '
        /^configure_starship_preset$/ { print "configure" }
        /^apply_preserved_configs$/ { print "apply" }
    ' "$ROOT_DIR/install.sh")"

    assert_equals $'configure\napply' "$order" "preserved Starship config should be applied after preset generation"
}

test_full_install_smoke_test_uses_isolated_home() {
    local test_tmp test_home
    test_tmp="$(mktemp -d)"
    trap 'rm -rf "$test_tmp"' RETURN
    test_home="$test_tmp/home"

    mkdir -p "$test_tmp/bin" "$test_home/.dotfiles/local"
    cat > "$test_tmp/bin/killall" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "$test_tmp/bin/killall"

    cat > "$test_home/.zshrc" <<'EOF'
export JAVA_HOME="/tmp/java"
EOF
    cat > "$test_home/.dotfiles/local/zshrc.local" <<'EOF'
proxy-on() { export https_proxy=http://127.0.0.1:7890; }
EOF
    git config --file "$test_home/.gitconfig" user.name "Existing User"
    git config --file "$test_home/.gitconfig" core.editor "custom-editor"

    HOME="$test_home" PATH="$test_tmp/bin:$PATH" TERM=xterm-256color \
        bash "$ROOT_DIR/install.sh" --home "$test_home" --skip-brew </dev/null >/dev/null

    assert_file_contains "$test_home/.dotfiles/local/zshrc.local" 'proxy-on()' "full install should preserve existing local functions"
    assert_file_contains "$test_home/.dotfiles/local/zshrc.local" 'export JAVA_HOME="/tmp/java"' "full install should merge unmanaged env values"
    assert_equals "$(realpath "$test_home/.dotfiles/zsh/.zshrc")" "$(realpath "$test_home/.zshrc")" "full install should link zshrc inside the isolated home"
    assert_equals "$(realpath "$test_home/.dotfiles/nvim/.config/nvim")" "$(realpath "$test_home/.config/nvim")" "full install should link nvim inside the isolated home"
    (
        export HOME="$test_home" GIT_CONFIG_GLOBAL="$test_home/.gitconfig"
        assert_equals "Existing User" "$(git config --global --get user.name)" "install should keep an existing Git identity"
        assert_equals "custom-editor" "$(git config --global --includes --get core.editor)" "local Git settings should override the shared defaults"
        assert_equals "status" "$(git config --global --includes --get alias.st)" "Git should load the shared aliases"
    )
}

test_install_script_sources_local_zsh_preserved_file_instead_of_mutating_managed_file() {
    assert_file_contains \
        "$ROOT_DIR/zsh/.zshrc" \
        '[ -r "$HOME/.dotfiles/local/zshrc.local" ] && source "$HOME/.dotfiles/local/zshrc.local"' \
        "managed zshrc should source preserved local config from a separate local file"

    assert_file_not_contains \
        "$ROOT_DIR/install.sh" \
        'append_block_once "preserved local zsh config"' \
        "install.sh should not append preserved local zsh config into the managed zshrc file"
}

test_zshenv_pins_starship_config() {
    assert_file_exists \
        "$ROOT_DIR/zsh/.zshenv" \
        "dotfiles should ship a managed zshenv for early shell environment setup"

    assert_file_contains \
        "$ROOT_DIR/zsh/.zshenv" \
        'export STARSHIP_CONFIG="$HOME/.dotfiles/starship/.config/starship.toml"' \
        "zshenv should pin the default Starship config before zshrc runs"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'replace_with_link ".zshenv" "zsh/.zshenv"' \
        "install.sh should link the managed zshenv into the home directory"
}

test_zshrc_overrides_starship_config_for_terminal_app() {
    assert_file_contains \
        "$ROOT_DIR/zsh/.zshrc" \
        'if [ "${TERM_PROGRAM:-}" = "Apple_Terminal" ]; then' \
        "zshrc should identify Terminal.app without catching other xterm-256color terminals"

    assert_file_contains \
        "$ROOT_DIR/zsh/.zshrc" \
        'export STARSHIP_CONFIG="$HOME/.dotfiles/starship/.config/starship-terminal.toml"' \
        "zshrc should switch Terminal.app to the ANSI-safe Starship config"
}

test_zshrc_rebuilds_compinit_when_cached_paths_are_stale() {
    assert_file_contains \
        "$ROOT_DIR/zsh/.zshrc" \
        'grep -Eq '\''/(opt/homebrew|usr/local)/share/zsh/site-functions/_'\''' \
        "zshrc should inspect cached compinit paths"

    assert_file_contains \
        "$ROOT_DIR/zsh/.zshrc" \
        'compinit -d "$zcompdump"' \
        "zshrc should rebuild compinit cache when stale paths are detected"
}

test_terminal_profile_asset_and_import_exist() {
    assert_file_exists \
        "$ROOT_DIR/terminal/basic-profile.plist" \
        "dotfiles should include the exported Terminal.app profile asset"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'install_terminal_profile()' \
        "install.sh should define Terminal.app profile installation"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'terminal/basic-profile.plist' \
        "install.sh should import the tracked Terminal profile asset"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'Default Window Settings' \
        "install.sh should set the imported Terminal profile as default"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'JetBrainsMonoNFM-Regular' \
        "install.sh should use the same JetBrains Mono Nerd Font face as Ghostty"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        "profile[f'ANSIBright{name}Color']" \
        "install.sh should write Terminal.app ANSI color keys"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'blackColour' \
        "install.sh should write Terminal.app legacy ANSI color keys used by macOS"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'TextBoldColor' \
        "install.sh should write Terminal.app bold text color key"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        "profile_name = PROFILE_NAME" \
        "install.sh should create a visible Catppuccin Mocha Terminal.app profile"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        "for name in (LEGACY_PROFILE_NAME, profile_name):" \
        "install.sh should also refresh the Basic Terminal.app profile so existing windows keep the theme"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        "'DisableANSIColor': False" \
        "install.sh should keep Terminal.app ANSI colors enabled"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        "key.startswith(':Window Settings:')" \
        "install.sh should clean stale malformed Terminal.app preference keys"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        "prefs['ShowLineMarks'] = False" \
        "install.sh should hide Terminal.app shell command marks"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        "prefs['AutoMarkPromptLines'] = False" \
        "install.sh should stop Terminal.app from marking prompt lines automatically"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        "prefs['MinimumContrast'] = 0.0" \
        "install.sh should not brighten Powerline foreground caps"
}

test_terminal_profile_asset_uses_nerd_font() {
    if [ "$(uname -s)" != "Darwin" ]; then
        printf 'SKIP: Terminal.app profile test requires macOS\n' >&2
        return 0
    fi
    if ! python3 -c "import AppKit" 2>/dev/null; then
        printf 'SKIP: Terminal.app profile test requires PyObjC (pip3 install pyobjc-framework-Cocoa)\n' >&2
        return 0
    fi
    if ! python3 - <<'PY' >/dev/null 2>&1
from AppKit import NSFont
raise SystemExit(0 if NSFont.fontWithName_size_('JetBrainsMonoNFM-Regular', 13) is not None else 1)
PY
    then
        printf 'SKIP: Terminal.app profile test requires JetBrainsMonoNFM-Regular to be visible to AppKit\n' >&2
        return 0
    fi
    python3 - "$ROOT_DIR/terminal/basic-profile.plist" <<'PY'
from pathlib import Path
import plistlib
import sys
from AppKit import NSFont
from Foundation import NSKeyedUnarchiver

path = Path(sys.argv[1])
with path.open('rb') as f:
    data = plistlib.load(f)

NSKeyedUnarchiver.setClass_forClassName_(NSFont, 'NSFont')
font = NSKeyedUnarchiver.unarchiveObjectWithData_(data['Window Settings']['Basic']['Font'])
if font.fontName() != 'JetBrainsMonoNFM-Regular':
    raise SystemExit(f'unexpected font: {font.fontName()}')
PY
}

test_ghostty_uses_catppuccin_theme_file() {
    assert_file_contains \
        "$ROOT_DIR/ghostty/.config/ghostty/config" \
        'theme = catppuccin-mocha.conf' \
        "ghostty should use the official Catppuccin theme file instead of the built-in theme name"

    assert_file_exists \
        "$ROOT_DIR/ghostty/.config/ghostty/themes/catppuccin-mocha.conf" \
        "ghostty should ship the Catppuccin Mocha theme file"
}

test_install_script_defaults_to_preserve_env_mode() {
    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'PRESERVE_ENV=1' \
        "install.sh should default to preserving env settings"
}

test_install_script_new_flag_disables_env_preservation() {
    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        '--new' \
        "install.sh should accept the --new flag"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'PRESERVE_ENV=0' \
        "install.sh should disable env preservation for --new"
}

# =============================================================================
# P0 新增测试
# =============================================================================

test_copy_current_project_includes_all_essential_files() {
    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'setup-zsh-proxy.sh' \
        "install.sh should copy setup-zsh-proxy.sh to dotfiles directory"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'tests' \
        "install.sh should copy tests directory to dotfiles directory"
}

# =============================================================================
# P1 新增测试
# =============================================================================

test_starship_uses_catppuccin_powerline_preset() {
    assert_file_contains \
        "$ROOT_DIR/starship/.config/starship.toml" \
        "palette = 'catppuccin_latte'" \
        "starship should use catppuccin_latte palette"

    assert_file_contains \
        "$ROOT_DIR/starship/.config/starship.toml" \
        'crust = "#dce0e8"' \
        "starship palette should include full Catppuccin Latte color set"

    assert_file_contains \
        "$ROOT_DIR/starship/.config/starship.toml" \
        'cmd_duration' \
        "starship should include cmd_duration module from preset"

    assert_file_contains \
        "$ROOT_DIR/starship/.config/starship.toml" \
        'disabled = false' \
        "starship line_break should be enabled for double-line prompt"
}

test_terminal_profile_uses_catppuccin_colors() {
    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'PROFILE_NAME = "Ghostty Match"' \
        "Terminal.app profile should use a fresh Ghostty Match profile to avoid stale cached colors"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        "'BackgroundColor': archived_color(BACKGROUND)" \
        "Terminal.app should derive Terminal.app background from the dedicated background constant"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'BACKGROUND = "#1e1e2e"' \
        "Terminal.app should use the exact Ghostty Mocha base color"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        "'TextColor': archived_color(FOREGROUND)" \
        "Terminal.app should use Catppuccin Mocha text color"
}

test_ghostty_theme_matches_starship_palette() {
    assert_file_contains \
        "$ROOT_DIR/ghostty/.config/ghostty/themes/catppuccin-mocha.conf" \
        'background = #1e1e2e' \
        "ghostty background should match Catppuccin Mocha base"

    assert_file_contains \
        "$ROOT_DIR/ghostty/.config/ghostty/themes/catppuccin-mocha.conf" \
        'foreground = #cdd6f4' \
        "ghostty foreground should match Catppuccin Mocha text"
}

test_ghostty_has_no_unused_theme_files() {
    assert_file_not_exists \
        "$ROOT_DIR/ghostty/.config/ghostty/themes/gruvbox-dark.conf" \
        "unused gruvbox-dark theme should be removed from ghostty themes"
}

test_git_config_is_managed() {
    local test_tmp
    test_tmp="$(mktemp -d)"
    trap 'rm -rf "$test_tmp"' RETURN
    load_install_functions
    TARGET_HOME="$test_tmp"
    TARGET_DOTFILES="$test_tmp/.dotfiles"
    local shared_config="$TARGET_DOTFILES/git/.gitconfig"

    mkdir -p "$TARGET_DOTFILES/git"
    cp "$ROOT_DIR/git/.gitconfig" "$shared_config"
    assert_file_not_contains "$shared_config" '[user]' "shared Git config should not have a user section"

    git config --file "$shared_config" user.name "Legacy User"
    ln -s "$shared_config" "$TARGET_HOME/.gitconfig"
    DRY_RUN=1
    configure_git
    assert_equals "$shared_config" "$(readlink "$TARGET_HOME/.gitconfig")" "dry-run should leave the legacy Git link in place"

    DRY_RUN=0
    configure_git </dev/null
    (
        export HOME="$TARGET_HOME" GIT_CONFIG_GLOBAL="$TARGET_HOME/.gitconfig"
        assert_equals "" "$(git config --global --get user.name || true)" "noninteractive migration should not copy a legacy identity"
        git config --global user.name "Local User"
        assert_equals "Legacy User" "$(git config --file "$shared_config" --get user.name)" "Git writes should not reach the shared config"
    )
}

test_readme_exists() {
    assert_file_exists \
        "$ROOT_DIR/README.md" \
        "project should have a README.md"
}

# =============================================================================
# P2 新增测试
# =============================================================================

test_zshrc_does_not_apply_terminal_compatibility_config_to_ghostty() {
    assert_file_contains \
        "$ROOT_DIR/zsh/.zshrc" \
        'TERM_PROGRAM:-}" = "Apple_Terminal"' \
        "zshrc should limit the ANSI compatibility config to Apple Terminal"
}

test_nvim_config_uses_non_deprecated_api() {
    assert_file_not_contains \
        "$ROOT_DIR/nvim/.config/nvim/init.lua" \
        'vim.loop' \
        "nvim config should not use deprecated vim.loop API"

    assert_file_contains \
        "$ROOT_DIR/nvim/.config/nvim/init.lua" \
        'vim.uv' \
        "nvim config should use vim.uv instead of vim.loop"
}

test_bootstrap_does_not_install_unused_stow() {
    assert_file_not_contains \
        "$ROOT_DIR/bootstrap.sh" \
        'stow' \
        "bootstrap.sh should not install stow as it is unused by install.sh"
}

test_proxy_script_does_not_modify_managed_zshrc() {
    assert_file_not_contains \
        "$ROOT_DIR/setup-zsh-proxy.sh" \
        'ZSHRC_FILE="$HOME/.zshrc"' \
        "proxy script should not write directly to managed .zshrc"

    assert_file_contains \
        "$ROOT_DIR/setup-zsh-proxy.sh" \
        'LOCAL_DIR="$HOME/.dotfiles/local"' \
        "proxy script should write to dotfiles local directory instead of managed .zshrc"
}

test_zshrc_brew_shellenv_is_not_duplicated() {
    local count
    # 3 occurrences in if/elif/elif chain (one per fallback path) is correct;
    # a duplicate block would add 3 more. Verify no separate HOMEBREW_PREFIX block.
    count=$(grep -c 'brew shellenv' "$ROOT_DIR/zsh/.zshrc")
    assert_equals "3" "$count" "brew shellenv should appear exactly 3 times (one per fallback branch)"

    assert_file_not_contains \
        "$ROOT_DIR/zsh/.zshrc" \
        'HOMEBREW_PREFIX="$(brew --prefix)"' \
        "HOMEBREW_PREFIX should not have a separate detection block"
}

test_nvim_catppuccin_does_not_set_colorscheme_directly() {
    assert_file_not_contains \
        "$ROOT_DIR/nvim/.config/nvim/init.lua" \
        'vim.cmd.colorscheme' \
        "catppuccin plugin should not set colorscheme directly to avoid flash with auto-dark-mode"
}

test_starship_scan_timeout_is_not_too_low() {
    local timeout
    timeout=$(grep 'scan_timeout' "$ROOT_DIR/starship/.config/starship.toml" | grep -o '[0-9]*')
    if [ "$timeout" -lt 200 ]; then
        printf 'ASSERTION FAILED: scan_timeout %s is too low, should be >= 200\n' "$timeout" >&2
        exit 1
    fi
}

test_install_script_has_configure_starship_preset() {
    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'configure_starship_preset()' \
        "install.sh should define configure_starship_preset function"

    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'starship preset catppuccin-powerline' \
        "install.sh should run starship preset command"
}

test_nvim_lsp_uses_handlers_not_setup_handlers() {
    assert_file_contains \
        "$ROOT_DIR/nvim/.config/nvim/lua/plugins/lsp.lua" \
        'handlers = {' \
        "lsp.lua should use mason-lspconfig v2 handlers API"

    assert_file_not_contains \
        "$ROOT_DIR/nvim/.config/nvim/lua/plugins/lsp.lua" \
        'setup_handlers' \
        "lsp.lua should not use deprecated setup_handlers"
}

test_starship_format_has_powerline_chars() {
    # 格式字符串中的 powerline 分隔符应包含实际 Unicode 字符，而非空括号
    if ! grep -Pq '\[\X+\]\(.*\)' "$ROOT_DIR/starship/.config/starship.toml" 2>/dev/null; then
        # fallback: 检查非 ASCII 字节存在于 [] 内
        if ! python3 -c "
import re
with open('$ROOT_DIR/starship/.config/starship.toml') as f:
    content = f.read()
# 检查 format 字符串中的 [] 内是否有非 ASCII 字符
matches = re.findall(r'\[([^\]]+)\]\(', content)
has_unicode = any(any(ord(c) > 127 for c in m) for m in matches if m)
exit(0 if has_unicode else 1)
" 2>/dev/null; then
            printf 'ASSERTION FAILED: starship format missing powerline separator characters\n' >&2
            exit 1
        fi
    fi
}

test_zshrc_path_additions_check_directory_existence() {
    assert_file_contains \
        "$ROOT_DIR/zsh/.zshrc" \
        '[ -d "$HOME/.local/bin" ]' \
        "PATH addition for .local/bin should check directory exists"

    assert_file_contains \
        "$ROOT_DIR/zsh/.zshrc" \
        '[ -d "$HOME/.npm-global/bin" ]' \
        "PATH addition for .npm-global/bin should check directory exists"
}

test_zshrc_completion_loads_synchronously() {
    assert_file_contains \
        "$ROOT_DIR/zsh/.zshrc" \
        'zsh-defer _load_zsh_autosuggestions' \
        "autosuggestions should still be deferred"

    local defer_line compinit_line
    defer_line=$(grep -n 'zsh-defer _load_zsh_autosuggestions' "$ROOT_DIR/zsh/.zshrc" | head -1 | cut -d: -f1)
    compinit_line=$(grep -n '_load_zsh_completion_stack$' "$ROOT_DIR/zsh/.zshrc" | head -1 | cut -d: -f1)
    if [ "${compinit_line:-0}" -ge "${defer_line:-999}" ]; then
        printf 'ASSERTION FAILED: completion should load before deferred plugins\n' >&2
        exit 1
    fi
}

test_btop_only_downloads_dark_theme() {
    assert_file_not_contains \
        "$ROOT_DIR/install.sh" \
        'CATPPUCCIN_BTOP_LIGHT_THEME' \
        "install.sh should not download unused btop light theme"
}

test_terminal_profile_has_python_guard() {
    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'import AppKit' \
        "install.sh should check PyObjC availability before running Terminal.app profile script"

    assert_file_contains \
        "$ROOT_DIR/bootstrap.sh" \
        'python' \
        "bootstrap.sh should install python as a prerequisite"
}

# =============================================================================
# P3 新增测试
# =============================================================================

test_nvim_config_uses_modular_structure() {
    assert_file_exists \
        "$ROOT_DIR/nvim/.config/nvim/lua/plugins/colorscheme.lua" \
        "nvim colorscheme should be in its own plugin file"

    assert_file_exists \
        "$ROOT_DIR/nvim/.config/nvim/lua/plugins/treesitter.lua" \
        "nvim should include treesitter configuration"
}

test_ghostty_config_has_keybinds() {
    assert_file_contains \
        "$ROOT_DIR/ghostty/.config/ghostty/config" \
        'new_split:right' \
        "ghostty config should include split keybinds"

    assert_file_contains \
        "$ROOT_DIR/ghostty/.config/ghostty/config" \
        'increase_font_size' \
        "ghostty config should include font size keybinds"
}

test_ghostty_config_sets_cursor_style() {
    assert_file_contains \
        "$ROOT_DIR/ghostty/.config/ghostty/config" \
        'cursor-style' \
        "ghostty config should explicitly set cursor style"
}

test_justfile_exists() {
    assert_file_exists \
        "$ROOT_DIR/justfile" \
        "project should include a justfile for task automation"
}

test_install_uses_single_latest_backup_snapshot() {
    assert_file_contains \
        "$ROOT_DIR/install.sh" \
        'BACKUP_DIR="$TARGET_DOTFILES/backups/latest"' \
        "install.sh should use one stable latest backup snapshot"

    assert_file_not_contains \
        "$ROOT_DIR/install.sh" \
        'cleanup_old_backups' \
        "install.sh should not rotate or delete historical backup directories"

    assert_file_not_contains \
        "$ROOT_DIR/install.sh" \
        'TIMESTAMP=' \
        "install.sh should not create timestamped backup directories"
}

test_initialize_backup_snapshot_preserves_other_backups() {
    local test_tmp
    test_tmp="$(mktemp -d)"
    trap 'rm -rf "$test_tmp"' RETURN

    mkdir -p "$test_tmp/backups/latest" "$test_tmp/backups/historical"
    touch "$test_tmp/backups/latest/old-snapshot"
    touch "$test_tmp/backups/historical/keep-me"

    load_install_functions
    BACKUP_DIR="$test_tmp/backups/latest"
    DRY_RUN=1
    initialize_backup_snapshot
    assert_file_exists "$BACKUP_DIR/old-snapshot" "dry-run should not replace the latest snapshot"

    DRY_RUN=0
    initialize_backup_snapshot

    assert_file_not_exists "$BACKUP_DIR/old-snapshot" "initialization should replace the previous latest snapshot"
    assert_file_exists "$BACKUP_DIR" "initialization should recreate the latest snapshot directory"
    assert_file_exists "$test_tmp/backups/historical/keep-me" "initialization should leave historical backup directories untouched"
}

test_backup_existing_path_dereferences_managed_links() {
    local test_tmp source_file linked_file
    test_tmp="$(mktemp -d)"
    trap 'rm -rf "$test_tmp"' RETURN

    mkdir -p "$test_tmp/home/.dotfiles/zsh"
    source_file="$test_tmp/home/.dotfiles/zsh/.zshrc"
    linked_file="$test_tmp/home/.zshrc"
    printf '%s\n' 'export SNAPSHOT_TEST=1' > "$source_file"
    ln -s "$source_file" "$linked_file"

    load_install_functions
    TARGET_HOME="$test_tmp/home"
    BACKUP_DIR="$test_tmp/home/.dotfiles/backups/latest"
    DRY_RUN=0
    backup_existing_path "$linked_file"

    assert_file_exists "$BACKUP_DIR/.zshrc" "backup should contain the linked config content"
    if [ -L "$BACKUP_DIR/.zshrc" ]; then
        printf 'ASSERTION FAILED: backup should be an independent file, not a symbolic link\n' >&2
        exit 1
    fi
    assert_file_contains "$BACKUP_DIR/.zshrc" 'export SNAPSHOT_TEST=1' "backup should preserve the resolved config content"
}

test_macos_tests_have_skip_guard() {
    assert_file_contains \
        "$ROOT_DIR/tests/install_test.sh" \
        'uname -s' \
        "macOS-specific tests should check the platform before running"
}

test_zshrc_provides_rawcat_escape_hatch() {
    assert_file_contains \
        "$ROOT_DIR/zsh/.zshrc" \
        "rawcat" \
        "zshrc should provide a rawcat alias to bypass bat wrapper"
}

test_editorconfig_exists() {
    assert_file_exists \
        "$ROOT_DIR/.editorconfig" \
        "project should include an .editorconfig for consistent formatting"
}

test_ghostty_theme_assets_exist() {
    assert_file_exists \
        "$ROOT_DIR/ghostty/.config/ghostty/config" \
        "project should ship a managed Ghostty config asset"

    assert_file_exists \
        "$ROOT_DIR/ghostty/.config/ghostty/themes/catppuccin-mocha.conf" \
        "project should ship the Catppuccin Mocha Ghostty theme asset"

    assert_file_contains \
        "$ROOT_DIR/ghostty/.config/ghostty/config" \
        'background-opacity = 0.94' \
        "managed Ghostty config should explicitly restore transparent background"

    assert_file_contains \
        "$ROOT_DIR/ghostty/.config/ghostty/config" \
        'window-padding-x = 12' \
        "managed Ghostty config should use the refined horizontal padding"

}

test_project_has_no_historical_restore_assets() {
    assert_file_not_exists \
        "$ROOT_DIR/scripts/fix-terminal-ghostty.sh" \
        "project should not keep the temporary Terminal/Ghostty restore script"

    assert_file_not_exists \
        "$ROOT_DIR/docs/optimization-plan.md" \
        "project should not keep the completed optimization plan"

    assert_file_not_exists \
        "$ROOT_DIR/docs/superpowers/plans/2026-04-27-install-preserve-env-flag.md" \
        "project should not keep the completed install migration plan"

    assert_file_not_contains \
        "$ROOT_DIR/justfile" \
        'terminal-ghostty-restore:' \
        "justfile should not expose the removed temporary restore flow"

    assert_file_not_contains \
        "$ROOT_DIR/justfile" \
        'clean-backups:' \
        "justfile should not manage historical backup directories"
}

# 原有测试（21 个）
test_zsh_plugin_install_retries_until_success
test_nvim_lazy_manager_is_bootstrapped_by_install_script
test_starship_uses_gruvbox_palette
test_install_script_extends_download_timeouts
test_install_script_links_shell_config_before_optional_network_steps
test_install_script_verifies_new_zsh_session
test_filter_zsh_local_removes_legacy_oh_my_zsh_and_autojump
test_filter_zsh_local_keeps_only_env_assignments_for_preserve_mode
test_merge_env_assignments_preserves_existing_local_config
test_capture_existing_configs_merges_without_truncating_local_file
test_new_mode_is_fresh_and_dry_run_is_non_destructive
test_starship_preset_is_generated_before_preserved_config_is_applied
test_full_install_smoke_test_uses_isolated_home
test_install_script_sources_local_zsh_preserved_file_instead_of_mutating_managed_file
test_zshenv_pins_starship_config
test_zshrc_rebuilds_compinit_when_cached_paths_are_stale
test_terminal_profile_asset_and_import_exist
test_terminal_profile_asset_uses_nerd_font
test_ghostty_uses_catppuccin_theme_file
test_install_script_defaults_to_preserve_env_mode
test_install_script_new_flag_disables_env_preservation

# P0 新增（1 个）
test_copy_current_project_includes_all_essential_files

# P1 新增（6 个）
test_starship_uses_catppuccin_powerline_preset
test_terminal_profile_uses_catppuccin_colors
test_ghostty_theme_matches_starship_palette
test_ghostty_has_no_unused_theme_files
test_git_config_is_managed
test_readme_exists

# P2 新增（11 个）
test_zshrc_does_not_apply_terminal_compatibility_config_to_ghostty
test_nvim_config_uses_non_deprecated_api
test_bootstrap_does_not_install_unused_stow
test_proxy_script_does_not_modify_managed_zshrc
test_zshrc_brew_shellenv_is_not_duplicated
test_nvim_catppuccin_does_not_set_colorscheme_directly
test_starship_scan_timeout_is_not_too_low
test_zshrc_path_additions_check_directory_existence
test_zshrc_completion_loads_synchronously
test_btop_only_downloads_dark_theme
test_terminal_profile_has_python_guard

# P3 新增（15 个）
test_nvim_config_uses_modular_structure
test_ghostty_config_has_keybinds
test_ghostty_config_sets_cursor_style
test_justfile_exists
test_install_uses_single_latest_backup_snapshot
test_initialize_backup_snapshot_preserves_other_backups
test_backup_existing_path_dereferences_managed_links
test_macos_tests_have_skip_guard
test_zshrc_provides_rawcat_escape_hatch
test_editorconfig_exists
test_ghostty_theme_assets_exist
test_project_has_no_historical_restore_assets
test_install_script_has_configure_starship_preset
test_nvim_lsp_uses_handlers_not_setup_handlers
test_starship_format_has_powerline_chars

printf 'install tests passed (%d tests)\n' 54
