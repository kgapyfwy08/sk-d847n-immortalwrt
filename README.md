# Skyworth SK-D847N ImmortalWrt (Linux 7.3.4 + MT7916 Wi-Fi 6)

中国移动 **创维 SK-D847N** (ZX279133 双核 A53 + 512 MiB RAM + 256 MiB SPI-NAND + MT7916AN 双频 Wi-Fi 6) 的 **ImmortalWrt 25.12.1 + 主线 Linux 7.3.4** 适配项目.

本项目采用 **无损双系统方案**: 完整保留原厂 `boot` / `kernel0` / `others` / `parameter tags` / `usercfg` / `middleware` / `wlan` 等所有关键分区 (`read-only`), 仅利用原厂空闲的 `kernel1` (32 MiB) 与 `plugin_data` (96 MiB) 启动 ImmortalWrt, 随时可通过 U-Boot 一条命令回退原厂系统.

---

## 功能支持状态

| 模块 | 状态 | 说明 |
| --- | --- | --- |
| CPU / 内存 / NAND | 正常 | ZX279133 2x Cortex-A53 @ 1.0 GHz, 512 MiB DDR3, 256 MiB SPI-NAND |
| 文件系统 (UBI + SquashFS) | 正常 | 标准 SPI-NAND 方案: `SquashFS-XZ` 只读根 (`/rom`, 4.5 MiB) + `UBIFS` 自动扩容可写 `/overlay` (75 MiB), 支持坏块跳过、磨损均衡与 `firstboot` 恢复出厂 |
| 有线网络 | 正常 | 1x 2.5G (RTL8226, LAN1) + 3x 1G (内置交换机 LAN2-4), 默认全口桥接 `br-lan` (`192.168.1.1`) |
| 有线硬件加速 (NPU Flow Offload) | 正常 | 内建 `nftables` + `nft_flow_offload` + 中兴 `ZX279133_FNOFFLOAD`, `fw4` 默认开启 `flags offload` 硬件流表卸载 (`eth0`, `lan0-4`) |
| PCIe 控制器 | 正常 | 逆向原厂 4.19 实现的全新 `pcie-zx279133` 主线驱动 (`pcie0` Gen2 x1 `5.0 GT/s` + `pcie1` Gen1 x1 `2.5 GT/s`) |
| Wi-Fi 6 (MT7916AN) | 正常 | 2.4 GHz (HE20) + 5 GHz (HE80, `CN` 国家码已解锁), 开箱即用 (注: 非联发科 SoC 故无 WED, 由 MT7916 片内 WA/WM 协处理器协助转发) |
| 本机出厂射频校准 & MAC | 自动 | 首次开机自动从原厂 `mtd8 (wlan)` 只读提取本机 `MT7916_EEPROM.bin` (4 KiB), 保留本机独立射频校准参数与真实 MAC |
| 硬件 `reboot` | 正常 | 已启用 `watchdog0`, 执行 `reboot -f` 可完整硬件复位 |
| `sysupgrade` 在线升级 | 正常 | `v1.2.0+` 支持 LuCI 网页 / SSH `sysupgrade` 一键升级 (`sk-d847n-sysupgrade.bin`), 支持保留配置与 `-n` 清空配置, 不触碰原厂分区 |
| LuCI Web / SSH | 正常 | ImmortalWrt 25.12.1 (`http://192.168.1.1`, `root` 默认无密码) |
| 光口 PON / 语音 FXS | 不支持 | 主线内核无中兴私有 PON 协议栈, 建议作为高性能有线+Wi-Fi 6 路由 / AP 使用 |

---

## 刷机前准备

