# 文件路径: ~/.dotfiles/zsh/.zshrc

# 核心编辑器
alias vim="nvim"
alias vi="nvim"
alias v="nvim"

BAT_THEME="Catppuccin Mocha"

# ==========================================
# eza 接管文件列表 (注入图标与色彩)
# ==========================================
alias ls="eza --color=always --icons=always"
alias ll="eza -lh --color=always --icons=always"
alias la="eza -a --color=always --icons=always"
alias lla="eza -lah --color=always --icons=always"
alias tree="eza --tree --level=3 --color=always --icons=always"

# ==========================================
# bat 与 btop 接管系统命令
# ==========================================
unalias cat 2>/dev/null
unalias catn 2>/dev/null

cat() {
    command bat --theme="$BAT_THEME" --style=plain "$@"
}

catn() {
    command bat --theme="$BAT_THEME" --style=numbers,changes "$@"
}

alias rawcat='command cat'

alias top="btop"
alias htop="btop"

export MANPAGER="sh -c 'col -bx | bat -l man -p --theme=\"$BAT_THEME\"'"

# FZF 主题与 fd 搜索引擎
export FZF_DEFAULT_OPTS=" \
--bg=default --bg+=#313244 --spinner=#f5e0dc --hl=#f38ba8 \
--fg=#cdd6f4 --header=#f38ba8 --info=#cba6f7 --pointer=#f5e0dc \
--marker=#f5e0dc --fg+=#cdd6f4 --prompt=#cba6f7 --hl+=#f38ba8"
export FZF_DEFAULT_COMMAND='fd --type f --hidden --exclude .git'

if command -v brew &> /dev/null; then
    eval "$(brew shellenv)"
elif [ -x /opt/homebrew/bin/brew ]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
elif [ -x /usr/local/bin/brew ]; then
    eval "$(/usr/local/bin/brew shellenv)"
fi

HOMEBREW_PREFIX="${HOMEBREW_PREFIX:-/opt/homebrew}"

_source_if_exists() {
    [ -r "$1" ] && source "$1"
}

_source_first_if_exists() {
    local file
    for file in "$@"; do
        if [ -r "$file" ]; then
            source "$file"
            return 0
        fi
    done
    return 1
}

_setup_completion_styles() {
    zmodload zsh/complist 2>/dev/null

    zstyle ':completion:*' verbose yes
    zstyle ':completion:*' group-name ''
    zstyle ':completion:*' menu select
    zstyle ':completion:*' list-dirs-first true
    zstyle ':completion:*' use-cache on
    zstyle ':completion:*' cache-path "$HOME/.cache/zsh/zcompcache"
    zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*'
    zstyle ':completion:*:descriptions' format '%F{yellow}-- %d --%f'
    zstyle ':completion:*:messages' format '%F{magenta}-- %d --%f'
    zstyle ':completion:*:warnings' format '%F{red}-- no matches found --%f'
    zstyle ':completion:*' list-colors \
        'di=38;2;137;180;250' \
        'ln=38;2;203;166;247' \
        'ex=38;2;166;227;161' \
        'fi=38;2;205;214;244' \
        'ma=48;2;49;50;68;38;2;205;214;244'

    zstyle ':fzf-tab:*' show-group full
    zstyle ':fzf-tab:*' use-fzf-default-opts no
    zstyle ':fzf-tab:*' fzf-flags --height=40% --layout=reverse --border
    zstyle ':fzf-tab:*' group-colors \
        $'\033[38;2;137;180;250m' \
        $'\033[38;2;166;227;161m' \
        $'\033[38;2;250;179;135m' \
        $'\033[38;2;203;166;247m' \
        $'\033[38;2;245;194;231m'
}

