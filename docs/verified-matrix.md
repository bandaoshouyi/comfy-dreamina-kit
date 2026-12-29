# 实测记录与支持范围

## 已实测环境

- 日期：2026-12-29（Asia/Shanghai）
- 操作系统：Windows 11 x64
- PowerShell：PowerShell 7（脚本按 Windows PowerShell 5.1+ 语法编写，但 5.1 未单独实测）
- GPU：NVIDIA GeForce RTX 4070 SUPER，12GB 显存
- 内存：16GB
- ComfyUI：v0.50.0，工作区 `D:\ComfyUI`
- comfy-cli：1.33.0
- comfy-mcp：0.14.0（可选，桥接脚本不依赖）
- dreamina-canvas CLI：1.6.1（commit `be699c4e`，2026-12-23 构建）
- 模型：Comfy-Org/Qwen-Image-2.1 Turbo int8 系列（diffusion / text encoders / VAE）
- 固定工作流：Comfy-Org/workflow_templates `0b7d926a3ea5e40a26e930dae06813d79c572b45`

## 已实际跑通

1. `scripts/bootstrap.ps1` 在本机的幂等重跑：识别已安装的 uv / comfy-cli / comfy-mcp / dreamina-canvas / 模型并复用；写入本地配置；ComfyUI 后台启动成功。
2. `scripts/verify.ps1`：全部检查项 PASS，`RESULT: PASS`，退出码 0。
3. `scripts/bridge.ps1 -Kind t2i -Aspect 16:9 -LocalOnly`：本机生成 1376×768 图片并下载到本地。
4. `scripts/bridge.ps1 -Kind edit -InputImage <本地图片> -LocalOnly`：本机完成指令编辑（窗外景色换成红枫林，室内陈设保持不变），成功下载。
5. `scripts/bridge.ps1 -Kind t2i -ProjectId <画布项目> -Title "Bridge 自检图"`：端到端生成、上传、创建画布图片节点成功，返回 `prompt_id`、`resource_id`、`node_id`。
6. 官方安装器：本机执行 `irm https://jimeng.jianying.com/canvas-cli/install.ps1 | iex` 成功更新 `dreamina-canvas` CLI 与官方 Skill。

## 尚未验证 / 限制

- **尚未在全新的空白 Windows 虚拟机或 Windows Sandbox 中从零跑完整个 `bootstrap.ps1`**：本机实测的是一次性脚本在已有部分组件时的复用与启动路径；从零安装 `uv`、`uv tool install`、`comfy install` 与模型下载分支已编写但未在干净机验证。首次给其他用户用之前建议先在干净 Windows 环境跑一遍。
- Windows PowerShell 5.1 未单独实测。
- macOS / Linux 未支持，脚本中也没有伪造跨平台成功结果。
- 多输入图编辑（图1 + 图2）未封装到 `bridge.ps1`；它当前只支持单张 `-InputImage`。多图编辑可在 ComfyUI 中使用官方模板/节点扩展。
- Dreamina 登录授权依赖用户本人在浏览器完成；脚本不会、也不应自动绕过。
- 模型下载分支依赖 Hugging Face 或所配置镜像的网络可达性。
- 本次端到端测试中，一个历史画布返回 `The canvas is unavailable`；已在当前账号下新建临时自检画布验证上传链路，因此公开文档不记录任何个人画布 ID。实际使用时 projectId 必须由使用者按当前账号可用画布传入。
