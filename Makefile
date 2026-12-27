# 与上游 Makefile 逐字对齐。一个登记偏移：
# ① 部署目标（servers/all/all-all）按 host.nix 的 geo.cities."CN 与 interconnect.name
#    分两组顺序部署，各组都是原版 colmena apply（终端内原生 spinner、每台实时时间）：
#    CN 云主机（非 home-lan）加 --no-substitute，闭包全量由部署端推送（CN 机自拉
#    缓存网络不稳）；home-lan 主机（自带 ncps-client，直连本机 ncps）与其它非 CN
#    主机保持原版行为，目标机自拉缓存补齐。分组不经过 colmena，直接读
#    hosts/<名>/host.nix 的 tags、city 与 interconnect。并行度由 commands/colmena.nix
#    wrapper 的 --parallel 0（不设限）决定，Makefile 不另传。
#    all(=@default) 对应 colmena 内置 default 标签的语义：除 manualDeploy 主机
#    以外的全部节点；all-all(@all) 才含 manualDeploy（ml-laptop/ml-builder/router）。

servers: FORCE
	@$(MAKE) _deploy-tag TAG=@server

all: FORCE
	@$(MAKE) _deploy-tag TAG=@default

all-all: FORCE
	@$(MAKE) _deploy-tag TAG=@all

all-boot: FORCE
	@nix run .#colmena -- apply boot --on @default

all-reboot: FORCE
	@nix run .#colmena -- apply --reboot --on @default-non-local

all-all-reboot: FORCE
	@nix run .#colmena -- apply --reboot --on @non-local

build: FORCE
	@nix run .#colmena -- build

build-default: FORCE
	@nix run .#colmena -- build --on @default

build-x86: FORCE
	@nix run .#colmena -- build --on @x86_64-linux

local: FORCE
	@nix run .#colmena -- apply --on $(shell cat /etc/hostname)

local-reboot: FORCE
	@nix run .#colmena -- apply --reboot --on $(shell cat /etc/hostname)

clean: FORCE
	@nix run .#colmena -- exec -- nixos-cleanup

update: FORCE
	@nix flake update
	@nix run .#nvfetcher

update-nur: FORCE
	@nix flake update nur-xddxdd

push-cache: FORCE
	@attic push zhyi $(shell readlink -f .gcroots/*)

_deploy-tag: FORCE
	@tag=$$(printf '%s' '$(TAG)' | sed 's/^@//'); \
	nodes=""; \
	for d in hosts/*/; do \
		h=$$(basename $$d); \
		if [ "$$tag" = all ] \
			|| { ! grep -q 'manualDeploy = true' $$d/host.nix \
				&& { [ "$$tag" = default ] \
					|| sed -n '/^  tags = /,/];/p' $$d/host.nix | grep -qw "$$tag"; }; }; then \
			nodes="$$nodes $$h"; \
		fi; \
	done; \
	cn=""; other=""; \
	for h in $$nodes; do \
		if grep -q 'geo.cities."CN' hosts/$$h/host.nix \
			&& ! grep -q 'name = "home-lan"' hosts/$$h/host.nix; then \
			cn="$$cn,$$h"; \
		else \
			other="$$other,$$h"; \
		fi; \
	done; \
	cn=$${cn#,}; other=$${other#,}; \
	if [ -z "$$cn" ] && [ -z "$$other" ]; then \
		echo "no nodes match $(TAG)"; exit 1; \
	fi; \
	status=0; \
	if [ -n "$$cn" ]; then \
		echo "=== CN cloud (full push): $$cn ==="; \
		nix run .#colmena -- apply --no-substitute --on "$$cn" || status=1; \
	fi; \
	if [ -n "$$other" ]; then \
		echo "=== home-lan and non-CN (substitute): $$other ==="; \
		nix run .#colmena -- apply --on "$$other" || status=1; \
	fi; \
	exit $$status

FORCE: ;
