# Quartus II 13.0 × VS Code 一体化开发工具链使用说明（v2.1）

本工具链通过 **VS Code Tasks + PowerShell 包装脚本 + Quartus CLI + OSS CAD Suite**，将 Quartus II 13.0 的工程创建、顶层切换、引脚配置、RTL 仿真看波形、编译报错跳转、JTAG 烧录与固化转换整合进 VS Code，无需频繁打开 Quartus 图形界面即可完成日常 FPGA 开发。

---

## 1. 环境要求

- **操作系统**：Windows 10（1803 及以上，系统自带 `tar.exe`）或 Windows 11。
- **Quartus II 13.0（64 位）**：安装目录下需包含 `bin64\quartus_sh.exe`、`quartus_pgm.exe`、`quartus_cpf.exe`、`jtagconfig.exe`。
- **VS Code**：建议将 `code` 命令加入系统 `PATH`（新建工程后可自动在新窗口打开）。
- **OSS CAD Suite**（用于 `iverilog` / `vvp` / `gtkwave` 仿真与看波形）：无需提前手动安装，运行 `安装.cmd` 时支持自动下载解压；也可手动解压到 `D:\tools\oss-cad-suite`。
- **硬件驱动（上板时）**：已安装 USB-Blaster 驱动（Windows 设备管理器中可见下载器）。

---

## 2. 安装包目录结构

```text
FPGA_VScode_install/
├── 安装.cmd                    # 入口 1：一键配置环境变量、探测/安装工具链并体检
├── 添加工程.cmd                # 入口 2：向工程批量添加或更新覆盖 .vscode 模板
├── 如何安装.txt                # 极简快速上手提示
└── .vscode/
    ├── tasks.json              # VS Code 13 个标准任务与器件/配置芯片下拉菜单
    ├── toolchain.json          # 记录本机 OSS CAD Suite 路径与默认波形查看器 (waveViewer)
    ├── check-env.ps1           # 完整工具链体检脚本
    ├── quartus-setup.ps1       # 环境自动配置脚本（安装.cmd 调用）
    ├── quartus-attach.ps1      # 工程模板注入脚本（添加工程.cmd 调用）
    ├── quartus-new-project.ps1 # 01 新建工程
    ├── quartus-new-module.ps1  # 02 新建顶层实体
    ├── quartus-set-top.ps1     # 03 切换顶层实体
    ├── quartus-pin.ps1         # 04 配置引脚
    ├── quartus-new-tb.ps1      # 05 新建 Testbench
    ├── quartus-sim.ps1         # 06 运行仿真
    ├── quartus-wave.ps1        # 07 切换波形查看器 / 启动 GTKWave 或 VS Code 看波形
    ├── quartus-build.ps1       # 09 编译工程
    ├── quartus-program.ps1     # 10 JTAG 烧录 .sof
    ├── quartus-pof.ps1         # 11 转换生成 .pof
    ├── quartus-sync.ps1        # 12 模板同步到多个工程子目录
    ├── quartus-gen-devices.ps1 # 从本机 Quartus 重建器件列表
    └── quartus-export.ps1      # 导出可移植分发包（含 .zip）
```

---

## 3. 首次安装与部署

### 第 1 步：配置本机环境

1. 确保已安装 **Quartus II 13.0**。
2. 双击运行安装包根目录下的 **`安装.cmd`**（无需管理员权限，所有环境变量均写入当前用户级）。
3. 脚本会依次自动完成：
   - **查找 Quartus**：自动扫描 `C:/D:` 常见目录及注册表；若未自动找到，按提示手动输入到 `quartus` 这一层的路径（例如 `D:\Quartus_II13.0\quartus`）。
   - **写入环境变量**：设置用户级 `QUARTUS_ROOTDIR`，并将 `<Quartus>\bin64` 加入用户级 `PATH`。
   - **查找/安装 OSS CAD Suite**：若本机未检测到 `iverilog.exe`，提示是否自动从 GitHub 下载最新 Windows x64 版本并解压至 `D:\tools\oss-cad-suite`（无 D 盘时解压至 `%LOCALAPPDATA%\tools\oss-cad-suite`）；默认直接回车即可自动安装，输入 `n` 可跳过。
   - **检测/安装 VS Code 波形插件**：自动检测 VS Code 是否已装波形查看插件；若未安装，提示是否直接安装 `lramseyer.vaporview`（默认直接回车安装，输入 `n` 跳过，不影响 GTKWave 使用），并自动写入 VaporView 默认设置（短信号名、自动刷新、自动静默保存会话）。
   - **更新配置并体检**：设置 `OSS_CAD_SUITE` 环境变量，写入 `.vscode\toolchain.json`，并输出环境检查结果。
