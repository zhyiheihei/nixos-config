# 磁盘配置：硬件实测与目标

规划**只依据硬件**：RAM 容量、磁盘型号/容量/介质类型、实测磁盘 IOPS 与吞吐、固件类型（UEFI/BIOS）。
不使用「这台机器跑什么服务」「服务占多少内存」「历史上换页多少」这类负载信息做任何决定。
（负载观测单独放在附录，明确不参与规划。）

---

## 1. 规则

1. **swap 策略**：`zramSwap.enable = config.swapDevices == [ ]`。有磁盘 swap 的机器不开 zram；
   没有磁盘 swap 的机器用 zram（50% RAM，zstd）。
2. **swap 尺寸**：`clamp(RAM × 50%, 1 GiB, 16 GiB)`，向上取整到 1 GiB。
   容量不足时取磁盘能给的最大值。介质是 eMMC / SD 的机器不放磁盘 swap。
3. **swap 形态**：独立分区 + `randomEncryption`（dm-crypt plain，aes-xts-plain64，
   每次开机随机密钥，按 `/dev/vdaN` 引用）。无 swapfile，无明文 swap。
   不用 `/dev/disk/by-partuuid/`：udev 只建小写链接，大写 UUID 会直接找不到设备；仓库里
   exam 的 VPS 主机也一律用 `/dev/vdaN`（云盘 virtio 盘符稳定）。
4. **根加密**：可能被人物理接触的机器用 LUKS2（ml-laptop、ml-builder）；
   云 VPS 与单板机不加密。
5. `/` 是 tmpfs，唯一持久化文件系统是 `/nix`；`/nix` 占用磁盘剩余空间。
6. `vm.swappiness`（client 10 / 其余 180）与 `vm.page-cluster`（磁盘 swap 3、zram 0、无 swap 1）
   沿用仓库通用配置，本规划不改。

---

## 2. 硬件实测

测量方法：在目标主机本机执行，测试文件放 `/nix`（btrfs），`chattr +C` 关 CoW 后
`dd oflag=direct` 才真正打到设备（`/var/tmp` 在本舰队是 tmpfs，测出来是内存速度，不能用）。
测量时间 2026-12。

### 2.1 内存与磁盘

| 主机 | RAM | 磁盘 | 容量 | 介质 |
|---|---|---|---|---|
| ml-laptop | 31578 MiB | Samsung MZVL41T0HBLB NVMe | 953.9 GiB | 本地 NVMe（rotational=0） |
| ml-builder | 64122 MiB | Netac NVMe SSD 2TB | 1.82 TiB | 本地 NVMe |
| chromebox | 23918 MiB | KIOXIA-EXCERIA SSD | 465.8 GiB | 本地 NVMe |
| opi5p | 15959 MiB | Great Wall GT50 2TB | 1.86 TiB | 本地 NVMe |
| pve-5700u | 39500 MiB | Intel SSDPEKKF256G7L + QUANXING S101 1T | 238.5 GiB + 954 GiB | 本地 NVMe + SATA SSD |
| greencloud | 7884 MiB | virtio | 60 GiB | 云盘（rotational=1） |
| greencloud-jp | 2915 MiB | virtio + 数据盘 | 40 GiB + 1 TiB | 云盘 |
| tencent | 3909 MiB | virtio | 60 GiB | 云盘 |
| tencent-cn | 1961 MiB | virtio | 50 GiB | 云盘 |
| tencent-zcc | 3908 MiB | virtio | 40 GiB | 云盘 |
| google | 951 MiB | Google PersistentDisk | 30 GiB | 云盘（网络存储） |
| hostdare | 702 MiB | virtio | 10 GiB | 云盘 |
| volcengine | 1958 MiB | virtio | 40 GiB | 云盘 |
| router | 3914 MiB | eMMC mmcblk1 | 28.9 GiB | eMMC |
| venus | 11106 MiB | UFS HN8T15BZGKX016 | 235 GiB | UFS |
| taishanpi | 待测 | SD / eMMC | 待测 | 待测 |