1. **硬件确认**: 仅适用于 **Skyworth SK-D847N** (`non secure boot`, `ZX279133`, `MT7916AN`, 256 MiB SPI-NAND).
2. **TTL 串口线**: 3.3V USB-TTL (115200 8N1), 用于进入 U-Boot.
3. **强烈建议先完整备份原厂分区** (特别是 `mtd1 boot`, `mtd2 kernel0`, `mtd4 others`, `mtd5 parameter tags`, `mtd7 middleware`, `mtd8 wlan`).
4. **电脑网线与 TFTP**:
   - 网线连接电脑与光猫 **2.5G 网口 (LAN1)**;
   - 将电脑网卡 IP 设为 `192.168.1.101/24`;
   - 启动 TFTP 服务器, 并将 Release 中的 `sk-d847n-kernel.itb` 和 `sk-d847n-rootfs.ubi` 放入 TFTP 根目录;
   - 刷机前请核对 `SHA256SUMS`.

---

## 无损双系统刷机步骤 (U-Boot)

> 以下写入地址均为原厂空闲分区 (`kernel1 @ 0x2200000` 和 `plugin_data @ 0x9c00000`), **不会覆盖原厂系统与任何出厂校准数据**.

1. 接好 TTL, 上电后在串口看到 `Hit any key to stop autoboot` 时立即按任意键进入 U-Boot 命令行 (`=>`).
2. 配置 U-Boot 网络并确认 TFTP 连通:
   ```text
   setenv ipaddr 192.168.1.1
   setenv serverip 192.168.1.101
   ```
3. 刷入内核 FIT 镜像到 `kernel1` (`0x2200000`, 擦写大小 `0xa00000` = 10 MiB, 留有充足余量):
   ```text
   tftpboot 0x88000000 sk-d847n-kernel.itb
   nand erase 0x2200000 0xa00000
   nand write 0x88000000 0x2200000 0xa00000
   ```
4. 刷入 ImmortalWrt UBI 根文件系统到 `plugin_data` (`0x9c00000`):
   > **重要**: 首次刷入 UBI (或从旧版 JFFS2 升级到 v1.1.0+ UBI) 时, 必须完整擦除整个 96 MiB 分区 (`0x6000000`), 避免残留数据干扰 UBI 扫描!
   ```text
   tftpboot 0x88000000 sk-d847n-rootfs.ubi
   nand erase 0x9c00000 0x6000000
   nand write 0x88000000 0x9c00000 0x680000
   ```
   *(注: 请根据 `tftpboot` 实际返回的 `Bytes transferred` 确认写入长度, 向上对齐到 `0x20000` (128 KiB) 即可, 当前 `sk-d847n-rootfs.ubi` 为 6.5 MiB = `0x680000`.)*
5. 配置双系统环境变量并保存:
   ```text
   setenv boot_imm 'nand read 0x88000000 0x2200000 0xa00000; bootm 0x88000000'
   setenv boot_stock 'zxboot'
   setenv bootcmd 'run boot_imm'
   saveenv
   ```
6. 立即启动 ImmortalWrt:
   ```text
   run boot_imm
   ```

---

## 首次启动说明

- **管理后台**: `http://192.168.1.1` (SSH 同样为 `192.168.1.1`, 用户名 `root`, 默认无密码, 登录后请第一时间修改密码).
- **默认 Wi-Fi 6 热点**:
  - 2.4 GHz: `SK-D847N-2G` (密码 `12345678`)
  - 5 GHz: `SK-D847N-5G` (密码 `12345678`, 80 MHz HE80)
- **自动出厂校准**: 首次开机时 `/etc/init.d/mt7916-eeprom` (`START=09`) 会自动只读挂载 `/dev/mtdblock8` (`wlan`), 提取本机 4 KiB 射频校准文件到 `/lib/firmware/mediatek/mt7916_eeprom.bin`, 再加载 `mt7915e.ko`. 随后即可通过 `iwinfo` 确认 2.4G / 5G 均已使用本机出厂 MAC.

---

## 后续在线升级 (`sysupgrade`, 无需再接 TTL)

设备已运行 `v1.2.0` 及以上 UBI 版本后, 后续升级只需下载 Release 中的 **`sk-d847n-sysupgrade.bin`**:

