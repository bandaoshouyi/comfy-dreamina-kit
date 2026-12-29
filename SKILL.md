---
name: comfy-dreamina-kit
description: 可选的 comfy-dreamina-kit 运行与部署入口。当用户希望在本机 ComfyUI 进行文生图或图像编辑并把结果上传到即梦画布，或用一键脚本部署 Windows 版 ComfyUI + dreamina-canvas 桥接时使用。长期运行只需 scripts/bridge.ps1，不依赖本 Skill 常驻。
---

# comfy-dreamina-kit（可选 Skill）

本仓库的主要入口是脚本，不依赖 Skill 常驻。本文件只帮助支持 Skill 的 Agent 自动发现用法。

运行前先进入本文件所在目录（也就是仓库根目录）；克隆或安装时请保持整个仓库在一起，`scripts/` 不能丢。

## 先读

- 部署、参数和输出字段：同目录 `README.md`
- Agent 执行约定、暂停点和禁止事项：同目录 `AGENTS.md`
- 给用户复制的口令：同目录 `PROMPTS.md`

## 快速判断

- 用户要**从零部署/修复环境** → 运行 `.\scripts\bootstrap.ps1`（只支持 Windows）。需要即梦浏览器授权时停下，让用户完成 `dreamina-canvas auth login`，并按其官方说明使用 `auth wait`；不要循环 `auth status` 或索取 Token。
- 用户要**验证环境** → 运行 `.\scripts\verify.ps1`（只读，不生成、不上传）。只有 `RESULT: PASS` 才算通过。
- 用户要**生成图片并放到即梦画布** → 运行 `.\scripts\bridge.ps1 -Kind t2i -Prompt "<提示词>" -ProjectId "<画布ID>" -Title "<标题>"`。**未指定模型时默认 Turbo（固定 8 步、1:1/1MP）**；只有细节/精度不够或用户明确要求时才加 `-Variant full`（官方默认 25 步），并按需加 `-Megapixels` / `-Steps`。Turbo 不能调步数。默认不读取本地已保存工作流，自定义需显式 `-WorkflowPath`。
- 用户要**编辑已有图片并放到即梦画布** → 运行 `.\scripts\bridge.ps1 -Kind edit -InputImage "<输入图绝对路径>" -Prompt "<编辑指令>" -ProjectId "<画布ID>" -Title "<标题>"`，默认 Turbo 固定 8 步；需要更高质量时加 `-Variant full`（可按需 `-Steps`，完整版支持可选 `-ReferenceImage "<第二张图>"`）。
- 只生成、不上传 → 加 `-LocalOnly`，不需要 `ProjectId`。

## 规则

1. 只通过 `bridge.ps1` 做本地生成/编辑；不要用即梦内置生图替代本机 ComfyUI（除非用户明确改口要求）。
2. 成功时 stdout 是 JSON，读取 `prompt_id`、`image_path`、`resource_id`、`node_id`；stderr 是进度日志。失败时如实报告错误，不要伪造结果。
3. 画布报 `The canvas is unavailable` 时，让用户确认 projectId 或列出可用画布；不要瞎猜或新建后声称完成。
4. 不要把凭据、Token、私有画布 ID、私人图片或 `config.json` 提交回 GitHub。
5. 部署完成并验证通过后，这个 Skill 可以删除；底层工具、模型、`bridge.ps1` 和本地配置继续工作。

## 常见失败

- 找不到 `comfy` 或 `dreamina-canvas`：重新运行 `bootstrap.ps1` 或新开终端；命令可能刚安装还没进入旧终端的 PATH。
- `Dreamina authorization` FAIL：用户运行 `dreamina-canvas auth login` 完成浏览器授权。
- 模型缺失：重跑 `bootstrap.ps1`，网络慢可加 `-ModelBaseUrl https://hf-mirror.com/Comfy-Org/Qwen-Image-2.1/resolve/main`。
- ComfyUI 服务未启动：`bridge.ps1` 会自动尝试启动；不行则运行 `bootstrap.ps1 -SkipModels` 或查看 `scripts/verify.ps1`。
