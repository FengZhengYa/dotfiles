# 安装所有依赖
[group('setup')]
bootstrap:
    bash bootstrap.sh

# 部署配置文件
[group('setup')]
install *args:
    bash install.sh {{args}}

# 仅部署，跳过 brew
[group('setup')]
install-quick *args:
    bash install.sh --skip-brew {{args}}

# 运行全部测试
[group('test')]
test:
    bash tests/bootstrap_test.sh && bash tests/install_test.sh

# 生成代理配置
[group('setup')]
proxy:
    bash setup-zsh-proxy.sh

# dry-run 预览
[group('utility')]
dry-run:
    bash install.sh --dry-run