4. 配置完成后，**完全关闭并重新打开 VS Code**，使新环境变量生效。

### 第 2 步：添加或更新工程（单工程 / 多工程父目录）

1. 双击运行 **`添加工程.cmd`**。
2. 输入要添加或更新 `.vscode` 的目录路径：
   - 可以是**单个工程目录**（无论是否已有 `.qpf`）；
   - 可以是**包含多个工程的父目录**（脚本会自动识别内含 `.qpf`、已有 `.vscode` 或有 `.v/.sv` 源码的子目录，自动跳过 `db`、`incremental_db`、`output_files`、`simulation`、`tb`、`rtl`、`.vscode`、`.git`）；
   - 支持同时输入多个路径，用英文分号 `;` 隔开。
3. 核对终端列出的目标目录与操作类型：
   - **无 `.vscode`** → `[新增]`（创建 `.vscode` 并复制全套任务与脚本）；
   - **已有 `.vscode`** → `[更新覆盖]`（用最新模板直接覆盖任务与脚本，自动保留该工程原有的 `waveViewer` 波形查看器设置）。
4. 回车确认执行。用 VS Code 打开工程目录，按 `Ctrl+Shift+P` → 输入 `Tasks: Run Task`，即可看到全部 13 个 Quartus 任务。以后工具升级时，重新跑一遍 **`添加工程.cmd`** 即可一键更新所有已有工程。

---

## 4. 典型开发工作流

### 场景 A：从零新建一个 FPGA 工程

1. 用 VS Code 打开存放工程的父目录（已包含 `.vscode`）。
2. 运行 **`Quartus: 01 新建工程`** → 输入工程名、选择器件型号 → 确认后自动在新窗口打开新工程。
3. 在 `rtl\<工程名>.v` 编写代码，或运行 **`Quartus: 02 新建顶层实体`** 在顶部输入模块名回车一步创建 `rtl\<模块名>.v`、自动登记进 `.qsf` 并设为顶层。
4. 如需在已有模块间更换顶层，运行 **`Quartus: 03 切换顶层实体`**。
5. 需要前仿真时：运行 **`Quartus: 05 新建 Testbench`** → 在 `tb\<模块>_tb.v` 编写测试激励 → 运行 **`Quartus: 06 运行仿真并看波形`**（需要切换 GTKWave / VS Code 内置打开时运行 **`Quartus: 07 切换波形查看器`**）。
6. 运行 **`Quartus: 04 配置引脚`** 绑定顶层端口与 FPGA 引脚。
7. 连接开发板和下载器，按 `Ctrl+Shift+B`（编译）或直接运行 **`Quartus: 08 编译并烧录`**。
8. 需要断电保存时，运行 **`Quartus: 11 生成 .pof 固化文件`**。

### 场景 B：接管已有 Quartus 工程

1. 双击 **`添加工程.cmd`**，输入原 Quartus 工程目录。
2. 用 VS Code 打开该工程目录。
3. 直接按 `Ctrl+Shift+B` 编译，或运行 **`Quartus: 10 烧录工程 (.sof)`** 下载上板。

---

## 5. VS Code 13 个任务详解

打开命令面板（`Ctrl+Shift+P`）执行 `Tasks: Run Task`（或终端菜单 → 运行任务）即可选择以下任务：

