#!/usr/bin/env bash
# 文件路径: ~/.dotfiles/bootstrap.sh

GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'
HOMEBREW_CURL_RETRIES=8
HOMEBREW_CURL_SPEED_LIMIT=1
HOMEBREW_CURL_SPEED_TIME=120
JETBRAINS_MONO_NERD_FONT_VERSION="3.4.0"
JETBRAINS_MONO_NERD_FONT_URL="https://github.com/ryanoasis/nerd-fonts/releases/download/v${JETBRAINS_MONO_NERD_FONT_VERSION}/JetBrainsMono.zip"

export HOMEBREW_CURL_RETRIES
export HOMEBREW_CURL_SPEED_LIMIT
export HOMEBREW_CURL_SPEED_TIME

echo -e "${BLUE}>>> 开始检查并配置基础环境...${NC}"

load_brew_env() {
    if command -v brew &> /dev/null; then
        eval "$(brew shellenv)"
    elif [ -x /opt/homebrew/bin/brew ]; then
        eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [ -x /usr/local/bin/brew ]; then
        eval "$(/usr/local/bin/brew shellenv)"
    fi
}

# 1. 检查并安装 Xcode 命令行工具
if ! xcode-select -p &> /dev/null; then
    echo "安装 Xcode Command Line Tools..."
    xcode-select --install
    echo "请在弹出的窗口中完成安装后，重新运行此脚本。"
    exit 1
fi

# 2. 检查并安装 Homebrew
if ! command -v brew &> /dev/null; then
    echo "安装 Homebrew..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    load_brew_env
else
    echo -e "${GREEN}✓ Homebrew 已安装${NC}"
    load_brew_env
fi

if ! command -v brew &> /dev/null; then
    echo "未找到 brew，请确认 Homebrew 已安装并重新运行脚本。"
    exit 1
fi

fix_zsh_compinit_permissions() {
    local brew_prefix
    brew_prefix="$(brew --prefix)"

    if ! command -v zsh &> /dev/null; then
        return 0
    fi

    zsh -fc '
        brew_prefix="$1"
        fpath=("$brew_prefix/share/zsh-completions" "$brew_prefix/share/zsh/site-functions" $fpath)
        autoload -Uz compaudit
        compaudit 2>/dev/null
    ' _ "$brew_prefix" | while IFS= read -r dir; do
        [ -n "$dir" ] || continue
        case "$dir" in
            "$brew_prefix"/*)
                if [ -O "$dir" ]; then
                    chmod g-w "$dir"
                    echo -e "${GREEN}✓ 修复 zsh compinit 权限: ${dir}${NC}"
                else
                    echo "跳过 ${dir}: 当前用户不是所有者"
                fi
                ;;
        esac
    done
}

install_brew_cask_with_retry() {
    local cask="$1"
    local attempt
    local max_attempts=3

    for attempt in $(seq 1 "$max_attempts"); do
        echo "正在安装 ${cask}... (第 ${attempt}/${max_attempts} 次)"
        if brew install --cask "${cask}"; then
            return 0
        fi

        if [ "$attempt" -eq "$max_attempts" ]; then
            echo "安装 ${cask} 失败，已达到最大重试次数。"
            return 1
        fi

        echo "安装 ${cask} 失败，清理下载缓存后重试..."
        brew uninstall --cask --force "${cask}" >/dev/null 2>&1 || true
        brew cleanup --prune=all --scrub "${cask}" >/dev/null 2>&1 || true
        sleep 2
    done
}

install_jetbrains_mono_nerd_font() {
    local font_dir="$HOME/Library/Fonts"
    local cache_dir="${TMPDIR:-/tmp}/dotfiles-font-cache"
    local archive_path="$cache_dir/JetBrainsMono.zip"
    local stage_dir="$cache_dir/JetBrainsMono"
    local required_font="$font_dir/JetBrainsMonoNerdFont-Regular.ttf"

    if [ -f "$required_font" ]; then
        echo -e "${GREEN}✓ font-jetbrains-mono-nerd-font 已安装${NC}"
        return 0
    fi

    mkdir -p "$cache_dir" "$stage_dir" "$font_dir"
    rm -rf "$stage_dir"
    mkdir -p "$stage_dir"

    echo "正在安装 font-jetbrains-mono-nerd-font..."
    curl --location \
        --continue-at - \
        --retry "$HOMEBREW_CURL_RETRIES" \
        --retry-all-errors \
        --connect-timeout 30 \
        --max-time 1800 \
        --speed-limit "$HOMEBREW_CURL_SPEED_LIMIT" \
        --speed-time "$HOMEBREW_CURL_SPEED_TIME" \
        --output "$archive_path" \
        "$JETBRAINS_MONO_NERD_FONT_URL"

    unzip -oq "$archive_path" -d "$stage_dir"
    cp "$stage_dir"/*.ttf "$font_dir"/
}

# 3. 核心工具、终端与现代 CLI 全家桶 (包括 eza)
PACKAGES=(
    git just neovim starship fzf zoxide
    eza bat btop fd ripgrep python
    zsh-autosuggestions zsh-syntax-highlighting zsh-completions
)
CASKS=(ghostty)

# 4. 执行幂等安装
for pkg in "${PACKAGES[@]}"; do
    if brew list --formula "$pkg" &>/dev/null; then
        echo -e "${GREEN}✓ ${pkg} 已安装${NC}"
    else
        echo "正在安装 ${pkg}..."
        brew install "${pkg}"
    fi
done

for cask in "${CASKS[@]}"; do
    if brew list --cask "$cask" &>/dev/null; then
        echo -e "${GREEN}✓ ${cask} 已安装${NC}"
    else
        install_brew_cask_with_retry "${cask}"
    fi
done

install_jetbrains_mono_nerd_font

install_pyobjc() {
    if python3 -c "import AppKit" 2>/dev/null; then
        echo -e "${GREEN}✓ PyObjC 已安装${NC}"
        return 0
    fi
    echo "正在安装 PyObjC..."
    if brew install pyobjc-framework-Cocoa 2>/dev/null; then
        echo -e "${GREEN}✓ PyObjC 已通过 Homebrew 安装${NC}"
    elif pip3 install --break-system-packages pyobjc-framework-Cocoa pyobjc-framework-CoreText 2>/dev/null; then
        echo -e "${GREEN}✓ PyObjC 已通过 pip 安装${NC}"
    else
        echo "PyObjC 安装失败，Terminal.app Profile 导入将不可用"
    fi
}
install_pyobjc

fix_zsh_compinit_permissions

echo -e "${BLUE}>>> 基础环境部署完毕！${NC}"