- **LuCI 网页升级**: 登录 `http://192.168.1.1` -> `系统` -> `备份与升级` -> 上传 `sk-d847n-sysupgrade.bin` (可勾选或取消勾选"保留配置").
- **SSH 命令行升级**:
  ```bash
  # 保留现有配置升级
  sysupgrade /tmp/sk-d847n-sysupgrade.bin

  # 不保留配置 (清空 /overlay) 升级
  sysupgrade -n /tmp/sk-d847n-sysupgrade.bin
  ```
*(注: `sysupgrade` 仅更新 `ubi0_0 (rootfs)` 与 `mtd3 (kernel1)`, 全程不触碰原厂 `boot` / `kernel0` / `wlan`.)*

---

## 一键回退原厂系统

在 U-Boot 命令行中执行:

- **临时启动一次原厂系统**:
  ```text
  run boot_stock
  ```
- **永久恢复默认启动原厂系统**:
  ```text
  setenv bootcmd 'run boot_stock'
  saveenv
  reset
  ```

---

## 分区表布局 (非破坏性双启动)

| MTD | 分区名 | 起始偏移 | 大小 | 权限 | 用途 |
| --- | --- | --- | --- | --- | --- |
| `mtd1` | `boot` | `0x0000000` | 2 MiB | read-only | 原厂 U-Boot & Env |
| `mtd2` | `kernel0` | `0x0200000` | 32 MiB | read-only | 原厂 Linux 4.19 系统 |
| `mtd3` | `kernel1` | `0x2200000` | 32 MiB | rw | **ImmortalWrt FIT 内核 (`sk-d847n-kernel.itb`)** |
| `mtd4` | `others` | `0x4200000` | 6 MiB | read-only | 原厂私有配置 |
| `mtd5` | `parameter tags` | `0x4800000` | 4 MiB | read-only | 原厂 SN / MAC 等出厂参数 |
| `mtd6` | `usercfg` | `0x4c00000` | 8 MiB | read-only | 原厂用户配置 |
| `mtd7` | `middleware` | `0x5400000` | 4 MiB | read-only | 原厂中间件 |
| `mtd8` | `wlan` | `0x5800000` | 4 MiB | read-only | **原厂 `MT7916_EEPROM.bin` 出厂 RF 校准数据** |
| `mtd9-12` | `phoneapp` / `osgi` | `0x5c00000` | 64 MiB | read-only | 原厂插件分区 |
| `mtd13` | `root` (`plugin_data`) | `0x9c00000` | 96 MiB | rw | **ImmortalWrt UBI 根文件系统 (`sk-d847n-rootfs.ubi`, SquashFS-XZ + UBIFS overlay)** |
| `mtd14` | `awifi` | `0xfc00000` | 4 MiB | read-only | 原厂分区 |

---

## 自行编译固件

本仓库内置 [scripts/build-kernel.sh](scripts/build-kernel.sh)、[scripts/build-rootfs.sh](scripts/build-rootfs.sh) 与 GitHub Actions CI ([.github/workflows/build.yml](.github/workflows/build.yml)), 在 Ubuntu / Fedora 下安装 `aarch64-linux-gnu-gcc`、`u-boot-tools`、`squashfs-tools`、`mtd-utils` 与 `qemu-user-static` 后直接执行:

```bash
./scripts/build-kernel.sh
./scripts/build-rootfs.sh
```

编译产物位于 `out/` 目录:
- `out/sk-d847n-kernel.itb`
- `out/sk-d847n-rootfs.ubi`
- `out/sk-d847n-mt7915e-modules-7.3.4.tar.gz`
- `out/SHA256SUMS`

关于 ZX279133 PCIe 控制器逆向寄存器细节, 可查阅 [docs/zx279133_pcie_spec.md](docs/zx279133_pcie_spec.md).

---

## 致谢

- [cnjn/immortalwrt](https://github.com/cnjn/immortalwrt) (`sr1010-zx279133` 分支提供 ZX279133 主线基础支持)
- [woodnaonly/zx279133-ponwrt-build](https://github.com/woodnaonly/zx279133-ponwrt-build) (提供 SK-D840N Linux 7.3.4 补丁线与 2.5G/内置交换机支持)
- ImmortalWrt & OpenWrt 社区
