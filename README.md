# comfy-dreamina-kit

**一次性部署本机 ComfyUI + 即梦画布桥接，然后用一个简单命令把本地生成/编辑的图片上传到即梦画布。**

- 不依赖即梦桌面版：`dreamina-canvas` CLI 是独立二进制，登录通过浏览器 OAuth 完成。
- 不依赖 MCP：`bridge.ps1` 直接调用 `comfy` CLI 和 `dreamina-canvas` CLI；`comfy-mcp` 只是可选安装。
- 不依赖 DSH：DSH 只是一个可选宿主，其他能执行终端命令的 Agent 也可以使用同一套脚本。
- 部署脚本是一次性的；部署完成后不需要持续运行任何安装 Skill。根目录的 `SKILL.md` 只是可选的运行时 Skill 适配器。

> 当前版本是 **Windows 10/11 第一阶段 MVP**，已在 Windows 11 + RTX 4070 SUPER 12GB 上实测通过。全新空白机器从零安装、macOS/Linux 尚未在干净环境实测，详见 [docs/verified-matrix.md](docs/verified-matrix.md)。

## 它解决什么

```text
用户/Agent 提示词
      │
      ▼
scripts/bridge.ps1  ── 改工作流参数 ──▶ comfy run（本机 ComfyUI，GPU 推理）
      │                                      │
      │                              下载生成的图片
      │                                      ▼
      └──────── dreamina-canvas resource upload / node create image ──▶ 即梦画布
```

支持两种模式。**未指定模型时默认优先使用 Turbo 快速版（固定 8 步）**；只有细节/精度不够或明确要求时，再切到完整版 Qwen Image 2.1（`-Variant full`），并可提高分辨率或步数。

| 模式 | 引擎 | 说明 |
| --- | --- | --- |
| `-Kind t2i`（默认 `-Variant turbo`） | Qwen Image 2.1 Turbo | 首选快速版：固定 **8 步**、CFG 1、1:1/1MP（约 1024×1024）；**Turbo 不能调步数** |
| `-Kind edit`（默认 `-Variant turbo`） | Qwen Image 2.1 Turbo Image Edit | 首选快速版：固定 **8 步**，输出跟随主输入图；单图编辑 |
| `-Kind t2i/edit -Variant full` | Qwen Image 2.1 完整版（官方默认模板） | 细节/精度不足时使用：官方默认 **25 步**、CFG 1、euler/simple、文生图 1MP/1:1；可用 `-Steps` 提高步数、`-Megapixels` 提高分辨率，编辑支持可选第二参考图 `-ReferenceImage` |

无论 Turbo 还是完整版，默认都**始终使用仓库 `workflows/` 下固定版本的 ComfyUI 官方模板**，不会自动读取你本地新增或修改过的已保存工作流，避免参数漂移。需要其他自定义工作流时，请把对应 JSON 路径传给 `-WorkflowPath <路径>`。

## 环境要求

- Windows 10/11 x64，PowerShell 5.1+ 或 PowerShell 7+（建议 PowerShell 7）
- NVIDIA 显卡（推荐 12GB+ 显存；也可 `-Gpu Cpu` 但非常慢）
- 16GB+ 内存；至少约 **42GB 空余磁盘**用于完整版 + Turbo 必要权重（diffusion、text encoders、VAE），另加 ComfyUI 本身
- 能访问 GitHub / PyPI / Hugging Face / `jimeng.jianying.com`；模型下载可切换 `-ModelBaseUrl`（见下文）
- 一个能完成浏览器登录授权的即梦账号；生成任务消耗的是本机 GPU，不使用即梦内置生图
- 注意：图片最终会上传到即梦云服务，不是纯本地流程

> 首次使用会下载 Python 依赖和约三十多 GB 的模型权重；`uv`、`comfy-cli`、ComfyUI、`dreamina-canvas` CLI 由脚本调用官方安装源安装或复用已有安装。

## 一键部署

```powershell
git clone https://github.com/bandaoshouyi/comfy-dreamina-kit.git
cd comfy-dreamina-kit
pwsh -NoProfile -ExecutionPolicy Bypass -File .\scripts\bootstrap.ps1
```

