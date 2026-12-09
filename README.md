# Quartus II 13.0 × VS Code 一体化开发工具链使用说明（v2.1）

本工具链将 Quartus II 13.0 的工程创建、顶层切换、引脚配置、RTL 仿真看波形、编译报错跳转、JTAG 烧录与固化转换整合进 VS Code，无需频繁打开 Quartus 图形界面即可完成日常 FPGA 开发。

---

## 1. 环境要求

- **操作系统**：Windows 10（1803 及以上，自带 `tar.exe`）或 Windows 11。
- **Quartus II 13.0（64 位）**：安装目录下需包含 `bin64\quartus_sh.exe`、`quartus_pgm.exe`、`quartus_cpf.exe`、`jtagconfig.exe`。
- **VS Code**：建议安装时勾选将 `code` 加入系统 `PATH`。
- **OSS CAD Suite**（提供 `iverilog` / `vvp` / `gtkwave`）：无需提前手动安装，运行 `安装.cmd` 时支持自动下载解压。
- **USB-Blaster 驱动**：仅上板烧录时需要，Windows 设备管理器中可见即可。

---

## 2. 安装与接入工程

### 第 1 步：一键配置环境

1. 确保已安装 **Quartus II 13.0**。
2. 双击运行根目录下的 **`安装.cmd`**（写入用户级环境变量，无需管理员权限），按提示依次完成：
   - **查找 Quartus**：自动搜索常见安装目录与注册表（未找到时手动输入到 `quartus` 这一层的路径，如 `D:\Quartus_II13.0\quartus`），自动配置 `QUARTUS_ROOTDIR` 与用户 `PATH`。
   - **配置 OSS CAD Suite**：未检测到时可回车自动下载并解压至 `D:\tools\oss-cad-suite`（无 D 盘时解压至 `%LOCALAPPDATA%\tools\oss-cad-suite`）。
   - **检测 VS Code 波形插件**：自动检测是否已装内置波形查看插件；未安装时可回车自动安装免费开源的 VaporView（`lramseyer.vaporview`）并写入推荐默认设置，输入 `n` 跳过也不影响使用 GTKWave。
3. 完成后**完全关闭并重新打开 VS Code** 使环境变量与插件生效。

### 第 2 步：添加或更新工程

1. 双击运行 **`添加工程.cmd`**。
2. 输入工程目录路径（单个工程目录，或装着多个工程的父目录；多个路径可用英文分号 `;` 隔开）。
3. 核对清单后回车确认：
   - **无 `.vscode`** → 自动执行 **`[新增]`**，装入全套任务与脚本；
   - **已有 `.vscode`** → 自动执行 **`[更新覆盖]`**，用最新模板覆盖任务与脚本，并自动保留该工程原有的波形查看器设置。
4. 用 VS Code 打开工程目录，按 `Ctrl+Shift+P` → `Tasks: Run Task`，即可看到全部 **13 个 Quartus 任务**。

> 以后本工具链发布新版本时，重新双击 **`添加工程.cmd`** 输入工程或父目录，即可一键把旧工程全部升级到最新版。

---

## 3. 典型使用流程

### 从零新建一个工程
1. 用 VS Code 打开存放工程的父目录，运行 **`Quartus: 01 新建工程`** → 输入工程名、搜索选择器件型号 → 确认后自动在新窗口打开新工程。
2. 在 `rtl\<工程名>.v` 编写代码；需要新建其他顶层实体时，运行 **`Quartus: 02 新建顶层实体`**（顶部输入模块名敲一次回车即可一步建好并设为顶层）。
3. 在已有模块间切换顶层，运行 **`Quartus: 03 切换顶层实体`**。
4. 仿真验证：运行 **`Quartus: 05 新建 Testbench`** → 在 `tb\<模块>_tb.v` 写激励 → 运行 **`Quartus: 06 运行仿真并看波形`**（可在 **`07 切换波形查看器`** 中自由切换 GTKWave 或 VS Code 内置波形）。
5. 运行 **`Quartus: 04 配置引脚`** 为顶层端口绑定引脚。
6. 按 `Ctrl+Shift+B` 编译，或运行 **`Quartus: 08 编译并烧录`** 一键下载上板。
7. 需要断电保存时，运行 **`Quartus: 11 生成 .pof 固化文件`**。

### 接管已有 Quartus 工程
1. 双击 **`添加工程.cmd`** 输入原工程目录；
2. 用 VS Code 打开该工程，直接 `Ctrl+Shift+B` 编译或运行 **`Quartus: 10 烧录工程 (.sof)`**。

---

## 4. 13 个任务速查

按 `Ctrl+Shift+P` → `Tasks: Run Task` 运行：