### 2.2 磁盘性能

4K QD1 / QD32 = 随机 4K 写；128K QD1 = 换页批量（`page-cluster=3`）时的块大小；顺序 = 1M QD1。

| 主机 | 4K 写 QD1 | 4K 读 QD1 | 128K 写 | 顺序写 | 顺序读 | 4K 写 QD32 |
|---|---|---|---|---|---|---|
| ml-laptop | 45620 IOPS | 48123 IOPS | 360563 IOPS | 2123 MB/s | 2533 MB/s | 未测 |
| ml-builder | 27159 IOPS | 31685 IOPS | 165374 IOPS | 883 MB/s | 761 MB/s | 110k IOPS |
| chromebox | 29394 IOPS | 41666 IOPS | 382089 IOPS | 1529 MB/s | 1753 MB/s | 68.9k IOPS |
| opi5p | 30693 IOPS | 15713 IOPS | 312958 IOPS | 1942 MB/s | 1464 MB/s | 34.6k IOPS |
| pve-5700u | 26567 IOPS | 14172 IOPS | 141436 IOPS | 588 MB/s | 1088 MB/s | 68.6k IOPS |
| greencloud | 4987 IOPS | 6379 IOPS | 115211 IOPS | 905 MB/s | 990 MB/s | 44.5k IOPS |
| greencloud-jp | 5341 IOPS | 2969 IOPS | 65708 IOPS | 918 MB/s | 828 MB/s | 17.8k IOPS |
| tencent | 2230 IOPS | 4753 IOPS | 35087 IOPS | 350 MB/s | 393 MB/s | 26.3k IOPS |
| tencent-cn | 2152 IOPS | 5074 IOPS | 33394 IOPS | 312 MB/s | 390 MB/s | 未测 |
| tencent-zcc | 2744 IOPS | 2711 IOPS | 34839 IOPS | 288 MB/s | 375 MB/s | 未测 |
| google | **1696 IOPS** | **1183 IOPS** | 20568 IOPS | **94 MB/s** | **77 MB/s** | 未测 |
| hostdare | 9372 IOPS | 10298 IOPS | 172274 IOPS | 1372 MB/s | 1120 MB/s | 未测 |
| volcengine | 2270 IOPS | 2244 IOPS | 29864 IOPS | 104 MB/s | 119 MB/s | 未测 |
| router | 4511 IOPS | 5845 IOPS | 18051 IOPS | 110 MB/s | 109 MB/s | 未测 |
| venus | 5201 IOPS | 5237 IOPS | 79207 IOPS | 563 MB/s | 704 MB/s | 14.9k IOPS |

### 2.3 硬件事实归纳

- 介质分四档：本地 NVMe 4K 随机写 2.6万~4.6万 IOPS；SATA/UFS/eMMC 4.5千~1万；
  云盘 1.7千~5.3千；最慢的 google PersistentDisk 只有 1696 IOPS / 94 MB/s。
- 云盘全部上报 `rotational=1`（虚拟块设备），不代表机械盘；eMMC / UFS 上报 `rotational=0`。
- zram 的标称容量等于 RAM 的一半，压缩比不影响标称值；磁盘 swap 不占 RAM。
- 单板机的启动介质是 SD/eMMC 时，换页写入会直接消耗闪存寿命；UFS 与 NVMe/SATA 不在此列。
- ml-laptop 的磁盘上有另一个操作系统（Windows）占用 303 GiB，本规划只负责其余部分。

---

## 3. 目标

### 3.1 通用规范

