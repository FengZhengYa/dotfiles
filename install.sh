#!/usr/bin/env bash
# 文件路径: ~/.dotfiles/install.sh

set -euo pipefail

SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET_HOME="$HOME"
TARGET_DOTFILES=""
SKIP_BREW=0
DRY_RUN=0
PRESERVE_ENV=1
CATPPUCCIN_BAT_DARK_THEME="Catppuccin Mocha"
CATPPUCCIN_BAT_LIGHT_THEME="Catppuccin Latte"
CATPPUCCIN_BTOP_DARK_THEME="catppuccin_mocha"
CATPPUCCIN_BAT_THEME_BASE_URL="https://raw.githubusercontent.com/catppuccin/bat/main/themes"
CATPPUCCIN_BTOP_THEME_BASE_URL="https://raw.githubusercontent.com/catppuccin/btop/main/themes"
CURL_CONNECT_TIMEOUT_SECONDS=30
CURL_MAX_TIME_SECONDS=600
GIT_HTTP_LOW_SPEED_LIMIT_BYTES=1
GIT_HTTP_LOW_SPEED_TIME_SECONDS=600

usage() {
    cat <<'EOF'
Usage: ./install.sh [--home PATH] [--skip-brew] [--dry-run]

  --home PATH   Use PATH as the target home directory.
  --new         Treat as a brand-new machine and do not preserve old settings.
  --skip-brew   Skip Homebrew and network-backed dependency installation.
  --dry-run     Print planned actions without writing files.
EOF
}

log() {
    printf '>>> %s\n' "$*"
}

run() {
    if [ "$DRY_RUN" -eq 1 ]; then
        printf '[dry-run] %q' "$1"
        shift
        printf ' %q' "$@"
        printf '\n'
    else
        "$@"
    fi
}

run_with_retry() {
    local description="$1"
    local attempts="$2"
    shift 2

    local try=1
    while [ "$try" -le "$attempts" ]; do
        if run "$@"; then
            return 0
        fi

        if [ "$try" -eq "$attempts" ]; then
            log "$description 失败，已达到最大重试次数 ($attempts)"
            return 1
        fi

        log "$description 失败，准备重试 ($try/$attempts)"
        try=$((try + 1))
        sleep 1
    done
}

download_with_curl() {
    run curl \
        --connect-timeout "$CURL_CONNECT_TIMEOUT_SECONDS" \
        --max-time "$CURL_MAX_TIME_SECONDS" \
        -sLo "$1" "$2"
}

run_git_with_network_timeout() {
    run git \
        -c http.lowSpeedLimit="$GIT_HTTP_LOW_SPEED_LIMIT_BYTES" \
        -c http.lowSpeedTime="$GIT_HTTP_LOW_SPEED_TIME_SECONDS" \
        "$@"
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --home)
            TARGET_HOME="$2"
            shift 2
            ;;
        --skip-brew)
            SKIP_BREW=1
            shift
            ;;
        --new)
            PRESERVE_ENV=0
            shift
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            usage
            exit 1
            ;;
    esac
done

