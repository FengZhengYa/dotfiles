# Dotfiles

个人 macOS 开发环境配置，管理以下工具：

| 工具 | 配置路径 |
|------|----------|
| Zsh | zsh/.zshrc, zsh/.zshenv |
| Ghostty | ghostty/.config/ghostty/ |
| Neovim | nvim/.config/nvim/ |
| Starship | starship/.config/starship.toml |
| Git | git/.gitconfig |
| Terminal.app | terminal/basic-profile.plist |

## 快速开始

```bash
git clone <repo-url> ~/.dotfiles
cd ~/.dotfiles
./install.sh
```

首次交互式安装会提示输入 Git 提交姓名和邮箱，并把它们保存到
`~/.gitconfig`。该文件会载入仓库的 `git/.gitconfig` 公共设置。
默认重装会沿用已有的独立 Git 配置，只提示输入缺失的身份字段。
非交互式安装和 `--dry-run` 不会提示输入。

## 安装选项

| 标志 | 说明 |
|------|------|
| (默认) | 保留已有 `zshrc.local`，并合并旧 `.zshrc` 中未受项目管理的环境变量 |
| `--new` | 全新安装，不保留旧配置 |
| `--skip-brew` | 跳过 Homebrew 和网络依赖安装 |
| `--dry-run` | 仅打印计划操作，不写入文件 |
| `--home PATH` | 指定目标 home 目录 |

`--dry-run` 与其他选项组合时也不会写入目标目录，包括 `--new --dry-run`。

## 测试

```bash
bash tests/bootstrap_test.sh
bash tests/install_test.sh
```

## 主题

Ghostty 与 Neovim 使用 Catppuccin Mocha；默认 Starship 使用 Catppuccin Latte
调色板，Apple Terminal 使用独立的 ANSI 兼容 Starship 配置。

Neovim 0.11 及以上版本原生识别并高亮 `Justfile`，因此项目不额外安装
`vim-just`。`bootstrap.sh` 会安装 `just` 命令本身。

每次真实安装只维护一份安装前快照：`~/.dotfiles/backups/latest/`。安装器只会
覆盖这个快照，不会扫描或删除其他历史备份目录。`--dry-run` 不会写入快照。