| 项 | 目标 |
|---|---|
| 分区表 | 全部 GPT |
| `/boot` | 512 MiB FAT32 ESP，`fmask=0077,dmask=0077,nosuid,nodev,noexec`；BIOS 云主机改 2 MiB `BIOS boot` + 1 GiB ext4 `/boot` |
| `/nix` | btrfs，占用其余全部空间，`compress-force=zstd,autodefrag,nosuid,nodev`；**不用子卷**，文件系统根就是 `/nix`（与 exam 的 VPS 主机一致，`/nix/persistent` 是普通目录，`backup.nix` 的 `/nix` 快照能直接覆盖它） |
| 引导 | UEFI：GRUB `efiSupport`、`device = "nodev"`、`efiInstallAsRemovable`；BIOS：GRUB 写整盘；ARM：extlinux |
| console | 只有 VNC、无串口控制台的云主机（腾讯、火山）写 `console=ttyS0,115200 console=tty0`，让 `/dev/console` 落在 VNC；否则 initrd 出问题时 VNC 全黑、只能看到最后一个画面 |
| swap | 独立分区，`randomEncryption.enable = true` |
| 根加密 | LUKS2 + btrfs（仅 ml-laptop、ml-builder），passphrase + TPM2/FIDO2 |
| trim / scrub | `services.fstrim` 每周；`/nix` 每周 autoScrub；不用 `discard` 挂载选项 |

### 3.2 逐台

尺寸全部来自 §1 第 2 条的算式，`/nix` 取剩余。

**ml-laptop**（31578 MiB RAM → swap 16G）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| p1 | 512M | ESP → `/boot` | vfat | — |
| p2 | 16G | swap | swap | randomEncryption |
| p3 | 634G | `/nix` | btrfs（LUKS 内） | LUKS2 |
| p4 | 16M | Microsoft reserved | — | — |
| p5 | 302G | 另一操作系统 | NTFS | 该系统的加密 |
| p6 | 1G | 该系统的恢复分区 | NTFS | — |

**ml-builder**（64122 MiB RAM → 50% = 32G，封顶 16G）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| p1 | 512M | ESP → `/boot` | vfat | — |
| p2 | 16G | swap | swap | randomEncryption |
| p3 | 1.80T | `/nix` | btrfs（LUKS 内） | LUKS2 |

**chromebox**（23918 MiB RAM → 50% ≈ 12G）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| p1 | 512M | ESP → `/boot` | vfat | — |
| p2 | 12G | swap | swap | randomEncryption |
| p3 | 453G | `/nix` | btrfs | — |

**opi5p**（15959 MiB RAM → 50% ≈ 8G）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| p1 | 512M | ESP → `/boot` | vfat | — |
| p2 | 8G | swap | swap | randomEncryption |
| p3 | 1.85T | `/nix` | btrfs | — |

**pve-5700u**（39500 MiB RAM → 50% ≈ 19G，封顶 16G）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| nvme0n1p1 | 1G | ESP → `/boot` | vfat | — |
| nvme0n1p2 | 16G | swap | swap | randomEncryption |
| nvme0n1p3 | 221G | `/nix` | btrfs | — |
| sda | 954G | 整盘作为一个 PV | LVM | — |

**greencloud**（7884 MiB RAM → 50% ≈ 4G）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| vda1 | 2M | BIOS boot | — | — |
| vda2 | 1G | `/boot` | ext4 | — |
| vda3 | 4G | swap | swap | randomEncryption |
| vda4 | 55G | `/nix` | btrfs | — |

**greencloud-jp**（2915 MiB RAM → 50% ≈ 2G）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| vda1 | 2M | BIOS boot | — | — |
| vda2 | 1G | `/boot` | ext4 | — |
| vda3 | 2G | swap | swap | randomEncryption |
| vda4 | 37G | `/nix` | btrfs | — |
| vdb | 1T | `/data`（额外数据盘） | btrfs | — |

**tencent**（3909 MiB RAM → 50% ≈ 2G）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| vda1 | 2M | BIOS boot | — | — |
| vda2 | 1G | `/boot` | ext4 | — |
| vda3 | 2G | swap | swap | randomEncryption |
| vda4 | 57G | `/nix` | btrfs | — |