| 任务 | 作用与用法 |
| :--- | :--- |
| **`01 新建工程`** | 顶部输入工程名、从 495 个 Cyclone 型号中筛选器件 → 确认后自动生成 `.qpf`/`.qsf`、`rtl\<工程名>.v` 与 `.vscode` 并在新窗口打开。 |
| **`02 新建顶层实体`** | 顶部输入模块名回车一步完成：在 `rtl\` 创建纯注释 `.v`、自动登记 `.qsf`、设为顶层实体并打开编辑器（空回车取消）。 |
| **`03 切换顶层实体`** | 扫描工程内所有 `module` 列序号菜单，选序号写入 `.qsf` 的 `TOP_LEVEL_ENTITY`（直接回车取消）。 |
| **`04 配置引脚`** | 解析顶层端口（支持连写端口），逐个输入引脚号（支持数字脚 `23` 和 BGA 脚 `E1`/`AA12`；回车跳过，`-` 清除约束），自动跨信号防撞脚。 |
| **`05 新建 Testbench`** | 按当前顶层在 `tb\` 创建 `tb\<顶层>_tb.v`（不加入 Quartus 工程，终端提示解析到的端口与时钟/复位信息）。 |
| **`06 运行仿真并看波形`** | `iverilog` + `vvp` 编译仿真并产出 `.vcd`（自动清理顶层激励与子模块重复的信号），按当前设置自动打开波形。 |
| **`07 切换波形查看器`** | 在 `1) gtkwave`（外部窗口）与 `2) vscode`（内置标签页）间切换（直接回车保持当前，输 `1`/`2` 切换），写入 `.vscode\toolchain.json`。 |
| **`08 编译并烧录`** | 顺序执行编译与烧录；编译失败自动中止，绝不误烧旧 `.sof`。 |
| **`09 编译工程`** | 默认构建任务（快捷键 **`Ctrl+Shift+B`**），`quartus_sh --flow compile` 全流程编译，报错自动接入 VS Code「问题」面板点击跳转。 |
| **`10 烧录工程 (.sof)`** | 不重新编译，自动识别 USB-Blaster 与芯片并将 `output_files\<工程>.sof` 通过 JTAG 烧录至 FPGA。 |
| **`11 生成 .pof 固化文件`** | 选择板上配置芯片（`EPCS4`/`EPCS16`/`EPCS64`），校验容量后调用 `quartus_cpf` 生成 `output_files\<工程>.pof`。 |
| **`12 同步任务模板`** | 在多工程父目录下，将根 `.vscode` 模板增量同步到所有带 `.vscode` 的子工程目录。 |
| **`13 环境自检`** | 打印当前 VS Code 窗口内生效的 `QUARTUS_ROOTDIR`、`quartus_sh` 路径与版本号。 |

### 波形查看常用操作
- **VS Code 内置（VaporView）**：打开 `.vcd` 后从左侧 Netlist 点 `+` 添加信号；选中按 `Delete` 删除、按 `1`～`8` 换色、右键 `Format Values` 切进制，`Ctrl + 滚轮` 缩放，`Ctrl + 0` 全局视图。默认开启短信号名、自动刷新与静默会话保存。
- **GTKWave**：左侧 SST 展开层级双击信号添加；菜单 `Time → Zoom → Zoom Full` 全局缩放；滚轮缩放、中键平移、左键放光标。

---

## 5. 注意事项与常见问题

### 使用注意
1. **多 bit 总线分位绑脚**：`04 配置引脚` 支持数字脚与 BGA 脚，但对向量端口（如 `led[3:0]`）按位分别绑脚需直接编辑 `<工程名>.qsf`。
2. **手动新建源文件**：通过 `02 新建顶层实体` 建的文件会自动登记 `.qsf`；手动在文件树新建的 `.v` 请自行在 `.qsf` 补加 `set_global_assignment -name VERILOG_FILE <路径>`。
3. **Testbench 写法**：需在 tb 中包含 `$dumpfile("xxx.vcd");` 与 `$dumpvars(...)` 才会生成波形；默认按 Verilog-2005（`-g2005`）编译，`vvp` 仅打印含 `仿真结束`/`error`/`warning`/`FATAL` 的行。
4. **固化模式**：`11 生成 .pof 固化文件` 产出的是 AS 模式文件（`-m as`）；若需通过 JTAG 口间接固化到 EPCS，请使用 Quartus 转换为 `.jic`。
5. **路径规范**：工程路径请避免中文和空格；需使用 64 位 Quartus II 13.0（含 `bin64\`）。

### 常见问题排查

| 现象 / 报错 | 解决方法 |
| :--- | :--- |
| 找不到 `quartus_sh.exe` 或 `QUARTUS_ROOTDIR` 为空 | 运行 `安装.cmd` 后**完全重启 VS Code**，再跑 `13 环境自检` 确认。 |
| 找不到 `iverilog.exe` / `gtkwave.exe` | 检查 `.vscode\toolchain.json` 的 `ossCadSuite` 路径或重跑 `安装.cmd`。 |
| 切到 `vscode` 看波形提示未检测到插件 | 运行 `安装.cmd` 安装 VaporView 插件（装完重启 VS Code），或用 `07 切换波形查看器` 切回 `gtkwave`。 |
| VaporView 打开 `.vcd` 报错 `Error loading webview` | 完全关闭并重启 VS Code（确保任务管理器无残留 `Code.exe` 进程）。 |
| 提示“找到多个工程” | 用 VS Code 单独打开具体的某一个工程子目录，而非总父目录。 |
| 提示“没检测到下载器 / 没识别到芯片” | 检查 USB 线、开发板电源、JTAG 排线与设备管理器中的 USB-Blaster 驱动。 |

---

> 更新记录见 [CHANGELOG.md](CHANGELOG.md)；维护规范与发版流程见 [DEVELOPER.md](DEVELOPER.md)。