### `Quartus: 01 新建工程`
- **作用**：通过 `quartus_sh` 执行 Tcl 在当前工作区下新建 `<工程名>\` 子目录，生成规范的 `.qpf`、`.qsf`、`rtl\` 目录及初始顶层模板 `rtl\<工程名>.v`，并自动复制整套 `.vscode\` 模板。
- **操作步骤**：
  1. 输入工程名（仅限字母、数字、下划线，不能以数字开头；同时作为目录名和默认顶层名；直接回车取消）。
  2. 在 495 个 Cyclone 器件下拉列表中搜索选择型号（可输入系列名如 `IV E` 或型号片段如 `EP4CE6` 过滤；按 `Esc` 取消）。
  3. 在终端核对摘要后回车确认，创建完成后自动在新窗口打开该工程。
- **命令行用法**：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .vscode\quartus-new-project.ps1 -Name led -Family "Cyclone IV E" -Device EP4CE6E22C8
  ```
  （支持 `-Top <顶层名>` 指定不同顶层，`-Force` 覆盖已有工程。）

---

### `Quartus: 02 新建顶层实体`
- **作用**：通过 VS Code 顶部输入栏输入模块名回车一步完成：固定在 `rtl\` 下新建纯注释 `.v` 文件（延续手写代码风格）、自动向 `.qsf` 登记 `VERILOG_FILE rtl/<模块名>.v`、直接设为 `TOP_LEVEL_ENTITY`，并在当前 VS Code 窗口打开，全程无需多余选择或终端输入。
- **操作步骤**：在顶部输入框输入模块名后回车即可（仅限字母、数字、下划线，不能以数字开头；直接回车取消）。
- **命令行用法**（命令行不加 `-SetTop` 时可仅创建普通子模块）：
  ```powershell
  powershell -NoProfile -ExecutionPolicy Bypass -File .vscode\quartus-new-module.ps1 -Name uart_tx [-SetTop] [-Force]
  ```

---

### `Quartus: 03 切换顶层实体`
- **作用**：递归扫描工程目录（深度 2，自动排除 `tb`/`db`/`incremental_db`/`output_files`/`simulation`）下 `.v`/`.sv` 中的全部 `module`，选择后写入 `.qsf` 的 `TOP_LEVEL_ENTITY`。
- **操作步骤**：运行后在终端输入模块对应序号回车即可（直接回车取消）。
- **命令行用法**：
  - 仅查看模块列表：`quartus-set-top.ps1 -List`
  - 直接切换：`quartus-set-top.ps1 -Top led_blink`

---

### `Quartus: 04 配置引脚`
- **作用**：读取 `.qsf` 中的 `TOP_LEVEL_ENTITY` 与已有引脚约束，自动解析顶层源码端口（支持逗号连写端口及参数列表嵌套括号，排除 `tb`/`simulation` 等目录），逐个交互录入引脚号并写回 `.qsf`。
- **交互输入规则**：
  - 输入引脚号：同时支持纯数字脚（`23`、`PIN_23`）和 BGA 字母+数字脚（`E1`、`PIN_AA12`，自动规整为大写 `PIN_XXX`）；
  - **直接回车**：跳过该端口，保留原有设置；
  - **输入 `-`**：清除该端口的现有引脚约束。
- **保护机制**：合并 `.qsf` 既有绑定与本次改动进行跨信号引脚防撞脚检测；写入后会提醒尚未绑定引脚的端口清单。
- **命令行用法**：
  - 仅查看当前端口与绑定：`quartus-pin.ps1 -List`
  - 单个绑定：`quartus-pin.ps1 -Signal clk -Pin E1`
  - 批量绑定：`quartus-pin.ps1 -Map "clk=E1,led=23"`

---

### `Quartus: 05 新建 Testbench`
- **作用**：按 `.qsf` 当前顶层实体，在 `tb\` 目录下创建 `tb\<顶层模块>_tb.v`（仅含注释提示的空白文件，不加入 Quartus 工程），并在终端打印解析到的端口数、时钟/复位与参数提示供编写激励参考。
- **注意**：若同名文件已存在会阻止覆盖；命令行下可通过 `-Module <模块名>` 指定其他模块，加 `-Force` 强制覆盖。

---

### `Quartus: 06 运行仿真并看波形`
- **作用**：使用 OSS CAD Suite 的 `iverilog` 编译 testbench 与设计文件，用 `vvp` 执行仿真产出 `.vcd`（自动清理顶层激励与被测子模块重复的信号定义，无需修改 testbench），随后按 `.vscode\toolchain.json` 中的 `waveViewer` 设置自动打开波形（默认 `gtkwave`，可切为 `vscode`）。
- **文件查找规则**：
  - Testbench：优先查找 `tb\<顶层>_tb.v`，若不存在则取 `tb\*_tb.v` 的首个文件。
  - 设计文件：优先读取 `.qsf` 中登记的 `VERILOG_FILE` / `SYSTEMVERILOG_FILE`；仅当 `.qsf` 未登记任何文件时，才回退扫描工程目录 `.v`/`.sv`。
- **VS Code 内置波形（VaporView）常用操作**：
  1. 首次打开 `.vcd` 后从左侧 Netlist 点 `+` 添加需要观察的信号（脚本会自动预建同名 `.json` 会话文件，之后保存或重跑仿真都会静默自动更新，不弹「另存为」窗口，重新打开也会保留上次信号）；
  2. 选中信号按 `Delete` 删除、按 `1`～`8` 换色、右键 `Format Values` 切进制，`Ctrl + 滚轮` 缩放，`Ctrl + 0` 全局视图。
- **GTKWave 常用操作**：
  1. 在左侧 **SST** 面板点击 `>` 展开层级，双击信号添加到波形区；
  2. 点击菜单 **Time → Zoom → Zoom Full** 查看完整波形；
  3. 鼠标滚轮缩放，中键拖动平移，左键放置 Cursor 光标。
- **命令行用法**：`quartus-sim.ps1 [-Tb 路径] [-Top 顶层名] [-Viewer gtkwave|vscode] [-Open]`

---

### `Quartus: 07 切换波形查看器`
- **作用**：在 **`gtkwave`（GTKWave 外部窗口，默认）** 与 **`vscode`（VS Code 内置标签页打开）** 之间切换，结果持久化写入 `.vscode\toolchain.json` 的 `waveViewer` 字段。使用 `vscode` 模式打开波形时若未检测到已安装的波形查看插件，终端会直接报错提示（请通过 `安装.cmd` 安装插件或切回 `gtkwave`）。
- **命令行用法**：
  - 交互切换：`quartus-wave.ps1 -Switch`
  - 直接指定：`quartus-wave.ps1 -Switch -Viewer vscode` / `quartus-wave.ps1 -Switch -Viewer gtkwave`

---

### `Quartus: 08 编译并烧录`
- **作用**：顺序串联执行 `09 编译工程` 与 `10 烧录工程 (.sof)`。
- **保护机制**：只有编译成功（退出码为 0）才会继续烧录，编译失败自动停止，避免误把旧比特流下载到板子上。

---

### `Quartus: 09 编译工程`（默认构建任务：`Ctrl+Shift+B`）
- **作用**：定位当前目录（或唯一子目录）中的 `.qpf`，调用 `quartus_sh --flow compile` 执行完整综合、布局布线与装配流程，生成 `output_files\<工程名>.sof`。
- **问题面板联动**：`Error`、`Critical Warning`、`Warning` 均会自动解析到 VS Code 底部「问题（Problems）」面板，支持直接点击定位到源码出错行。

---

### `Quartus: 10 烧录工程 (.sof)`
- **作用**：不重新编译，直接将已生成的 `output_files\<工程名>.sof` 通过 JTAG 烧录至 FPGA（掉电丢失，适合快速调试）。
- **自动检查流程**：依次确认 `.sof` 存在 → `quartus_pgm -l` 检测 USB-Blaster 下载器 → `jtagconfig` 检测板载芯片 → 执行 `quartus_pgm -m jtag` 下载。
- **命令行用法**：`quartus-program.ps1 [-Project 工程名] [-Sof 自定义sof路径]`

---

### `Quartus: 11 生成 .pof 固化文件`
- **作用**：选择开发板上的配置芯片型号（`EPCS4` / `EPCS16` / `EPCS64`），先校验 `.sof` 大小是否超过配置芯片容量，再调用 `quartus_cpf -c -d <型号>` 转换为 `output_files\<工程名>.pof`。

---

### `Quartus: 12 同步任务模板`
- **作用**：当你在**包含多个工程子目录的父目录（仓库根目录）**修改了根 `.vscode\` 里的任务或脚本后，运行本任务可按 SHA256 哈希比对，将有变动的文件同步覆盖到同一层所有含 `.vscode\` 的工程子目录。
- **命令行预演**（仅查看将更新哪些文件，不实际写入）：`quartus-sync.ps1 -DryRun`

---

### `Quartus: 13 环境自检`
- **作用**：在 VS Code 集成终端内打印当前窗口生效的 `QUARTUS_ROOTDIR`、`quartus_sh.exe` 路径与版本号，用于确认重启 VS Code 后环境变量是否加载成功。

---

## 6. 附带命令行维护脚本

除上述 13 个任务外，`.vscode\` 目录还包含 4 个可按需在 PowerShell 中运行的辅助脚本：

| 脚本 | 典型命令 | 用途 |
| :--- | :--- | :--- |
| `check-env.ps1` | `powershell -NoProfile -ExecutionPolicy Bypass -File .vscode\check-env.ps1` | **全量环境体检**：同时核查 Quartus（`sh`/`pgm`/`cpf`）、`toolchain.json`、OSS CAD Suite（`iverilog`/`vvp`/`gtkwave`）以及当前目录 `.qpf`。 |
| `quartus-wave.ps1` | `powershell -NoProfile -ExecutionPolicy Bypass -File .vscode\quartus-wave.ps1 [-Viewer gtkwave\|vscode]` | **单独打开波形 / 切换查看器**：存在多个 `.vcd` 时列出菜单供选择，按 `toolchain.json` 或 `-Viewer` 打开；加 `-Switch` 切换默认查看器。 |
| `quartus-gen-devices.ps1` | `powershell -NoProfile -ExecutionPolicy Bypass -File .vscode\quartus-gen-devices.ps1` | **重建器件列表**：重新查询本机 Quartus 安装的 Cyclone 器件库并回写 `tasks.json` 的 `inputs` 区块。 |
| `quartus-export.ps1` | `powershell -NoProfile -ExecutionPolicy Bypass -File .vscode\quartus-export.ps1 -NoProjects` | **打包可移植安装包**：导出 `.vscode` 模板、`安装.cmd`、`添加工程.cmd`、`如何安装.txt`（不加 `-NoProjects` 时连同示例工程一起导出，自动剔除编译缓存与大文件）并压缩为 `.zip`。 |

---

## 7. v2.0 已知限制与注意事项

使用 v2.0 时请留意以下边界条件：

1. **多 bit 总线引脚**：`04 配置引脚` 已支持纯数字与 BGA 字母脚、连写端口与跨信号防撞脚，但对于多 bit 向量端口（如 `led[3:0]`）的分位单独绑脚，仍需直接编辑 `<工程名>.qsf`。
2. **手动新增源文件需登记到 `.qsf`**：通过 `02 新建顶层实体` 创建的 `.v` 会自动登记进 `.qsf`；若你在资源管理器中手动新建了 `.v`/`.sv`，请记得同步在 `.qsf` 中补加 `VERILOG_FILE` 行。
3. **仿真与波形查看注意事项**：
   - 必须在 testbench 中手动调用 `$dumpfile("xxx.vcd");` 和 `$dumpvars(0, tb_name);` 才会生成波形文件；若未生成新波形但目录下有旧 `.vcd`，脚本会打开旧波形文件。
   - 若将 `waveViewer` 切换为 `vscode` 但本机尚未安装波形插件，运行时终端会直接提示未安装插件；请先运行 `安装.cmd` 安装插件，或运行 `07 切换波形查看器` 切回 `gtkwave`。
   - 仿真默认使用 `-g2005`，且 `vvp` 终端输出只显示包含 `仿真结束`、`error`、`warning`、`FATAL` 的行；建议在 testbench 结束前加一句 `$display("仿真结束");`。
4. **固化文件烧录模式说明**：
   - `11 生成 .pof 固化文件` 产出的是 **AS（Active Serial）模式**文件，需接板子 AS 接口并使用 `-m as` 烧录；若需通过 JTAG 口间接固化到 EPCS，请用 Quartus 转换生成 `.jic` 后再烧录。
5. **编码与路径规范**：
   - 工程路径请避免使用中文与空格，并确保安装的是带 `bin64\` 目录的 64 位 Quartus II 13.0。
6. **任务 01 取消操作**：
   - 在 `01 新建工程` 的器件下拉框界面，直接按回车会选中列表第一项；如需取消请按 **`Esc`**，或在随后的终端二次确认步骤输入 **`n`**。

---

## 8. 常见问题排查

| 现象 / 报错 | 原因与解决方法 |
| :--- | :--- |
| 找不到 `quartus_sh.exe` 或 `QUARTUS_ROOTDIR` 为空 | 先运行 `安装.cmd`，完成后**完全重启 VS Code**；再运行 `13 环境自检` 验证。 |
| 找不到 `iverilog.exe` / `gtkwave.exe` | 检查 `.vscode\toolchain.json` 中的 `ossCadSuite` 路径是否真实存在 `bin\iverilog.exe`，或重跑 `安装.cmd`。 |
| 切到 `vscode` 看波形时打开的是纯文本 | 本机刚安装完波形插件尚未激活，或手动打开了 `.vcd`；关闭该标签页重新打开（或重载一次 VS Code 窗口）即可；也可运行 `07 切换波形查看器` 切回 `gtkwave`。 |
| 提示“找到多个工程，请进到具体工程目录” | 当前 VS Code 打开的是包含多个工程的父目录；请用 VS Code 单独打开某个具体工程文件夹。 |
| 提示“没检测到下载器（USB-Blaster）” | 检查 USB 线连接、开发板供电，以及 Windows 设备管理器中 USB-Blaster 驱动是否正常安装。 |
| 提示“下载器在线，但没有识别到芯片” | 检查开发板电源开关是否打开、JTAG 排线是否插反或松动。 |
| 运行 `12 同步任务模板` 提示“没有找到带 .vscode 的工程子目录” | 该任务仅在“多工程父目录（含根 `.vscode` 及多个工程子目录）”下生效；在单个工程内运行不会同步兄弟目录。 |

---

## 9. 版本管理与 Commit 规范

本项目统一按**版本号 + 类型**规范管理 Git 提交、标签与变更日志（详见 [CHANGELOG.md](CHANGELOG.md) 与 [VERSION](VERSION)）：

### 版本号规则
- **`vX.0`（大版本 / Major）**：架构升级、核心工作流重构或破坏性变更（如 `v1.0` 初始版本、`v2.0` 架构升级）。
- **`vX.Y`（小版本 / Minor）**：在当前主架构下的新增功能、体验优化与缺陷修复（如 `v2.1`、`v2.2`）。
- **`vX.Y.Z`（可选补丁 / Patch）**：紧急单点热修复（如 `v2.1.1`），日常迭代直接递增 `vX.Y`。

### Commit Message 格式

```text
[v<版本号>] <type>: <简明变更摘要>