**tencent-cn**（1961 MiB RAM → 50% ≈ 1G）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| vda1 | 2M | BIOS boot | — | — |
| vda2 | 1G | `/boot` | ext4 | — |
| vda3 | 1G | swap | swap | randomEncryption |
| vda4 | 48G | `/nix` | btrfs | — |

**tencent-zcc**（3908 MiB RAM → 50% ≈ 2G）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| vda1 | 2M | BIOS boot | — | — |
| vda2 | 1G | `/boot` | ext4 | — |
| vda3 | 2G | swap | swap | randomEncryption |
| vda4 | 37G | `/nix` | btrfs | — |

**google**（951 MiB RAM → 50% ≈ 0.5G，取下限 1G）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| sda1 | 512M | ESP → `/boot` | vfat | — |
| sda2 | 1G | swap | swap | randomEncryption |
| sda3 | 28.5G | `/nix` | btrfs | — |

**hostdare**（702 MiB RAM → 50% ≈ 0.35G，取下限 1G；磁盘容量 10G 也够）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| vda1 | 2M | BIOS boot | — | — |
| vda2 | 512M | ESP → `/boot` | vfat | — |
| vda3 | 1G | swap | swap | randomEncryption |
| vda4 | 8.5G | `/nix` | btrfs | — |

**volcengine**（1958 MiB RAM → 50% ≈ 1G）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| vda1 | 512M | ESP → `/boot` | vfat | — |
| vda2 | 1G | swap | swap | randomEncryption |
| vda3 | 38.5G | `/nix` | btrfs | — |

**venus**（11106 MiB RAM → 50% ≈ 6G；UFS 介质允许磁盘 swap）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| sda1–sda27 | 厂商原样 | 引导 / firmware | — | — |
| sda28 | 6G | swap | swap | randomEncryption |
| sda29 | 228G | `/nix` | btrfs | — |

**router**（3914 MiB RAM，eMMC 介质 → 不放磁盘 swap）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| mmcblk1p1 | 512M | ESP → `/boot` | vfat | — |
| mmcblk1p2 | 28.4G | `/nix` | btrfs | — |
| — | — | 无磁盘 swap，用 zram（50% RAM，zstd） | — | — |

**taishanpi**（RAM 与介质待测；SD/eMMC 按规则不放磁盘 swap）
| 分区 | 大小 | 用途 | 文件系统 | 加密 |
|---|---|---|---|---|
| 待测 | — | `/boot` | vfat | — |
| 待测 | — | `/nix` | btrfs | — |
| — | — | 无磁盘 swap，用 zram | — | — |

### 3.3 重装流程（volcengine 2026-12-09 实测范本）

两种做法，先选路线：

- **全新安装**：布局不符（如 `/boot` 与 `/nix` 位置不对、要改文件系统类型）或盘上无重要数据。
  按下面 1–10 步走，可拿 ram 安装器一步到位。
- **就地迁移**：现有布局已经是 `bios_grub/ESP + /boot + /nix`，**只缺 swap 分区**。
  `btrfs filesystem resize` 在线缩后跟尾追加 swap，`hardware-configuration.nix` 只加
  `swapDevices`，`colmena apply` + 重启即可。已经用这条路完成 hostdare、google、
  greencloud-jp、greencloud。好处：不动数据、不需 RAM 安装器（小内存机只能这么干）、
  需传的新 store 路径只有几十 MB。代价：swap 分区落到盘尾，编号与“全新安装”相反。
  步骤：
  ```
  sfdisk -d /dev/vda > /root/vda-before.sfdisk      # 先存表，出事能回滚
  btrfs filesystem resize <新字节数> /nix           # 新大小 = 原大小 - swap 大小，按 4K 对齐
  sfdisk --no-reread -f /dev/vda <<'TABLE'          # 保留原分区 uuid/名字，只改 vda3 大小并追加 vda4
  ...
  TABLE
  # swap 分区不 mkswap，交给启动时的 randomEncryption
  ```
  `resize` 后可能瞬时看到 `Read-only file system`/`cannot access` 报错，实际仍可写，`touch` 验一下即可。

