# 更新日志（Changelog）

本项目按版本号组织更新与提交，版本规则见 `README.md` 中的「版本与 Commit 规范」。

## [v2.1] - 2026-12-09

### 功能优化（Changed）
- 升级 `添加工程.cmd`（`.vscode/quartus-attach.ps1`）：自动识别目标目录是否已有 `.vscode`——无 `.vscode` 执行 **`[新增]`**，已有 `.vscode` 执行 **`[更新覆盖]`**（直接用最新模板覆盖任务与脚本，不再堆积 `.bak` 备份文件，同时保留各工程原有的 `waveViewer` 设置与其他非模板文件）。
- 扫描父目录子工程时新增识别已有 `.vscode` 的子目录，并自动跳过模板来源目录本身防止误覆盖；新增 `-Path` / `-Yes` 命令行参数便于批量脚本调用。
- 拆分文档：精简 `README.md` 为纯面向使用者的操作手册，将内部脚本说明、编码规范、打包命令与版本提交规范独立归档至 `DEVELOPER.md`。

## [v2.0] - 2026-12-09

### 新增功能（Added）
- 统一源码目录：`.vscode/quartus-new-project.ps1` 新建工程生成的初始顶层文件改放至 `rtl\<工程名>.v` 并登记 `rtl/<工程名>.v`，与后续新建模块保持同一目录。
- 新增 **`Quartus: 02 新建顶层实体`** 任务与 `.vscode/quartus-new-module.ps1`：在 VS Code 顶部输入栏输入模块名回车一步完成（固定生成于 `rtl\<模块名>.v`、纯注释风格、自动登记 `.qsf` 并直接设为顶层实体、打开文件，无需终端交互）。
- 新增 **波形双模式切换**（`gtkwave` / `vscode`）与自动去重：`.vscode/toolchain.json` 增加 `waveViewer`（默认 `gtkwave`），新增 **`Quartus: 07 切换波形查看器`** 任务；`安装.cmd`（`quartus-setup.ps1`）自动检测并询问安装 `lramseyer.vaporview`，同时写入 VaporView 默认设置（短信号名、自动刷新、自动静默保存会话）；`quartus-sim.ps1` 产出 `.vcd` 后自动清理顶层激励与子模块重复的信号定义；`quartus-wave.ps1` 首次以 VaporView 打开 `.vcd` 时自动预建同名空白 `.json` 会话文件避免弹窗，未装插件时直接报错提示。

### 缺陷修复（Fixed）
- 修复 `.vscode/quartus-pin.ps1` 仅接受纯数字引脚号的限制，现同时兼容数字脚（`23`）与 BGA 字母+数字脚（`E1`、`AA12`）。
- 修复 `.vscode/quartus-pin.ps1` 端口解析缺陷：支持 ANSI 与非 ANSI 逗号连写端口（如 `input wire clk, rst_n`）、支持参数列表 `#(...)` 嵌套括号，并排除 `tb`/`db`/`incremental_db`/`output_files`/`simulation` 目录；移除重复 `-List` 分支。
- 修复 `.vscode/quartus-pin.ps1` 引脚查重仅校验单次输入的漏洞，现合并 `.qsf` 既有绑定进行跨信号防撞脚检测，并改用无 BOM UTF-8 读写 `.qsf`。

## [v1.0] - 2026-12-09

### 初始发布（Initial Release）
- 提供 `安装.cmd` 与 `添加工程.cmd` 两个双击入口，实现 Quartus II 13.0 与 OSS CAD Suite 环境一键配置及向已有工程批量注入 `.vscode` 模板。
- 提供 11 个 VS Code Tasks（`Quartus: 01` ~ `11`），覆盖工程创建、顶层实体切换、交互式引脚配置、Testbench 创建、iverilog/vvp 仿真与 GTKWave 波形查看、编译（错误接入「问题」面板）、JTAG 烧录 `.sof`、`.pof` 固化转换、多工程模板同步与环境自检。
- 内置 495 个 Cyclone 系列器件下拉选择，并提供 `check-env.ps1`、`quartus-wave.ps1`、`quartus-gen-devices.ps1`、`quartus-export.ps1` 等辅助维护脚本。
- 新增完整 `README.md` 使用说明、`.gitignore`、`VERSION` 及 `.gitmessage` 版本提交规范。
