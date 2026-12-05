<div align="center">

<img src="./apps/desktop/src-tauri/icons/128x128@2x.png" alt="轻压 QZip 狐狸应用图标" width="128" height="128" />

# 轻压 · QZip

**免费无广告，好用也好看。**

从压缩到解压，每一步都简单清爽。

`Windows 10 / 11 x64` · `免费开源` · `无广告`

[**下载最新版本**](https://github.com/isunky/QZip/releases/latest) · [查看更新记录](CHANGELOG.md) · [阅读已知问题](KNOWN_ISSUES.md)

</div>

<p align="center">
  <img src="./PIC/ChatGPT%20Image%202026%E5%B9%B47%E6%9C%8827%E6%97%A5%2010_36_35%20(1).png" alt="QZip 首页：拖放文件、压缩文件或打开压缩包" width="92%" />
</p>

## 为什么是 QZip

- **免费开源，没有广告**：核心功能均可免费使用，不设置付费功能墙，也不会用广告打扰你的操作。
- **从应用到文件都好看**：不只重新设计应用界面，也为常见压缩格式准备了独立图标，让资源管理器更加整洁、容易辨认。
- **所有任务集中管理**：压缩、解压和测试任务统一进入任务中心，进度、结果和失败原因不再散落在多个窗口里。
- **完成后再交付结果**：只有任务真正完成后才提交最终压缩包；解压中断时，也会尽量避免把不完整文件混入目标目录。

## 支持的文件类型

每种常见格式都有独立设计的文件图标。关联轻压后，在资源管理器中也能快速区分 ZIP、7Z、RAR、TAR、ISO 等文件。

<p align="center"><img src="./PIC/file-types/png/7z.png" alt="" width="7.6%" /><img src="./PIC/file-types/png/zip.png" alt="" width="7.6%" /><img src="./PIC/file-types/png/rar.png" alt="" width="7.6%" /><img src="./PIC/file-types/png/tar.png" alt="" width="7.6%" /><img src="./PIC/file-types/png/tgz.png" alt="" width="7.6%" /><img src="./PIC/file-types/png/gz.png" alt="" width="7.6%" /><img src="./PIC/file-types/png/xz.png" alt="" width="7.6%" /><img src="./PIC/file-types/png/txz.png" alt="" width="7.6%" /><img src="./PIC/file-types/png/bz2.png" alt="" width="7.6%" /><img src="./PIC/file-types/png/iso.png" alt="" width="7.6%" /><img src="./PIC/file-types/png/cab.png" alt="" width="7.6%" /><img src="./PIC/file-types/png/wim.png" alt="" width="7.6%" /><img src="./PIC/file-types/png/archive.png" alt="" width="7.6%" /></p>

- **创建压缩包**：`7Z`、`ZIP`、`TAR`、`TAR.GZ`、`TAR.XZ`
- **查看和解压**：`7Z`、`ZIP`、`RAR`、`TAR`、`TAR.GZ`、`TAR.XZ`、`GZ`、`XZ`、`BZ2`、`ISO`、`CAB`、`WIM`

## 界面一览

<table>
  <tr>
    <td width="50%"><img src="./PIC/ChatGPT%20Image%202026%E5%B9%B47%E6%9C%8827%E6%97%A5%2010_36_35%20(2).png" alt="创建压缩包" /><br /><sub><b>创建压缩包</b> · 格式、压缩方式与密码按需配置</sub></td>
    <td width="50%"><img src="./PIC/ChatGPT%20Image%202026%E5%B9%B47%E6%9C%8827%E6%97%A5%2010_36_35%20(3).png" alt="解压压缩包" /><br /><sub><b>解压压缩包</b> · 选择目标目录并处理同名文件</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="./PIC/ChatGPT%20Image%202026%E5%B9%B47%E6%9C%8827%E6%97%A5%2010_36_35%20(4).png" alt="浏览压缩包内容" /><br /><sub><b>浏览内容</b> · 在解压前先查看归档内的文件</sub></td>
    <td width="50%"><img src="./PIC/ChatGPT%20Image%202026%E5%B9%B47%E6%9C%8827%E6%97%A5%2010_36_35%20(5).png" alt="任务中心" /><br /><sub><b>任务中心</b> · 集中追踪进行中、已完成与失败任务</sub></td>
  </tr>
</table>

## 下载与安装

轻压支持 Windows 10/11 x64，可以从 [GitHub Releases](https://github.com/isunky/QZip/releases/latest) 下载最新安装包。

> 如果当前 Release 标记为 `unsigned-degraded`，Windows 可能显示“未知发布者”或 SmartScreen 提示。应用界面、压缩解压、“打开方式/QZip”和文件关联仍可正常使用，但 Windows 11 一级现代右键菜单暂不可用。

## 开发者指南

<details>
<summary>展开开发、构建与发布说明</summary>

### 开发环境

| 工具 | 版本 |
| :-- | :-- |
| Node.js | `24.x` |
| pnpm | `11.9.0` |
| Rust | `1.96`（MSVC 工具链） |

```bash
pnpm install
pnpm dev
```

仅启动前端：

```bash
pnpm dev:web
```

### 常用命令

| 目标 | 命令 |
| :-- | :-- |
| 检查代码质量、测试与 Web 构建 | `pnpm check` |
| 拉取 7-Zip Sidecar（Windows x64） | `pnpm sidecar:fetch` |
| 校验 Sidecar 的文件与 SHA-256 | `pnpm sidecar:verify` |
| 验证 7Z 创建、列表、测试、解压与 Unicode 路径 | `pnpm sidecar:test` |
| 查看开发者能力入口 | `cargo run -p qzip-cli -- capabilities` |
| 构建 Windows 安装包 | `pnpm tauri:bundle:windows` |
| 构建 Microsoft Store MSIX 与上传包 | `pnpm tauri:bundle:msix` |
| 验证 MSIX 清单、载荷与上传包 | `pnpm tauri:verify:msix` |

Windows 打包前须先执行 `pnpm sidecar:fetch`。普通开发和 CI 构建不会启用该二进制资源映射，因此无需下载 Sidecar。

### Microsoft Store MSIX

在 GitHub 仓库的 **Actions → Microsoft Store → Run workflow** 手动构建所选分支的 Windows x64 商店包。构建和校验通过后，从本次运行的 **Artifacts** 下载 `qzip-windows-x64-store-submission`，解压后将其中的 `.msixupload` 上传至 Partner Center 的 QZip 产品（Store ID `9NJ9SRBW0G8F`）。构建使用仓库中的版本号和预留包身份，无需配置商店凭据。

`pnpm tauri:bundle:msix` 会构建 Windows x64 Release 可执行文件，并生成：

- `artifacts/msix/QZip-v<版本>-windows-x64.msix`：单架构 MSIX 包；
- `artifacts/msix/QZip-v<版本>-windows-x64.msixupload`：可直接上传到 Partner Center 的上传包；
- `artifacts/msix/checksums-msix-sha256.txt`：构建校验清单。

上传包包含 MSIX 和可用时的 `.appxsym` 公共符号文件。包清单使用 Partner Center 预留的 `Sunky.QZip` 身份（发布者 `CN=974DA2D2-9F3E-4E4C-BD31-E93F54CCB210`）；如身份发生变化，可通过 `QZIP_MSIX_IDENTITY_NAME`、`QZIP_MSIX_PUBLISHER`、`QZIP_MSIX_PUBLISHER_DISPLAY_NAME` 环境变量覆盖。商店提交包按设计不携带第三方签名，Microsoft Store 会在认证后重新签名；直接侧载则需要使用受信任证书签名。

### 项目结构

```text
apps/                 桌面端与开发者 CLI
crates/               压缩后端、安全写入、任务运行时与平台集成
packages/             前端 UI 与共享代码
native/windows/       Windows Shell 与系统集成
scripts/              Sidecar、打包与发布校验脚本
PIC/                  产品界面设计图
docs/                 补充文档
```

### 质量与发布

- `pnpm check` 会依次运行 ESLint、TypeScript、前端测试、Web 构建、Rust 格式检查、Clippy 与 Rust 测试。
- 普通提交只运行 Windows CI。正式发布时在 GitHub Actions 中选择 `patch`、`minor` 或 `major`；工作流会自动同步版本号、创建版本提交、构建 NSIS 安装包并发布稳定 Release。签名凭据有效时发布可信签名版，否则自动发布干净的 `unsigned-degraded` 降级版。
- 取得代码签名 PFX 后，可在本机运行 `powershell.exe -NoProfile -ExecutionPolicy Bypass -File scripts/configure-github-signing.ps1 -PfxPath <PFX 路径>` 配置 GitHub Secrets。自签名证书仅用于内测，不可用于公开可信发布。
- `unsigned-degraded` 版本保留应用界面、核心压缩功能、“打开方式/QZip”和文件关联，但不安装 Windows 11 一级现代右键菜单；具体限制请参阅[已知问题](KNOWN_ISSUES.md)。
- 需求、验收与后续里程碑以[产品需求文档](QZip_PRD_V2.1.md)为权威来源。

</details>

## 文档

- [产品需求与验收](QZip_PRD_V2.1.md)
- [开发计划与完成状态](QZip_TODO_V2.1.md)
- [变更记录](CHANGELOG.md)
- [已知问题](KNOWN_ISSUES.md)
- [隐私说明](PRIVACY.md)
- [卸载说明](UNINSTALL.md)
- [依赖策略](DEPENDENCIES.md)
- [第三方许可证](THIRD_PARTY_LICENSES.md)

## 许可证

本项目采用 [GNU General Public License v3.0 (GPL-3.0-only)](LICENSE) 许可证。