云 VPS 无法在控制台挂 ISO，只能用 kexec 进 RAM 安装器；控制台重装官方 Debian 只为先拿到一个能 SSH 的系统。

1. **控制台重装成官方 Debian**，配好 root 公钥。
2. **准备 kexec 安装器**：用 `nixos-images` 的 `nixos-kexec-installer-noninteractive-x86_64-linux.tar.gz`（含 `bzImage`、`initrd`、`kexec`、`ip`、`run`）。
   - 它自带的 `run` 往 initrd 尾部追加 gzip/cpio **不生效**：该 initrd 是 xz 压缩的，内核只处理第一个归档。正确做法是 `xz -dc initrd > new-initrd` 解出裸 cpio，再把自建的 `stage.cpio` 追加在末尾。
   - `stage` 里放 `ssh/authorized_keys`、`ssh/ssh_host_*`、`addrs.json`、`routes-v4.json`、`routes-v6.json`、`machine-id`，这些会被安装器的 `restore-state-from-initrd` 拿回 `/etc` 和网络配置。
   - 启动参数：`init=/nix/store/…-nixos-system-nixos-installer-kexec-…/init` + `run` 里的 `kernelParams`，2 GiB 机型加 `zswap.max_pool_percent=0`。
3. **分区**（安装器内，UEFI 机型）：
   ```
   sgdisk --zap-all /dev/vda
   sgdisk -n1:0:+512M -t1:ef00 -c1:boot /dev/vda
   sgdisk -n2:0:+1G    -t2:8200 -c2:swap /dev/vda
   sgdisk -n3:0:0      -t3:8300 -c3:nix  /dev/vda
   mkfs.vfat -F 32 -n boot /dev/vda1
   mkfs.btrfs -L nix -f /dev/vda3        # 不建子卷
   # swap 分区不 mkswap，交给启动时的 randomEncryption
   ```
   BIOS 机型（tencent、tencent-zcc 等）把上面换成：`vda1` 2M `ef02` bios_grub、`vda2` 1G `8300` `/boot`（ext4）、
   `vda3` 2G `8200` swap、`vda4` 剩余 `8300` `/nix`（btrfs）；`mkfs.ext4 -L boot /dev/vda2`。
   `hardware-configuration.nix` 必须与实测布局一致（设备名、有无 swap），否则装完开机报
   `dependency failed` 或跟不到 `/nix`。
4. **挂载**：`mkdir -p /mnt/nix /mnt/boot && mount /dev/vda3 /mnt/nix && mount /dev/vda1 /mnt/boot`。
   不要"把 btrfs 顶层挂到 /mnt 再建 `nix` 子卷"：那样 store 变成两层 `nix/nix/store`，开机 stage-1 报
   `Failed to resolve path /nix/store/…/init in prefix /sysroot`，initrd 直接掉进 emergency shell。
5. **导入闭包**：`nix-store --export $(nix-store -qR <toplevel>) | zstd > all.nar.zst`，rsync 传到目标后
   `zstd -dc | nix-store --import --store /mnt`。必须**一次性成流**（`--export` 保证依赖在前）；
   自己分批拼 chunk 会让 import 以 `path '…' is not valid` 拒绝。
   中转目录放 `/mnt/nix/tx`，**不要放 `/mnt` 或 `/mnt/tx`**：安装器的 `/` 是 tmpfs，2 GiB 机型只剩
   约 1 GiB，传 1 GiB 以上会以 `No space left on device` 中止并向 RAM 写满。