- 变更说明 1
- 变更说明 2
```

| `type` | 含义 | 示例 |
| :--- | :--- | :--- |
| `release` | 正式版本发布 | `[v1.0] release: Quartus II 13.0 × VS Code 一体化工具链初始版本` |
| `feat` | 新增功能或任务 | `[v2.1] feat: 新增模块/顶层实体创建任务并自动登记 .qsf` |
| `fix` | 修复缺陷 | `[v2.1] fix: 修复 iverilog 报错前导空格导致问题面板跳转失效` |
| `refactor` | 架构重构 | `[v2.0] refactor: 抽取公共脚本库并升级 BGA/总线引脚配置与 JTAG 固化` |
| `docs` | 文档更新 | `[v2.1] docs: 更新 v2.1 任务说明与排查指南` |
| `chore` | 工程配置/脚本维护 | `[v2.1] chore: 更新器件列表缓存与忽略规则` |

### 发版流程约定
1. 开发大版本时建议从 `main` 切出分支（如 `dev/v2.0`），测试通过后合并回 `main`。
2. 每次发版同步更新 `VERSION` 与 `CHANGELOG.md`，提交后打附注标签并推送：
   ```bash
   git tag -a v2.0 -m "[v2.0] release: ..."
   git push origin main --tags
   ```
3. 仓库内置 [.gitmessage](.gitmessage) 提交模板，可通过以下命令在本地启用：
   ```bash
   git config commit.template .gitmessage
   ```

