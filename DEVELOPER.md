# 开发者维护指南（Developer Guide）

本文档面向本工具链的维护者与开发者，记录仓库内部架构、开发规范、打包脚本及版本发布流程。使用者请直接查看 [README.md](README.md)。

---

## 1. 仓库结构与内部脚本职责

```text
FPGA_VScode/
├── 安装.cmd                    # 调用 .vscode\quartus-setup.ps1
├── 添加工程.cmd                # 调用 .vscode\quartus-attach.ps1
├── 如何安装.txt                # 离线压缩包附带的极简说明
├── README.md                   # 面向使用者的完整说明
├── DEVELOPER.md                # 本文档（面向维护者）
├── CHANGELOG.md                # 版本更新日志
├── VERSION                     # 当前版本号
├── .gitignore                  # 忽略 Quartus/仿真中间产物与缓存
├── .gitmessage                 # Git 提交模板
└── .vscode/
    ├── tasks.json              # VS Code 13 个标准任务与输入定义
    ├── toolchain.json          # OSS CAD Suite 路径与 waveViewer 默认值
    ├── check-env.ps1           # 全量工具链体检脚本
    ├── quartus-setup.ps1       # 环境自动探测、安装与 VS Code 插件配置
    ├── quartus-attach.ps1      # 工程 .vscode 新增 / 更新覆盖脚本
    ├── quartus-new-project.ps1 # 01 新建工程
    ├── quartus-new-module.ps1  # 02 新建顶层实体 / 模块
    ├── quartus-set-top.ps1     # 03 切换顶层实体
    ├── quartus-pin.ps1         # 04 配置引脚
    ├── quartus-new-tb.ps1      # 05 新建 Testbench
    ├── quartus-sim.ps1         # 06 运行仿真（含 VCD 顶层重复信号去重）
    ├── quartus-wave.ps1        # 07 切换波形查看器 / 打开波形
    ├── quartus-build.ps1       # 09 编译工程
    ├── quartus-program.ps1     # 10 JTAG 烧录 .sof
    ├── quartus-pof.ps1         # 11 转换生成 .pof
    ├── quartus-sync.ps1        # 12 多工程父目录模板同步
    ├── quartus-gen-devices.ps1 # 从本机 Quartus 重建器件列表
    └── quartus-export.ps1      # 导出可移植分发包与 .zip
```

---

## 2. 维护与打包命令

| 脚本 | 命令示例 | 用途 |
| :--- | :--- | :--- |
| `check-env.ps1` | `powershell -NoProfile -ExecutionPolicy Bypass -File .vscode\check-env.ps1` | 核查 Quartus（`sh`/`pgm`/`cpf`）、`toolchain.json`、OSS CAD Suite（`iverilog`/`vvp`/`gtkwave`）与 `.qpf`。 |
| `quartus-gen-devices.ps1` | `powershell -NoProfile -ExecutionPolicy Bypass -File .vscode\quartus-gen-devices.ps1` | 查询本机 Quartus Cyclone 器件库并重建 `tasks.json` 的器件列表（注意保留自定义 `moduleName` 输入项）。 |
| `quartus-export.ps1` | `powershell -NoProfile -ExecutionPolicy Bypass -File .vscode\quartus-export.ps1 -NoProjects` | 打包 `.vscode`、`安装.cmd`、`添加工程.cmd`、`如何安装.txt` 并生成可移植 `.zip` 分发包。 |
| `quartus-attach.ps1` | `powershell -NoProfile -ExecutionPolicy Bypass -File .vscode\quartus-attach.ps1 -Path "D:\FPGA_Projects" -Yes` | 非交互模式批量向已有工程新增或更新覆盖 `.vscode`。 |

---

## 3. 脚本编码与兼容性规范

1. **PowerShell 5.1 编码要求**：`.vscode\*.ps1` 含中文字符时**必须保存为 UTF-8 with BOM**，否则 Windows PowerShell 5.1 会按系统 GBK 解析导致语法报错。
2. **数据与配置文件编码**：`.qsf`、`toolchain.json`、生成的 `.v` 文件统一使用 **UTF-8 without BOM**。
3. **空参数防丢失**：VS Code `tasks.json` 调用 `.ps1` 传入可为空的 `promptString` 时，通过 `-Sel "${input:...}|..."` 拼接传递，避免 Windows 命令行丢弃空参数。
4. **模板自包含**：`quartus-new-project.ps1`、`quartus-attach.ps1`、`quartus-sync.ps1` 均动态扫描 `.vscode` 下的文件，新增 `quartus-*.ps1` 无需手动维护文件名白名单。

---

## 4. 版本管理与 Commit 规范

### 版本号体系（通过 Git Tag、`VERSION` 与 `CHANGELOG.md` 管理）
- **`vX.0`（大版本 / Major）**：架构升级、核心工作流重构或重大功能变化（如 `v1.0`、`v2.0`）。
- **`vX.Y`（小版本 / Minor）**：当前架构下的功能新增、体验优化与缺陷修复（如 `v2.1`、`v2.2`）。
- **`vX.Y.Z`（可选补丁 / Patch）**：紧急单点热修复。

### Commit Message 格式

```text
<type>: <简明变更摘要>

- 变更说明 1
- 变更说明 2
```

| `type` | 含义 | 示例 |
| :--- | :--- | :--- |
| `release` | 正式版本发布 | `release: v2.0 新增顶层创建任务、修复引脚配置并升级波形查看` |
| `feat` | 新增功能或任务 | `feat: 添加工程.cmd 支持自动识别新增与更新覆盖 .vscode` |
| `fix` | 修复缺陷 | `fix: 修复某脚本边界异常` |
| `refactor` | 架构重构 | `refactor: 重构公共脚本库` |
| `docs` | 文档更新 | `docs: 拆分用户 README 与开发者指南 DEVELOPER.md` |
| `chore` | 配置或工程维护 | `chore: 更新忽略规则` |

### 发版流程
1. 大版本建议从 `main` 切出 `dev/vX.0` 分支开发测试，小版本可直接验证后提交。
2. 更新 `VERSION`、`CHANGELOG.md` 与 `README.md` 标题中的版本号（面向用户的改动同步更新 `README.md` 正文）。
3. 提交后打附注标签并推送：
   ```bash
   git tag -a vX.Y -m "vX.Y: <版本摘要>"
   git push origin main --tags
   ```
4. 启用本地提交模板：
   ```bash
   git config commit.template .gitmessage
   ```