6. **装系统**：`nixos-install --root /mnt --system <toplevel> --no-root-password`（自装 GRUB 到 ESP）。
7. **恢复 `/nix/persistent`**：host key、machine-id、zerotier 身份、`var/lib/nixos` 账户库、服务状态。
8. `umount /mnt/boot && umount /mnt/nix && reboot`。
9. **首次部署时 `mkswap-dev-*` 会失败**，报 `无法初始化设备映射器。dm_mod 内核模块装载了吗？`：
   旧一代内核没带 `dm_mod`（之前不需要 encrypted swap），`colmena apply` 在激活阶段就会
   以 exit 4 报错。这不算失败，新一代已经切过去了，**重启**后 swap 自拉起（`/dev/dm-0`）。
   验证：`ls /run/current-system/kernel-modules/lib/modules/*/kernel/drivers/md/dm-mod.ko.xz`。
10. **首启后补跑一次** `systemctl start rsync-nix-sync-servers`。LTNET mesh 在新装机器上还没收敛，
    该单元会报 `rsync: connection unexpectedly closed`；随后 `nginx`、`knot` 因 `BindReadOnlyPaths`
    指向尚未同步的 `/nix/sync-servers/{acme,ltnet-zones}` 以 226/NAMESPACE 失败，
    `prometheus-knot-exporter` 连带失败（`/run/knot/knot.sock` 不存在）。上游 `rsync-internal.nix` 没有为此声明依赖
    （fork 与 exam 代码一致），补跑一次并 `systemctl restart nginx knot` 即自愈。
11. **验收**：`systemctl --failed` 为空；`swapon --show` 出现加密 swap（`/dev/dm-0`）；
    `zramctl` 为空；`findmnt /nix /boot` 正确；`ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`
    与 `host.nix` 声明的 ed25519 一致；`readlink -f /run/current-system` 与 flake 求值结果一致；
    外部 `curl` 关键 vhost；最后再冷重启一次确认全部单元自愈。
    外部验收要选**没被本地代理干扰的 vantage point**（greencloud 等海外机）：ml-laptop 直连国内的
   443 会被本机代理/MITM 干扰，会出现「自签 cert CN=<主机名>」这种假结果。

### 3.4 汇总

| 主机 | RAM | 磁盘 | `/nix` | 根加密 | swap | 算式 |
|---|---|---|---|---|---|---|
| ml-laptop | 31578 MiB | 953.9G NVMe | 634G | LUKS2 | 16G 加密 | 50% = 15.4 → 16 |
| ml-builder | 64122 MiB | 1.82T NVMe | 1.80T | LUKS2 | 16G 加密 | 50% = 31 → 封顶 16 |
| chromebox | 23918 MiB | 465.8G NVMe | 453G | — | 12G 加密 | 50% = 11.7 → 12 |
| opi5p | 15959 MiB | 1.86T NVMe | 1.85T | — | 8G 加密 | 50% = 7.8 → 8 |
| pve-5700u | 39500 MiB | 238.5G NVMe + 954G SATA | 221G | — | 16G 加密 | 50% = 19.3 → 封顶 16 |
| greencloud | 7884 MiB | 60G 云盘 | 55G | — | 4G 加密 | 50% = 3.8 → 4 |
| greencloud-jp | 2915 MiB | 40G + 1T 云盘 | 37G | — | 2G 加密 | 50% = 1.4 → 2 |
| tencent | 3909 MiB | 60G 云盘 | 57G | — | 2G 加密 | 50% = 1.9 → 2 |
| tencent-cn | 1961 MiB | 50G 云盘 | 48G | — | 1G 加密 | 50% = 0.96 → 1 |
| tencent-zcc | 3908 MiB | 40G 云盘 | 37G | — | 2G 加密 | 50% = 1.9 → 2 |
| google | 951 MiB | 30G 云盘 | 28.5G | — | 1G 加密 | 50% = 0.46 → 下限 1 |
| hostdare | 702 MiB | 10G 云盘 | 8.5G | — | 1G 加密 | 50% = 0.34 → 下限 1 |
| volcengine | 1958 MiB | 40G 云盘 | 38.5G | — | 1G 加密 | 50% = 0.96 → 1 |
| venus | 11106 MiB | 235G UFS | 228G | — | 6G 加密 | 50% = 5.4 → 6 |
| router | 3914 MiB | 28.9G eMMC | 28.4G | — | zram | eMMC 不放磁盘 swap |
| taishanpi | 待测 | 待测 | — | — | zram | SD/eMMC |