如果机器只有 Windows PowerShell：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\bootstrap.ps1
```

脚本会按顺序：

1. 检查 Windows / PowerShell，安装或复用 `uv`
2. 安装或复用 `comfy-cli`（以及可选的 `comfy-mcp`）
3. 运行即梦官方 Windows 安装脚本，安装或更新 `dreamina-canvas` CLI 和官方 Skill
4. 探测或安装 ComfyUI（默认版本 `0.50.0`；已有工作区会直接复用）
5. 下载固定版本的 Qwen Image 2.1（完整版 + Turbo）所需模型（已存在则跳过）
6. 启动本机 ComfyUI 后台服务（`http://127.0.0.1:8188`）
7. 写入本地非敏感配置 `%LOCALAPPDATA%\comfy-dreamina-kit\config.json`
8. 检查即梦登录状态；未登录时提示人工授权，不会自动登录或伪造凭据

常用参数：

```powershell
# 已有 ComfyUI，直接指定工作区
.\scripts\bootstrap.ps1 -Workspace D:\ComfyUI

# 跳过模型下载（已有其他工作流需要的模型时）
.\scripts\bootstrap.ps1 -SkipModels

# 只用 CPU / 跳过可选 MCP / 跳过启动服务
.\scripts\bootstrap.ps1 -Gpu Cpu -SkipComfyMcp -SkipComfyLaunch

# Hugging Face 访问慢时使用镜像
.\scripts\bootstrap.ps1 -ModelBaseUrl https://hf-mirror.com/Comfy-Org/Qwen-Image-2.1/resolve/main

# 更新已安装的 CLI 工具（ComfyUI 工作区本身仍复用）
.\scripts\bootstrap.ps1 -Upgrade
```

## 登录授权（唯一需要人工确认的步骤）

如果 `verify.ps1` 显示 `Dreamina authorization` 失败：

```powershell
dreamina-canvas auth login
```

在打开的浏览器页面完成登录和确认。授权由用户本人完成，不要自动化验证码，也不要把 Token/Cookie 写入仓库或提示词。完成后运行：

```powershell
.\scripts\verify.ps1
```

全部显示 `[PASS]` 且 `RESULT: PASS` 即部署完成。验证脚本是只读的：不会提交生成、不会上传文件、不会修改配置。

## 日常使用：桥接命令

`bridge.ps1` 只需要本机已有 `comfy`、`dreamina-canvas` 和一次部署生成的本地配置。默认加上 `-ProjectId` 时会把图片上传到即梦画布并创建图片节点。

### 文生图到画布

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\scripts\bridge.ps1 `
  -Kind t2i `
  -Prompt "A cozy reading corner by a sunny window, wooden bookshelf, green plant, soft natural light" `
  -Aspect 3:4 `
  -ProjectId "<你的即梦画布ID>" `
  -Title "阅读角落"
```

`-Aspect` 支持：`1:1`、`3:4`、`2:3`、`4:3`、`3:2`、`16:9`、`9:16`、`21:9`。**不传 `-Aspect` / `-Megapixels` 时沿用所选工作流的自身设置**（Turbo 与完整版官方模板默认都是 1:1、1MP、8 倍数）；只有显式传入才覆盖对应字段。

其他可选参数：

- `-Variant turbo|full`：默认 `turbo`（固定 8 步/1MP，优先使用）；`-Variant full` 切到完整版官方模板（25 步/1MP，可按需加精度/步数）
- `-Steps <N>`：仅完整版可调，覆盖保存工作流的步数（例如细修人物/手部时用 `-Variant full -Steps 40`）；Turbo 固定 8 步，传 `-Steps` 会直接报错提示改用完整版
- `-Megapixels <N>`：文生图精度/分辨率，例如完整版 `-Megapixels 4` 可得到约 2048×2048；Turbo 也可提高像素但步数仍固定 8
- `-WorkflowPath <路径>`：指定任意兼容的 ComfyUI 工作流文件覆盖默认选择
- `-Megapixels 1`：强制降为 1MP 做快速测试（仅在显式传入时生效）

### 图像编辑到画布

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\scripts\bridge.ps1 `
  -Kind edit `
  -InputImage "C:\path\to\your\input.png" `
  -Prompt "把窗外的景色换成秋天的红枫林，保持室内的阅读角、书架、绿植、家具、构图和光线不变" `
  -ProjectId "<你的即梦画布ID>" `
  -Title "秋日窗景"
```

编辑模式使用 `-InputImage` 作为主图（`LoadImage 470`）；完整版模板若还有第二参考图（`LoadImage 475`），可用 `-ReferenceImage <第二张图>` 传入，不传时会复用主图，确保单图编辑也能直接运行。输出尺寸默认跟主输入图一致。

编辑示例增加第二参考图：