_load_zsh_completion_stack() {
    (( ${+_ZSH_COMPLETION_STACK_LOADED} )) && return
    typeset -g _ZSH_COMPLETION_STACK_LOADED=1

    [ -d "$HOMEBREW_PREFIX/share/zsh-completions" ] && fpath=("$HOMEBREW_PREFIX/share/zsh-completions" $fpath)
    _setup_completion_styles

    autoload -Uz compinit
    mkdir -p "$HOME/.cache/zsh"
    local zcompdump="$HOME/.cache/zsh/zcompdump"
    local zcompletion_dir="$HOMEBREW_PREFIX/share/zsh-completions"
    local rebuild_zcompdump=0
    if [ -r "$zcompdump" ] && grep -Eq '/(opt/homebrew|usr/local)/share/zsh/site-functions/_' "$zcompdump"; then
        if grep -Eq '/usr/local/share/zsh/site-functions/_' "$zcompdump" && [ "$HOMEBREW_PREFIX" != "/usr/local" ]; then
            rebuild_zcompdump=1
        elif grep -Eq '/opt/homebrew/share/zsh/site-functions/_' "$zcompdump" && [ "$HOMEBREW_PREFIX" != "/opt/homebrew" ]; then
            rebuild_zcompdump=1
        fi
    fi
    if [ ! -r "$zcompdump" ] || [ "$rebuild_zcompdump" -eq 1 ] || { [ -d "$zcompletion_dir" ] && [ "$zcompletion_dir" -nt "$zcompdump" ]; }; then
        compinit -d "$zcompdump"
    else
        compinit -C -d "$zcompdump"
    fi

    _source_first_if_exists \
        "$HOMEBREW_PREFIX/share/fzf-tab/fzf-tab.plugin.zsh" \
        "$HOME/.zsh/plugins/fzf-tab/fzf-tab.plugin.zsh"

    _java_no_class_completion() {
        _arguments -C \
            '(-client -server)-client[select the client VM]' \
            '(-client -server)-server[select the server VM]' \
            '-cp[specify class path]:class path:_files -/' \
            '-classpath[specify class path]:class path:_files -/' \
            '-D-[set a system property]:property' \
            '-jar[run a jar file]:jar file:_files -g "*.jar(-.)"' \
            '-version[print version and exit]' \
            '-showversion[print version and continue]' \
            '-help[print help message]' \
            '-X[print non-standard options]' \
            '-XX-[set advanced VM option]:VM option' \
            '*::argument:_files'
    }
    compdef _java_no_class_completion java
}

_load_zsh_autosuggestions() {
    (( ${+_ZSH_AUTOSUGGESTIONS_LOADED} )) && return
    typeset -g _ZSH_AUTOSUGGESTIONS_LOADED=1

    ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=#6c7086'
    _source_if_exists "$HOMEBREW_PREFIX/share/zsh-autosuggestions/zsh-autosuggestions.zsh"
}

_load_zsh_syntax_highlighting() {
    (( ${+_ZSH_SYNTAX_HIGHLIGHTING_LOADED} )) && return
    typeset -g _ZSH_SYNTAX_HIGHLIGHTING_LOADED=1

    typeset -gA ZSH_HIGHLIGHT_STYLES
    ZSH_HIGHLIGHT_STYLES[unknown-token]='fg=#f38ba8'
    ZSH_HIGHLIGHT_STYLES[reserved-word]='fg=#cba6f7,bold'
    ZSH_HIGHLIGHT_STYLES[alias]='fg=#89b4fa'
    ZSH_HIGHLIGHT_STYLES[builtin]='fg=#89b4fa'
    ZSH_HIGHLIGHT_STYLES[function]='fg=#a6e3a1'
    ZSH_HIGHLIGHT_STYLES[command]='fg=#a6e3a1'
    ZSH_HIGHLIGHT_STYLES[path]='fg=#f9e2af,underline'
    ZSH_HIGHLIGHT_STYLES[globbing]='fg=#f5c2e7'
    _source_if_exists "$HOMEBREW_PREFIX/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
}

_load_zsh_completion_stack
_source_if_exists "$HOME/.zsh/plugins/zsh-defer/zsh-defer.plugin.zsh"
if (( ${+functions[zsh-defer]} )); then
    zsh-defer _load_zsh_autosuggestions
    zsh-defer _load_zsh_syntax_highlighting
else
    _load_zsh_autosuggestions
    _load_zsh_syntax_highlighting
fi

# Apple Terminal does not render Starship's 24-bit palette like Ghostty does.
# Use the ANSI compatibility mapping only there; TERM alone cannot identify it.
if [ "${TERM_PROGRAM:-}" = "Apple_Terminal" ]; then
    export STARSHIP_CONFIG="$HOME/.dotfiles/starship/.config/starship-terminal.toml"
fi

eval "$(starship init zsh)"
eval "$(zoxide init zsh)"

# ==========================================
# 强制开启 UTF-8 字符集支持
# ==========================================
export LANG="en_US.UTF-8"
export LC_ALL="en_US.UTF-8"
[ -d "$HOME/.local/bin" ] && export PATH="$HOME/.local/bin:$PATH"
[ -d "$HOME/.npm-global/bin" ] && export PATH="$HOME/.npm-global/bin:$PATH"

[ -r "$HOME/.dotfiles/local/zshrc.local" ] && source "$HOME/.dotfiles/local/zshrc.local"
