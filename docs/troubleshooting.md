# 故障排查

## 1. `dreamina-canvas` 提示“不是内部或外部命令 / 无法识别”

- 先新开一个终端；安装器更新的是**用户 PATH**，旧终端（包括还没有真正重启的 DSH 桌面进程）不会自动刷新。
- 当前安装位置通常是 `%USERPROFILE%\bin\dreamina-canvas.exe`。
- 运行 `bootstrap.ps1` 会自动把该目录加入当前进程 PATH。
- 如果是 DSH 一直识别不到，需要从系统托盘彻底退出 DSH 后重新启动，而不只是关闭窗口。

## 2. 即梦官方安装脚本替换 CLI 时报“文件被另一个进程占用”

- 通常是安装时刚好有上一个 `dreamina-canvas` 进程或安全软件正在扫描。
- 关闭正在运行的即梦 CLI 后重新运行 `bootstrap.ps1`；脚本对安装失败最多重试一次。
- 已有 CLI 且版本正确时，普通重跑 `bootstrap.ps1` 会复用现有安装，不会强行覆盖。

## 3. `dreamina-canvas` 能运行，但 `verify.ps1` 显示未授权

运行：

```powershell
dreamina-canvas auth login
```

在浏览器打开返回的官方授权链接并确认。若 Agent 代为调用并获得了 `verificationUriComplete` 与 `deviceCode`，打开链接后使用官方等待命令：

```powershell
dreamina-canvas auth wait --device-code "<本次的 deviceCode>" --timeout 5m
```

不要用循环 `auth status` 轮询，不要重复执行 `auth login`，不要尝试读取或复制凭据文件。

## 4. 上传或建节点报 `The canvas is unavailable`（错误码 20009）

含义是传入的 `projectId` 对当前账号不可用：可能项目已删除、过期或属于其他账号。

```powershell
dreamina-canvas canvas ls --format json
```

- 有可用画布：选择用户的画布 ID，使用 `-ProjectId "<projectId>"` 重新运行 `bridge.ps1`（或手动上传）。
- 没有可用画布：向用户确认是否新建画布。不要编造 projectId，不要在失败后声称已经上传成功。
- 注意：`bridge.ps1` 生成本地图片是在上传之前完成的；上传失败时本地图片仍然存在，保留 `image_path` 即可避免重复生成。

## 5. 模板库 `search_templates` / `get_template` 报 `gallery_load_failed` 或网络重置

本工具运行时不依赖在线模板库：两个固定版本的官方工作流已经放在 `workflows/` 下，`bootstrap.ps1` 和 `bridge.ps1` 不需要访问 `raw.githubusercontent.com`。

如果手动搜索或更新官方模板时遇到连接重置，可在能访问的网络中使用，或使用 jsDelivr 镜像读取 `Comfy-Org/workflow_templates`：

```text
https://cdn.jsdelivr.net/gh/Comfy-Org/workflow_templates@<commit>/templates/<file>.json
```

## 6. 模型下载慢或失败

`bootstrap.ps1` 会跳过已经存在且非空的模型。失败后可重试，或指定 Hugging Face 镜像：

```powershell
.\scripts\bootstrap.ps1 -ModelBaseUrl https://hf-mirror.com/Comfy-Org/Qwen-Image-2.1/resolve/main
```

模型放在 `<ComfyUI 工作区>\models\<type>\<name>`。模型文件较大，请预留足够磁盘空间；不要把它们提交进 Git。

## 7. ComfyUI 服务未启动

`bridge.ps1` 发现 `http://127.0.0.1:8188` 不可达时，会尝试使用已保存的工作区执行 `comfy launch --background`。也可以手动：

```powershell
comfy --workspace "<你的ComfyUI工作区>" launch --background
comfy logs
```

如果 8188 端口被其他程序占用，先确认占用者；不要把 ComfyUI 默认暴露到非回环地址。

## 8. `bridge.ps1` 生成的画幅不对、提示词没生效，或编辑报类型错误

本仓库固定版本的官方模板同时包含 `widgets_values` 与 `widgets_values_named`，`bridge.ps1` 已同步修改两者，并针对 t2i 与 edit 使用了正确的提示词索引。若报 `Template does not contain ...` 或节点校验错误，可能是模板文件被替换/改坏：用 `git status` 检查 `workflows/`，通过 `git checkout -- workflows/` 恢复固定版本。

## 8.1 完整版默认是多少步、输出多大？

默认策略（2026-12-30 起）：

- 未指定模型时默认 `-Variant turbo`：文生图/编辑均固定 **8 步** `ManualSigmas`、CFG 1、1:1/1MP（约 1024×1024）；Turbo 不能调步数。
- 细节/精度不够或明确要求高质量时加 `-Variant full`：官方完整版默认 **25 步**、CFG 1、euler/simple、文生图 1:1/1MP；可用 `-Steps <N>` 提高步数（只对完整版有效），用 `-Megapixels <N>` 提高文生图分辨率（如 4 → 约 2048×2048）；编辑默认 25 步、输出跟随主输入图。
- 两种模式默认都使用仓库内置的固定版本官方模板，**不会自动读取 ComfyUI 本地保存的工作流**。需要自定义步数/分辨率/提示词增强等工作流时，用 `-WorkflowPath <你的工作流.json>` 显式指定，参数以该文件为准（除非同时显式传 `-Steps` / `-Aspect` / `-Megapixels`）。

如果看到 40 步、4MP、2048×2048 等值，说明用了 `-Variant full` 并显式覆盖参数，或自定义工作流。查看某次实际提交到 ComfyUI 的模型/步数/分辨率：检查 `%LOCALAPPDATA%\comfy-dreamina-kit\runs\` 下对应 `*.stdout.ndjson` 中的 `prompt_preview`。

## 8.2 完整版编辑的两个输入图怎么用？

完整版 Image Edit 模板包含主图 `LoadImage 470`（`image_1`）和可选第二参考图 `LoadImage 475`（`image_2`）。`bridge.ps1 -Kind edit -InputImage <主图>` 默认把第二参考图也指向主图，保证单图编辑能运行；如需图生图换装等双参考图场景，可加 `-ReferenceImage <第二张图>`。

## 9. `bridge.ps1` 上传前失败但提示没有 JSON

当 `dreamina-canvas` 返回错误时，错误 JSON 在 stderr。`bridge.ps1` 现在会合并捕获 stderr 并把关键信息写到 stderr 日志中，同时保留本地图片。检查 stderr 的 `[ERROR]` 行，以及 `%LOCALAPPDATA%\comfy-dreamina-kit\runs\` 下对应的日志文件。

## 10. 想恢复干净状态

- 本地配置/日志/临时工作流：删除 `%LOCALAPPDATA%\comfy-dreamina-kit`
- 本地生成的图片：删除 `%USERPROFILE%\comfy-dreamina-kit\outputs`
- 已安装的 ComfyUI、模型、CLI 不会因删除这些目录而被卸载；如确认不需要，请按 Windows 常规方式或手动谨慎清理
- 删除可选 Skill 目录不会影响 `bridge.ps1` 的运行
