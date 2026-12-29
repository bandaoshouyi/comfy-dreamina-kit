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
- 模型：Comfy-Org/Qwen-Image-2.1 完整版 + Turbo int8 系列（diffusion / text encoders / VAE）
- 固定工作流：Comfy-Org/workflow_templates `0b7d926a3ea5e40a26e930dae06813d79c572b45`

## 已实际跑通

1. `scripts/bootstrap.ps1` 在本机的幂等重跑：识别已安装的 uv / comfy-cli / comfy-mcp / dreamina-canvas / 模型并复用；写入本地配置；ComfyUI 后台启动成功。
2. `scripts/verify.ps1`：全部检查项 PASS，`RESULT: PASS`，退出码 0。
3. 早期 Turbo 路径 `scripts/bridge.ps1 -Kind t2i -Variant turbo -Aspect 16:9 -LocalOnly`：本机生成 1376×768 图片并下载到本地。
4. 早期 Turbo 路径 `scripts/bridge.ps1 -Kind edit -Variant turbo -InputImage <本地图片> -LocalOnly`：本机完成指令编辑（窗外景色换成红枫林，室内陈设保持不变），成功下载。
5. `scripts/bridge.ps1 -Kind t2i -ProjectId <画布项目> -Title "Bridge 自检图"`：端到端生成、上传、创建画布图片节点成功，返回 `prompt_id`、`resource_id`、`node_id`。
6. 官方安装器：本机执行 `irm https://jimeng.jianying.com/canvas-cli/install.ps1 | iex` 成功更新 `dreamina-canvas` CLI 与官方 Skill。

## 2026-12-30 完整版支持与恢复 ComfyUI 官方默认参数

用户新增完整版权重 `qwen_image_2.1_int8_convrot.safetensors`。曾用用户自定义保存的 40 步 / 4MP 工作流验证过完整版 40 步 2048×2048 输出；之后用户删除了自定义保存工作流，决定回到 ComfyUI 官方默认参数（步数过多提升有限、耗时明显增加）。

最终行为（当前代码）：

- 默认 `-Variant full` **始终使用仓库内置固定版本官方完整版模板**，不会自动读取 ComfyUI `user/default/workflows` 下的本地保存工作流。
- 只有显式 `-WorkflowPath <路径>` 才使用自定义工作流；只有显式 `-Aspect` / `-Megapixels` 才覆盖画幅/像素。
- 实测（未传任何覆盖，本机 `D:\ComfyUI\user\default\workflows` 为空）：
  - 完整版文生图：`source_workflow=<repo>\workflows\image_qwen_image_2_1_t2i.json`；API 预览确认 `UNET=qwen_image_2.1_int8_convrot.safetensors`、`steps=25`、`cfg=1`、`euler/simple`、`aspect=1:1`、`megapixels=1`、`multiple=8`；实际输出 **1024×1024**，耗时约 22 秒。
  - 完整版图像编辑：`source_workflow=...\workflows\image_qwen_image_2_1_image_edit.json`；API 预览确认完整版 `UNET`、`steps=25`、`cfg=1`、`euler/simple`；输出 1024×1024（跟随主输入图），耗时约 63 秒；双图接线正常（传入主图时第二参考复用主图）。
  - `scripts/verify.ps1`：6 个模型文件、4 个内置模板全部 PASS，`RESULT: PASS`。
- `-Variant turbo` 保留内置官方 Turbo 模板（固定 8 步 `ManualSigmas`，Turbo 无 `steps` 可调字段；文生图默认 1MP/1:1），回归测试通过。

说明：完整版官方默认模板为 25 步、CFG 1、euler/simple、1MP；之前测试过的 40 步 / 4MP / 2048×2048 属于已删除的自定义工作流行为。现在默认稳定回到官方默认参数。

## 尚未验证 / 限制

- **尚未在全新的空白 Windows 虚拟机或 Windows Sandbox 中从零跑完整个 `bootstrap.ps1`**：本机实测的是一次性脚本在已有部分组件时的复用与启动路径；从零安装 `uv`、`uv tool install`、`comfy install` 与模型下载分支已编写但未在干净机验证。首次给其他用户用之前建议先在干净 Windows 环境跑一遍。
- Windows PowerShell 5.1 未单独实测。
- macOS / Linux 未支持，脚本中也没有伪造跨平台成功结果。
- 完整版双参考图可通过 `-InputImage` + `-ReferenceImage` 传入；未传 `-ReferenceImage` 时第二参考复用主图。更多图（超过 2 张）的自动注入未封装，需在 ComfyUI 中编辑工作流或后续扩展。
- Dreamina 登录授权依赖用户本人在浏览器完成；脚本不会、也不应自动绕过。
- 模型下载分支依赖 Hugging Face 或所配置镜像的网络可达性。
- 本次端到端测试中，一个历史画布返回 `The canvas is unavailable`；已在当前账号下新建临时自检画布验证上传链路，因此公开文档不记录任何个人画布 ID。实际使用时 projectId 必须由使用者按当前账号可用画布传入。