```powershell
.\scripts\bridge.ps1 -Kind edit -Variant full `
  -InputImage "C:\path\to\person.png" -ReferenceImage "C:\path\to\reference.png" `
  -Prompt "把第二张图的服装穿到第一张图人物身上，保持人物和姿势不变" `
  -ProjectId "<你的即梦画布ID>" -Title "换装编辑"
```

### 只生成本地、不上传画布

加 `-LocalOnly`，不需要 `ProjectId`：

```powershell
.\scripts\bridge.ps1 -Kind t2i -Prompt "..." -LocalOnly
```

### 输出

进度日志写到 stderr，stdout 只输出最终 JSON，便于 Agent 解析：

```json
{
  "ok": true,
  "kind": "t2i",
  "prompt_id": "...",
  "image_path": "C:\\Users\\...\\comfy-dreamina-kit\\outputs\\t2i-...png",
  "title": "阅读角落",
  "project_id": "...",
  "resource_id": "...",
  "node_id": "...",
  "workflow_path": "...",
  "log_path": "..."
}
```

- 生成图片默认保存在 `%USERPROFILE%\comfy-dreamina-kit\outputs\`
- 每次提交的工作流副本与日志在 `%LOCALAPPDATA%\comfy-dreamina-kit\runs\`
- 本地配置在 `%LOCALAPPDATA%\comfy-dreamina-kit\config.json`
- 如果 ComfyUI 服务未启动，`bridge.ps1` 会尝试用已配置工作区在后台自动启动

## 给其他 Agent 使用

把下面这段口令交给任何能执行终端命令的 Agent（完整版本见 [PROMPTS.md](PROMPTS.md)）：

```text
请克隆并完整阅读 https://github.com/bandaoshouyi/comfy-dreamina-kit 的 README.md 和 AGENTS.md，
按其中的 scripts/bootstrap.ps1 在本机部署 comfy-dreamina-kit。
优先复用本机已有组件；只在需要我完成浏览器登录授权或系统权限确认时停下告诉我。
部署后运行 scripts/verify.ps1，如实汇报每项结果。不要使用即梦内置生图，不要泄露任何密钥。
```

Agent 也可以只读 `AGENTS.md` 获取执行约定。仓库根部的 [SKILL.md](SKILL.md) 是给支持 Skill 的 Agent 的可选适配器：若你的 Agent 支持从目录/Skill 包加载，可将整个仓库克隆到对应技能目录；**不需要长期保留它也能运行 `bridge.ps1`**。

## 可选：安装即梦官方 Skill

`bootstrap.ps1` 调用即梦官方安装脚本时，会自动安装/更新官方 `dreamina-canvas-cli` Skill 到 `%USERPROFILE%\.agents\skills\dreamina-canvas-cli`。如果需要使用即梦官方的生成、视频、音频等能力，请遵循该 Skill 的说明。

## 故障排查与实测记录

- [docs/troubleshooting.md](docs/troubleshooting.md)：已遇到过的网络、PATH、登录、画布不可用、下载失败等问题
- [docs/verified-matrix.md](docs/verified-matrix.md)：本仓库实测的系统和版本，以及尚未验证的范围
- [workflows/README.md](workflows/README.md)：工作流模板来源、固定提交和 MIT 许可
- [PROMPTS.md](PROMPTS.md)：给其他 Agent 的中文口令提示词

## 清理与卸载

本仓库不修改系统 PATH 之外的全局设置（`dreamina-canvas` 官方安装器会按官方方式写入用户 PATH 和 `%USERPROFILE%\bin`）。部署后不需要继续保留安装 Skill；删除技能目录不会影响已经安装的 CLI、ComfyUI 和本地配置。若要完全移除：

- 用 Windows 的“应用和功能”卸载不再需要的组件，或删除 `%LOCALAPPDATA%\comfy-dreamina-kit` 和 `%USERPROFILE%\comfy-dreamina-kit`
- ComfyUI 与模型体积较大，确认不再需要后再手动删除其工作区
- 不要在未确认的情况下删除 `%USERPROFILE%\.agents\skills\dreamina-canvas-cli`，它是即梦官方 CLI 配套 Skill

## 许可

本仓库代码与文档使用 MIT License。`workflows/` 下的官方工作流模板来自 [Comfy-Org/workflow_templates](https://github.com/Comfy-Org/workflow_templates)（MIT），详见 [workflows/LICENSE.workflow_templates](workflows/LICENSE.workflow_templates)。