磁盘 swap 合计：**88G**（14 台）；2 台（router、taishanpi）用 zram。

### 3.5 落地进度（2026-12-10）

| 主机 | 落地方式 | 实测 | 状态 |
|---|---|---|---|
| volcengine | 全新安装 | vda1 ESP / vda2 1G swap / vda3 38.5G /nix | 完成 |
| tencent | 全新安装 | vda1 2M / vda2 1G /boot / vda3 2G swap / vda4 57G /nix | 完成 |
| tencent-cn | 全新安装 | vda1 2M / vda2 1G /boot / vda3 1G swap / vda4 48G /nix | 完成 |
| tencent-zcc | 全新安装 | vda1 2M / vda2 1G /boot / vda3 2G swap / vda4 37G /nix | 完成 |
| hostdare | 就地迁移 | vda3 8.5G /nix + vda4 1G swap（vda2 512M vfat /boot 原样保留） | 完成 |
| google | 就地迁移 | sda2 28.5G /nix + sda3 1G swap | 完成 |
| greencloud-jp | 就地迁移 | vda3 37G /nix + vda4 2G swap；vdb 1T /data 未动 | 完成 |
| greencloud | 就地迁移 | vda3 55G /nix + vda4 4G swap | 完成 |
| chromebox | 就地迁移 | nvme0n1p2 453G /nix + nvme0n1p3 12G swap（4K 扇区，p1 ESP 原样） | 完成 |
| opi5p | 就地迁移 | nvme0n1p2 1.9T /nix + nvme0n1p3 8G swap；同时删掉旧 4G swapfile | 完成 |
| pve-5700u | 就地迁移 | nvme0n1p2 221.5G /nix + nvme0n1p3 16G swap；同时删掉旧 8G swapfile `/nix/swap/pve.swap` | 完成 |
| venus | 就地迁移（UFS） | sda28（btrfs userdata）228G /nix + sda29 6G swap；引导走 A/B 槽的 boot.img，不用 GRUB | 完成 |
| router | 无需变更 | eMMC 已按规划只用 zram，无磁盘 swap | 完成 |
| ml-builder | 保持现状 | LUKS 内已有 64G 加密 swap，且 p3 在 p2 之后：缩到 16G 只会留下未分配空间，扩给 LUKS 还得搬分区，收益低风险高 | 不改 |
| ml-laptop | 就地迁移（双系统盘） | nvme0n1p2 650G→634G（btrfs 在线缩）+ 新增 nvme0n1p6 16G swap 填在 p2 与 p3 之间的空档；Windows 的 p4（302.4G NTFS）/p5（979M WinRE）一字节未动 | 完成（LUKS 根未做） |
| taishanpi | 待测 | eMMC 容量未测，且板子当前不可达 | 待办 |

所有已完成主机均经冷重启验证：`systemctl --failed` 为空、加密 swap 自动起、zram 关闭、
`readlink -f /run/current-system` 与 flake 求值零漂移。

---

## 附录：负载观测（不参与规划）

以下与规划无关，只作为运维背景记录。任何尺寸都不是由它推出的。