if [ ! -d "$TARGET_HOME" ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
        TARGET_HOME="$(cd "$(dirname "$TARGET_HOME")" && pwd)/$(basename "$TARGET_HOME")"
    else
        mkdir -p "$TARGET_HOME"
        TARGET_HOME="$(cd "$TARGET_HOME" && pwd)"
    fi
else
    TARGET_HOME="$(cd "$TARGET_HOME" && pwd)"
fi
TARGET_DOTFILES="$TARGET_HOME/.dotfiles"
BACKUP_DIR="$TARGET_DOTFILES/backups/latest"
LOCAL_DIR="$TARGET_DOTFILES/local"

target_path() {
    printf '%s/%s\n' "$TARGET_HOME" "$1"
}

dotfiles_path() {
    printf '%s/%s\n' "$TARGET_DOTFILES" "$1"
}

same_realpath() {
    [ -e "$1" ] && [ -e "$2" ] && [ "$(realpath "$1")" = "$(realpath "$2")" ]
}

is_desired_link() {
    local target="$1"
    local source="$2"

    [ -L "$target" ] && same_realpath "$target" "$source"
}

ensure_dir() {
    [ "$DRY_RUN" -eq 1 ] && { log "创建目录 $1"; return; }
    mkdir -p "$1"
}

backup_existing_path() {
    local path="$1"

    [ -e "$path" ] || [ -L "$path" ] || return 0

    local relative="${path#$TARGET_HOME/}"
    local backup_path="$BACKUP_DIR/$relative"
    if [ -e "$backup_path" ] || [ -L "$backup_path" ]; then
        log "备份已存在，跳过 $backup_path"
        return 0
    fi
    log "备份 $path -> $backup_path"

    if [ "$DRY_RUN" -eq 0 ]; then
        mkdir -p "$(dirname "$backup_path")"
        cp -R -L -p "$path" "$backup_path"
    fi
}

initialize_backup_snapshot() {
    if [ "$DRY_RUN" -eq 1 ]; then
        log "重建单一安装前快照 $BACKUP_DIR"
        return 0
    fi

    if [ -e "$BACKUP_DIR" ] || [ -L "$BACKUP_DIR" ]; then
        rm -rf "$BACKUP_DIR"
    fi
    mkdir -p "$BACKUP_DIR"
}

merge_env_assignments() {
    local source="$1"
    local destination="$2"
    local temp_file

    [ -s "$source" ] || return 0

    if [ "$DRY_RUN" -eq 1 ]; then
        log "合并环境变量 $source -> $destination"
        return 0
    fi

    mkdir -p "$(dirname "$destination")"
    touch "$destination"
    temp_file="$(mktemp)"

    awk '
        function key(line, value) {
            if (line ~ /^[[:space:]]/) return ""
            value = line
            if (value ~ /^export[[:space:]]+[A-Za-z_][A-Za-z0-9_]*=/) {
                sub(/^export[[:space:]]+/, "", value)
                sub(/=.*/, "", value)
                return value
            }
            if (value ~ /^[A-Za-z_][A-Za-z0-9_]*=/) {
                sub(/=.*/, "", value)
                return value
            }
            return ""
        }
        NR == FNR {
            existing[key($0)] = 1
            print
            next
        }
        {
            k = key($0)
            if (k == "" || !existing[k]) {
                print
                if (k != "") existing[k] = 1
            }
        }
    ' "$destination" "$source" > "$temp_file"
    mv "$temp_file" "$destination"
}

append_block_once() {
    local marker="$1"
    local source="$2"
    local destination="$3"

    [ -s "$source" ] || return 0

    if [ "$DRY_RUN" -eq 1 ]; then
        log "写入保留配置块 $marker -> $destination"
        return 0
    fi

    grep -Fq "$marker" "$destination" 2>/dev/null && return 0
    {
        printf '\n# >>> %s\n' "$marker"
        cat "$source"
        printf '\n# <<< %s\n' "$marker"
    } >> "$destination"
}

remove_managed_local_block() {
    local marker="$1"
    local destination="$2"
    local temp_file

    [ -f "$destination" ] || return 0

    if [ "$DRY_RUN" -eq 1 ]; then
        log "移除旧保留配置块 $marker -> $destination"
        return 0
    fi

    temp_file="$(mktemp)"
    awk -v start="# >>> " -v end="# <<< " -v marker="$marker" '
        index($0, start marker) == 1 { skip = 1; next }
        index($0, end marker) == 1 { skip = 0; next }
        !skip { print }
    ' "$destination" > "$temp_file"
    mv "$temp_file" "$destination"
}

filter_zsh_local() {
    local old_file="$1"
    local managed_file="$2"
    local output_file="$3"

    awk '
        function ends_with_backslash(line) {
            return line ~ /\\[[:space:]]*$/
        }
        function key(line, trimmed) {
            trimmed = line
            sub(/^[[:space:]]+/, "", trimmed)
            if (trimmed ~ /^export[[:space:]]+[A-Za-z_][A-Za-z0-9_]*=/) {
                sub(/^export[[:space:]]+/, "", trimmed)
                sub(/=.*/, "", trimmed)
                return "var:" trimmed
            }
            if (trimmed ~ /^[A-Za-z_][A-Za-z0-9_]*=/) {
                sub(/=.*/, "", trimmed)
                return "var:" trimmed
            }
            if (trimmed ~ /^alias[[:space:]]+[A-Za-z0-9_.-]+=/) {
                sub(/^alias[[:space:]]+/, "", trimmed)
                sub(/=.*/, "", trimmed)
                return "alias:" trimmed
            }
            if (trimmed ~ /^function[[:space:]]+[A-Za-z_][A-Za-z0-9_]*/) {
                sub(/^function[[:space:]]+/, "", trimmed)
                sub(/[[:space:]].*/, "", trimmed)
                return "function:" trimmed
            }
            if (trimmed ~ /^[A-Za-z_][A-Za-z0-9_]*\(\)/) {
                sub(/\(\).*/, "", trimmed)
                return "function:" trimmed
            }
            return ""
        }
        function managed_tool(line) {
            return line ~ /(starship init|zoxide init|brew shellenv|zsh-autosuggestions|zsh-syntax-highlighting|zsh-completions|fzf-tab|zsh-defer)/
        }
        function legacy_shell_framework(line, trimmed) {
            trimmed = line
            sub(/^[[:space:]]+/, "", trimmed)
            return trimmed ~ /^export[[:space:]]+ZSH=/ ||
                   trimmed ~ /^ZSH=/ ||
                   trimmed ~ /^ZSH_THEME=/ ||
                   trimmed ~ /^plugins=\(/ ||
                   trimmed ~ /oh-my-zsh/ ||
                   trimmed ~ /autojump(\.sh| init zsh)/
        }
        NR == FNR {
            k = key($0)
            if (k != "") managed[k] = 1
            next
        }
        skip_continuation {
            if (!ends_with_backslash($0)) skip_continuation = 0
            next
        }
        managed_tool($0) {
            if (ends_with_backslash($0)) skip_continuation = 1
            next
        }
        legacy_shell_framework($0) {
            if (ends_with_backslash($0)) skip_continuation = 1
            next
        }
        {
            k = key($0)
            if (k != "" && managed[k]) {
                if (ends_with_backslash($0)) skip_continuation = 1
                next
            }
            print
        }
    ' "$managed_file" "$old_file" > "$output_file"
}

filter_env_only_zsh_local() {
    local old_file="$1"
    local output_file="$2"

    awk '
        function trimmed(line, value) {
            value = line
            sub(/^[[:space:]]+/, "", value)
            sub(/[[:space:]]+$/, "", value)
            return value
        }
        function has_balanced_quotes(line, tmp, double_quotes, single_quotes) {
            if (line ~ /\\$/) {
                return 0
            }

            tmp = line
            gsub(/\\"/, "", tmp)
            double_quotes = gsub(/"/, "", tmp)

            tmp = line
            single_quotes = gsub(/\047/, "", tmp)

            return ((double_quotes % 2) == 0 && (single_quotes % 2) == 0)
        }
        {
            line = trimmed($0)
            if ($0 ~ /^[[:space:]]/) {
                next
            }
            if (line ~ /^export[[:space:]]+[A-Za-z_][A-Za-z0-9_]*=/ && has_balanced_quotes(line)) {
                print
                next
            }
            if (line ~ /^[A-Za-z_][A-Za-z0-9_]*=/ && has_balanced_quotes(line)) {
                print
            }
        }
    ' "$old_file" > "$output_file"
}

copy_current_project_to_dotfiles() {
    if [ -d "$TARGET_DOTFILES" ] && [ "$(realpath "$SOURCE_DIR")" = "$(realpath "$TARGET_DOTFILES")" ]; then
        log "当前已在 $TARGET_DOTFILES，跳过项目复制"
        return 0
    fi

    log "同步当前项目到 $TARGET_DOTFILES"

    ensure_dir "$TARGET_DOTFILES"
    for item in bootstrap.sh install.sh setup-zsh-proxy.sh git ghostty nvim starship terminal zsh tests; do
        local source_item="$SOURCE_DIR/$item"
        local target_item="$TARGET_DOTFILES/$item"
        [ -e "$source_item" ] || continue

        if [ "$DRY_RUN" -eq 1 ]; then
            log "复制 $source_item -> $target_item"
            continue
        fi

        rm -rf "$target_item"
        cp -R -p "$source_item" "$target_item"
    done
}

load_brew_env() {
    if command -v brew &> /dev/null; then
        eval "$(brew shellenv)"
    elif [ -x /opt/homebrew/bin/brew ]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [ -x /usr/local/bin/brew ]; then
        eval "$(/usr/local/bin/brew shellenv)"
    fi
}

bootstrap_dependencies() {
    if [ "$DRY_RUN" -eq 1 ]; then
        log "dry-run：跳过 Homebrew 依赖安装执行"
        return 0
    fi

    if [ "$SKIP_BREW" -eq 1 ]; then
        log "跳过 Homebrew 依赖安装"
        return 0
    fi

    chmod +x "$TARGET_DOTFILES/bootstrap.sh"
    (cd "$TARGET_DOTFILES" && ./bootstrap.sh)
    load_brew_env
}

install_catppuccin_terminal_themes() {
    if [ "$SKIP_BREW" -eq 1 ]; then
        log "跳过 Catppuccin 终端主题安装"
        return 0
    fi

    if ! command -v bat &> /dev/null; then
        log "未找到 bat，跳过 bat/btop Catppuccin 主题安装"
        return 0
    fi

    log "安装 Catppuccin 终端主题资源"

    local bat_theme_dir
    bat_theme_dir="$(bat --config-dir)/themes"
    run mkdir -p "$bat_theme_dir"
    if [ ! -f "$bat_theme_dir/$CATPPUCCIN_BAT_DARK_THEME.tmTheme" ]; then
        download_with_curl "$bat_theme_dir/$CATPPUCCIN_BAT_DARK_THEME.tmTheme" "$CATPPUCCIN_BAT_THEME_BASE_URL/Catppuccin%20Mocha.tmTheme"
        download_with_curl "$bat_theme_dir/$CATPPUCCIN_BAT_LIGHT_THEME.tmTheme" "$CATPPUCCIN_BAT_THEME_BASE_URL/Catppuccin%20Latte.tmTheme"
        run bat cache --build
    fi

    local btop_theme_dir="$TARGET_HOME/.config/btop/themes"
    run mkdir -p "$btop_theme_dir"
    if [ ! -f "$btop_theme_dir/$CATPPUCCIN_BTOP_DARK_THEME.theme" ]; then
        download_with_curl "$btop_theme_dir/$CATPPUCCIN_BTOP_DARK_THEME.theme" "$CATPPUCCIN_BTOP_THEME_BASE_URL/$CATPPUCCIN_BTOP_DARK_THEME.theme"
    fi

    local btop_conf="$TARGET_HOME/.config/btop/btop.conf"
    run mkdir -p "$(dirname "$btop_conf")"
    if [ ! -f "$btop_conf" ]; then
        if [ "$DRY_RUN" -eq 1 ]; then
            log "写入 $btop_conf"
        else
            printf 'color_theme = "%s"\ntruecolor = True\n' "$CATPPUCCIN_BTOP_DARK_THEME" > "$btop_conf"
        fi
    else
        log "btop.conf 已存在，跳过写入以保留本地配置"
    fi
}

install_or_update_zsh_plugin() {
    local name="$1"
    local repo="$2"
    local plugin_file="$3"
    local plugin_dir="$TARGET_HOME/.zsh/plugins/$name"

    if [ -d "$plugin_dir/.git" ]; then
        log "$name 已安装，检查更新"
        run_with_retry "$name 更新" 3 run_git_with_network_timeout -C "$plugin_dir" pull --ff-only
    elif [ -r "$plugin_dir/$plugin_file" ]; then
        log "$name 已存在，跳过重复安装"
    elif [ -e "$plugin_dir" ]; then
        log "$plugin_dir 已存在但不是预期插件目录，跳过以避免覆盖"
    else
        run mkdir -p "$(dirname "$plugin_dir")"
        run_with_retry "$name 安装" 3 run_git_with_network_timeout clone --depth 1 "$repo" "$plugin_dir"
    fi
}

install_zsh_plugins() {
    if [ "$SKIP_BREW" -eq 1 ]; then
        log "跳过 Zsh 源码插件安装"
        return 0
    fi

    install_or_update_zsh_plugin "fzf-tab" "https://github.com/Aloxaf/fzf-tab.git" "fzf-tab.plugin.zsh"
    install_or_update_zsh_plugin "zsh-defer" "https://github.com/romkatv/zsh-defer.git" "zsh-defer.plugin.zsh"
}

install_nvim_lazy_manager() {
    if [ "$SKIP_BREW" -eq 1 ]; then
        log "跳过 Neovim lazy.nvim 安装"
        return 0
    fi

    if ! command -v git &> /dev/null; then
        log "未找到 git，跳过 lazy.nvim 安装"
        return 0
    fi

    local lazy_dir="$TARGET_HOME/.local/share/nvim/lazy/lazy.nvim"
    local lazy_init="$lazy_dir/lua/lazy/init.lua"

    if [ -r "$lazy_init" ]; then
        log "lazy.nvim 已安装"
        return 0
    fi

    if [ -e "$lazy_dir" ]; then
        log "lazy.nvim 目录不完整，准备重新安装"
        [ "$DRY_RUN" -eq 1 ] || rm -rf "$lazy_dir"
    fi

    run mkdir -p "$(dirname "$lazy_dir")"
    run_with_retry "lazy.nvim 安装" 3 run_git_with_network_timeout clone --filter=blob:none --branch stable https://github.com/folke/lazy.nvim.git "$lazy_dir"
}

verify_zsh_runtime() {
    [ "$DRY_RUN" -eq 1 ] && return 0

    if ! command -v zsh &> /dev/null; then
        log "未找到 zsh，跳过安装后自检"
        return 0
    fi

    if zsh -ic 'whence -w z >/dev/null 2>&1'; then
        log "验证通过：新 Zsh 会话中 z 命令可用"
    else
        log "验证失败：新 Zsh 会话中 z 命令不可用"
    fi

    if zsh -ic 'command -v starship >/dev/null 2>&1 && [ -L "$HOME/.config/starship.toml" ]'; then
        log "验证通过：Starship 已接入托管配置"
    else
        log "验证失败：Starship 托管配置未生效"
    fi

    log "当前正在运行的旧 shell 不会自动刷新；请重新打开终端或执行 exec zsh -l"
}

install_terminal_profile() {
    local terminal_profile_asset="$TARGET_DOTFILES/terminal/basic-profile.plist"
    local terminal_prefs="$TARGET_HOME/Library/Preferences/com.apple.Terminal.plist"
    local profile_script

    [ "$DRY_RUN" -eq 1 ] && { log "导入 Terminal.app Profile"; return 0; }

    [ -f "$terminal_profile_asset" ] || {
        log "未找到 Terminal.app Profile 资产，跳过"
        return 0
    }

    [ "$(uname -s)" = "Darwin" ] || {
        log "非 macOS 环境，跳过 Terminal.app Profile 导入"
        return 0
    }

    if ! command -v python3 &> /dev/null; then
        log "未找到 python3，跳过 Terminal.app Profile 导入"
        return 0
    fi

    if ! python3 -c "import AppKit" 2>/dev/null; then
        log "python3 缺少 PyObjC，跳过 Terminal.app Profile 导入（pip3 install pyobjc-framework-Cocoa）"
        return 0
    fi

    mkdir -p "$(dirname "$terminal_prefs")"

    profile_script="$(
        cat <<'PY'
from AppKit import NSColor, NSFont
from CoreText import CTFontManagerRegisterFontsForURL, kCTFontManagerScopeProcess
from Foundation import NSKeyedArchiver, NSURL
from pathlib import Path
import plistlib
import sys

PROFILE_NAME = "Ghostty Match"
LEGACY_PROFILE_NAME = "Basic"
FONT_SIZE = 13.0
BACKGROUND = "#1e1e2e"
FOREGROUND = "#cdd6f4"
CURSOR = "#f5e0dc"
SELECTION = "#585b70"
PALETTE = [
    "#45475a", "#d20f39", "#40a02b", "#fe640b",
    "#7287fd", "#ea76cb", "#209fb5", "#dce0e8",
    "#585b70", "#d20f39", "#40a02b", "#df8e1d",
    "#7287fd", "#8839ef", "#209fb5", "#a6adc8",
]

def archived_color(hex_value):
    hex_value = hex_value.lstrip('#')
    red = int(hex_value[0:2], 16) / 255.0
    green = int(hex_value[2:4], 16) / 255.0
    blue = int(hex_value[4:6], 16) / 255.0
    color = NSColor.colorWithSRGBRed_green_blue_alpha_(red, green, blue, 1.0)
    return bytes(NSKeyedArchiver.archivedDataWithRootObject_requiringSecureCoding_error_(color, False, None)[0])

def archived_font():
    font_file = Path.home() / "Library/Fonts/JetBrainsMonoNerdFontMono-Regular.ttf"
    if font_file.exists():
        CTFontManagerRegisterFontsForURL(
            NSURL.fileURLWithPath_(str(font_file)),
            kCTFontManagerScopeProcess,
            None,
        )

    for font_name in (
        "JetBrainsMonoNFM-Regular",
        "JetBrainsMonoNLNFM-Regular",
        "JetBrainsMono Nerd Font Mono",
        "JetBrainsMonoNL Nerd Font Mono",
        "JetBrainsMonoNF-Regular",
        "JetBrainsMonoNLNF-Regular",
        "JetBrainsMono Nerd Font",
        "JetBrainsMonoNL Nerd Font",
    ):
        font = NSFont.fontWithName_size_(font_name, FONT_SIZE)
        if font is not None:
            return bytes(NSKeyedArchiver.archivedDataWithRootObject_requiringSecureCoding_error_(font, False, None)[0])

    asset_path = Path(sys.argv[2])
    if asset_path.exists():
        with asset_path.open("rb") as file:
            asset_prefs = plistlib.load(file)
        asset_profile = asset_prefs.get("Window Settings", {}).get("Basic", {})
        font_data = asset_profile.get("Font")
        if font_data:
            return font_data

    raise SystemExit("failed to load a Nerd Font face for Terminal.app")

prefs_path = Path(sys.argv[1])
prefs = {}
if prefs_path.exists():
    with prefs_path.open('rb') as f:
        prefs = plistlib.load(f)

window_settings = prefs.setdefault('Window Settings', {})
for key in list(prefs):
    if key.startswith(':Window Settings:'):
        del prefs[key]

def build_profile(profile_name):
    ansi_names = [
        "Black", "Red", "Green", "Yellow",
        "Blue", "Magenta", "Cyan", "White",
    ]
    profile = {
        'BackgroundColor': archived_color(BACKGROUND),
        'BackgroundSettingsForInactiveWindows': False,
        'BackgroundAlphaInactive': 1.0,
        'BackgroundBlurInactive': 0.0,
        'TextColor': archived_color(FOREGROUND),
        'BoldTextColor': archived_color(FOREGROUND),
        'TextBoldColor': archived_color(FOREGROUND),
        'CursorColor': archived_color(CURSOR),
        'CursorType': 2,
        'CursorBlink': True,
        'SelectionColor': archived_color(SELECTION),
        'DisableANSIColor': False,
        'TerminalType': 'xterm-256color',
        'UseBrightBold': False,
        'Font': archived_font(),
        'FontAntialias': True,
        # Fixed compensation for Terminal.app versus Ghostty font metrics.
        'FontWidthSpacing': 1.106,
        'ProfileCurrentVersion': 2.07,
        'name': profile_name,
        'type': 'Window Settings',
        'useOptionAsMetaKey': True,
    }
    for index, name in enumerate(ansi_names):
        profile[f'ANSI{name}Color'] = archived_color(PALETTE[index])
        profile[f'ANSIBright{name}Color'] = archived_color(PALETTE[index + 8])
    legacy_names = [
        'blackColour', 'redColour', 'greenColour', 'yellowColour',
        'blueColour', 'magentaColour', 'cyanColour', 'whiteColour',
        'brightBlackColour', 'brightRedColour', 'brightGreenColour', 'brightYellowColour',
        'brightBlueColour', 'brightMagentaColour', 'brightCyanColour', 'brightWhiteColour',
    ]
    for key, value in zip(legacy_names, PALETTE):
        profile[key] = archived_color(value)
    return profile

profile_name = PROFILE_NAME
for name in (LEGACY_PROFILE_NAME, profile_name):
    window_settings[name] = build_profile(name)

prefs['Default Window Settings'] = profile_name
prefs['Startup Window Settings'] = profile_name
prefs['MinimumContrast'] = 0.0
prefs['ShowLineMarks'] = False
prefs['AutoMarkPromptLines'] = False

with prefs_path.open('wb') as f:
    plistlib.dump(prefs, f, fmt=plistlib.FMT_BINARY)
PY
    )"
    python3 - "$terminal_prefs" "$terminal_profile_asset" <<<"$profile_script"
    killall cfprefsd >/dev/null 2>&1 || true
    log "Terminal.app Profile 已导入并设为默认"
}

capture_existing_configs() {
    initialize_backup_snapshot
    ensure_dir "$LOCAL_DIR"

    if [ "$PRESERVE_ENV" -eq 1 ]; then
        local old_zshrc
        local filtered_zshrc
        local captured_env
        local unmanaged_env
        old_zshrc="$(target_path .zshrc)"
        filtered_zshrc="$LOCAL_DIR/zshrc.local"
        if [ -r "$old_zshrc" ]; then
            backup_existing_path "$old_zshrc"
            if [ "$DRY_RUN" -eq 1 ]; then
                log "合并环境变量配置 $old_zshrc -> $filtered_zshrc"
            else
                captured_env="$(mktemp)"
                unmanaged_env="$(mktemp)"
                filter_env_only_zsh_local "$old_zshrc" "$captured_env"
                filter_zsh_local "$captured_env" "$SOURCE_DIR/zsh/.zshrc" "$unmanaged_env"
                merge_env_assignments "$unmanaged_env" "$filtered_zshrc"
                rm -f "$captured_env" "$unmanaged_env"
            fi
        fi
        return 0
    fi

    run rm -f "$LOCAL_DIR/zshrc.local" "$LOCAL_DIR/starship.toml.local"
    run rm -rf "$LOCAL_DIR/ghostty" "$LOCAL_DIR/nvim"
}

apply_preserved_configs() {
    remove_managed_local_block "preserved local zsh config" "$(dotfiles_path zsh/.zshrc)"
    remove_managed_local_block "preserved local ghostty config" "$(dotfiles_path ghostty/.config/ghostty/config)"
    remove_managed_local_block "preserved local starship config" "$(dotfiles_path starship/.config/starship.toml)"
    append_block_once "preserved local ghostty config" "$LOCAL_DIR/ghostty/config.local" "$(dotfiles_path ghostty/.config/ghostty/config)"
    append_block_once "preserved local starship config" "$LOCAL_DIR/starship.toml.local" "$(dotfiles_path starship/.config/starship.toml)"

    local local_nvim="$LOCAL_DIR/nvim"
    local managed_nvim
    managed_nvim="$(dotfiles_path nvim/.config/nvim)"
    if [ -d "$local_nvim" ]; then
        while IFS= read -r file; do
            local relative="${file#$local_nvim/}"
            local destination="$managed_nvim/$relative"
            [ -e "$destination" ] && continue
            if [ "$DRY_RUN" -eq 1 ]; then
                log "合并 nvim 非冲突文件 $relative"
            else
                mkdir -p "$(dirname "$destination")"
                cp -R -p "$file" "$destination"
            fi
        done < <(find "$local_nvim" -type f)
    fi
}

replace_with_link() {
    local home_relative="$1"
    local managed_relative="$2"
    local home_path
    local managed_path

    home_path="$(target_path "$home_relative")"
    managed_path="$(dotfiles_path "$managed_relative")"

    if is_desired_link "$home_path" "$managed_path"; then
        log "$home_path 已指向 $managed_path"
        return 0
    fi

    if [ -e "$home_path" ] || [ -L "$home_path" ]; then
        backup_existing_path "$home_path"
        if [ "$DRY_RUN" -eq 1 ]; then
            log "移除旧目标 $home_path"
        else
            rm -rf "$home_path"
        fi
    fi

    run mkdir -p "$(dirname "$home_path")"
    run ln -s "$managed_path" "$home_path"
}

configure_starship_preset() {
    local starship_toml
    starship_toml="$(dotfiles_path starship/.config/starship.toml)"

    if ! command -v starship &> /dev/null; then
        log "未找到 starship，跳过 preset 配置"
        return 0
    fi

    log "生成 Starship catppuccin-powerline preset"
    run starship preset catppuccin-powerline -o "$starship_toml" --force

    # 切换到 Catppuccin Latte 主题
    run sed -i '' "s/palette = 'catppuccin_mocha'/palette = 'catppuccin_latte'/" "$starship_toml"
    # 启用多行模式
    run sed -i '' '/^\[line_break\]/{n;s/disabled = true/disabled = false/;}' "$starship_toml"
    # 添加 scan_timeout
    run sed -i '' '/schema/a\
scan_timeout = 200' "$starship_toml"
}

configure_git() (
    local home_config="$TARGET_HOME/.gitconfig"
    local shared_include='~/.dotfiles/git/.gitconfig'
    local config existing_config="" include_status=1 legacy_link=0

    if [ "$DRY_RUN" -eq 1 ]; then
        log "配置 $home_config 并载入 Git 公共设置"
        return 0
    fi

    if [ -d "$home_config" ]; then
        printf 'Git 配置路径是目录：%s\n' "$home_config" >&2
        return 1
    fi

    # 旧安装直接链接到共享配置，其中的身份不属于本机配置。
    if is_desired_link "$home_config" "$TARGET_DOTFILES/git/.gitconfig" ||
        is_desired_link "$home_config" "$SOURCE_DIR/git/.gitconfig"; then
        legacy_link=1
    fi

    if [ "$PRESERVE_ENV" -eq 1 ] && [ "$legacy_link" -eq 0 ] && [ -f "$home_config" ]; then
        existing_config="$home_config"
        include_status=0
        git config --file "$existing_config" --fixed-value --get include.path "$shared_include" >/dev/null ||
            include_status=$?
        [ "$include_status" -lt 2 ] || return "$include_status"
    fi

    config="$(mktemp "$TARGET_HOME/.gitconfig.XXXXXX")"
    trap 'rm -f "$config"' EXIT

    if [ "$include_status" -eq 1 ]; then
        git config --file "$config" include.path "$shared_include"
    fi
    if [ -n "$existing_config" ]; then
        cat "$existing_config" >> "$config"
    fi

    if [ -t 0 ]; then
        local key label value status
        for key in name email; do
            value=""
            if [ -n "$existing_config" ]; then
                status=0
                value="$(HOME="$TARGET_HOME" git config --file "$existing_config" --includes --get "user.$key")" ||
                    status=$?
                [ "$status" -lt 2 ] || return "$status"
            fi
            [[ "$value" == *[![:space:]]* ]] && continue

            case "$key" in
                name) label="Git 提交姓名" ;;
                email) label="Git 提交邮箱" ;;
            esac
            while [[ "$value" != *[![:space:]]* ]]; do
                IFS= read -r -p "${label}：" value || {
                    printf '\nGit 身份输入已中断。\n' >&2
                    return 1
                }
            done
            git config --file "$config" --replace-all -- "user.$key" "$value"
        done
    fi

    if [ ! -L "$home_config" ] && cmp -s "$config" "$home_config"; then
        return 0
    fi
    if [ "$PRESERVE_ENV" -eq 0 ] && [ "$legacy_link" -eq 0 ] && [ -f "$home_config" ]; then
        backup_existing_path "$home_config"
    fi
    mv -f "$config" "$home_config"
)

link_managed_configs() {
    replace_with_link ".zshenv" "zsh/.zshenv"
    replace_with_link ".zshrc" "zsh/.zshrc"
    replace_with_link ".config/starship.toml" "starship/.config/starship.toml"
    replace_with_link ".config/ghostty" "ghostty/.config/ghostty"
    replace_with_link ".config/nvim" "nvim/.config/nvim"
}

capture_existing_configs
configure_git
copy_current_project_to_dotfiles
bootstrap_dependencies
load_brew_env
configure_starship_preset
apply_preserved_configs
link_managed_configs
install_terminal_profile
install_nvim_lazy_manager

if ! install_catppuccin_terminal_themes; then
    log "Catppuccin 终端主题安装失败，已跳过，不影响基础配置生效"
fi

if ! install_zsh_plugins; then
    log "Zsh 插件安装失败，已跳过，不影响基础配置生效"
fi

verify_zsh_runtime

log "全部完工"
