# 更新日志（Changelog）

本项目按版本号组织更新与提交，版本规则见 `README.md` 中的「版本与 Commit 规范」。

## [v1.0] - 2026-12-09

### 初始发布（Initial Release）
- 提供 `安装.cmd` 与 `添加工程.cmd` 两个双击入口，实现 Quartus II 13.0 与 OSS CAD Suite 环境一键配置及向已有工程批量注入 `.vscode` 模板。
- 提供 11 个 VS Code Tasks（`Quartus: 01` ~ `11`），覆盖工程创建、顶层实体切换、交互式引脚配置、Testbench 创建、iverilog/vvp 仿真与 GTKWave 波形查看、编译（错误接入「问题」面板）、JTAG 烧录 `.sof`、`.pof` 固化转换、多工程模板同步与环境自检。
- 内置 495 个 Cyclone 系列器件下拉选择，并提供 `check-env.ps1`、`quartus-wave.ps1`、`quartus-gen-devices.ps1`、`quartus-export.ps1` 等辅助维护脚本。
- 新增完整 `README.md` 使用说明、`.gitignore`、`VERSION` 及 `.gitmessage` 版本提交规范。