| 主机 | 观测到的换页量 | 30 天内核 OOM 次数 | zram 压缩比 |
|---|---|---|---|
| greencloud-jp | 4857 MiB/天 | 0 | 2.72× |
| tencent | 4573 MiB/天 | 0 | 3.97× |
| router | 1514 MiB/天 | 0 | 2.87× |
| hostdare | 1233 MiB/天 | 111 | 4.38× |
| greencloud | 585 MiB/天 | 0 | 4.03× |
| chromebox | 459 MiB/天 | 0 | 3.25× |
| tencent-cn | 73 MiB/天 | 0 | 2.72× |
| opi5p | 62 MiB/天 | 0 | — |
| google | 52 MiB/天 | 0 | 4.43× |
| volcengine | 2 MiB/天 | 0 | — |
| pve-5700u | 1 MiB/天 | 0 | — |
| ml-laptop / ml-builder / tencent-zcc / venus | 0 | 0 | 未用 |
| taishanpi | 待测 | 待测 | 待测 |

### 3.6 不带 GRUB 的主机（venus）
venus 是手机，引导不走 GRUB：`boot_a`/`boot_b` 两个槽各放一个 `boot.img`（kernel + DTB + initrd +
cmdline，全部在构建期由 `venus-mainline` 的 `nixos/boot-image.nix` 组好放进闭包），
`venus-boot-sync` 在 activation 里把它 dd 进两个槽并读回校验。

- swap 分区照样按本文件第三章的形态做（`sda29`，6 GiB，`randomEncryption`），只是"改分区"要在运行中的
  系统里做：`btrfs filesystem resize` 在线缩 userdata → `sfdisk` 尾部追加 → 只改 `swapDevices`。
- 激活当次 `mkswap-dev-sdaN` 必失败（`/dev/sdaN` 还不存在，磁盘忙无法重读分区表），**重启后自愈**。
- initrd 变化才会触发写槽；写槽后必须重启才生效。
- 万一进 fastboot：`tools/preflight-flash.sh` 过闸 → `scp` 到 Windows `C:\Users\<user>\mi11\`
  → `tools/win-fastboot.sh "flash boot_a|boot_b <img>"` → **`set_active a`** → `reboot`。
  `set_active` 这一步不能少：它顺带清掉该槽的 `unbootable`，否则槽被判不可引导会一直落回 fb。

### 3.7 双系统盘（ml-laptop）

ml-laptop 的 NVMe 上还有 Windows（p3 Microsoft 保留 16M、p4 302.4G NTFS、p5 979M WinRE），
盘尾没有空余：`last-lba` 只比 p5 多 203 个扇区。因此 swap 不能放盘尾，只能从 p2 让出来：

1. `btrfs filesystem resize <新字节数> /nix` 在线缩 p2（缩完 `btrfs filesystem usage` 的
   `Device used` 必须仍在新尺寸内，否则 resize 会失败）
2. `printf 'size=<新扇区数>\n' | sfdisk --no-reread -f -N 2 /dev/nvme0n1`
3. `printf 'start=<空档起点>, size=<swap扇区数>, type=0657FD6D-…, name="swap"\n' | sfdisk --no-reread -f -a /dev/nvme0n1`
   → 新分区拿到下一个编号（本次是 p6），GPT 记录在磁盘顺序上不是递增的，sfdisk 会提示
   "分区表记录没有按磁盘顺序"，属正常，不影响引导（Windows 的 p4/p5 编号与 UUID 都没变，
   `grub.cfg` 里 os-prober 的 Windows 条目仍指向 `A889-8907`/`bootmgfw.efi`）
4. `swapDevices` 用 `/dev/nvme0n1p6`；部署后 udev 有时会立即给出设备节点，
   **不必等重启**就能激活（本次 16G 加密 swap 在激活阶段直接起来了）
5. 改 GPT 前确认 Windows 分区不是 BitLocker（`blkid` 显示 `TYPE="ntfs"` 才是明文；
   显示 `BitLocker` 时改 GPT 可能要恢复密钥，需先与用户确认）

`disk-plan.md` 对 ml-laptop 的"LUKS2 根"目标需要整盘重装（会连 Windows 一起打掉），本次只落地 swap。
