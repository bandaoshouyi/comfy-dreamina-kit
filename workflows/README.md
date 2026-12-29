# 工作流模板

本目录包含来自 ComfyUI 官方模板仓库 `Comfy-Org/workflow_templates` 的固定版本工作流，作为 `scripts/bridge.ps1` 的默认模板；参数保持官方默认值，不包含本机自定义修改。

| 文件 | 来源 | 用途与默认参数 |
| --- | --- | --- |
| `image_qwen_image_2_1_turbo_t2i.json` | `templates/image_qwen_image_2_1_turbo_t2i.json` | **默认首选** Turbo 文生图：固定 8 步 `ManualSigmas`、CFG 1、1MP/1:1（约 1024×1024） |
| `image_qwen_image_2_1_turbo_image_edit.json` | `templates/image_qwen_image_2_1_turbo_image_edit.json` | **默认首选** Turbo 单图指令编辑：固定 8 步、输出跟随输入图尺寸 |
| `image_qwen_image_2_1_t2i.json` | `templates/image_qwen_image_2_1_t2i.json` | `-Variant full` 完整版文生图：官方默认 25 步、CFG 1、euler/simple、1:1、1MP、8 倍数；可用 `-Steps`/`-Megapixels` 提高 |
| `image_qwen_image_2_1_image_edit.json` | `templates/image_qwen_image_2_1_image_edit.json` | `-Variant full` 完整版指令编辑：官方默认 25 步、CFG 1、euler/simple；输出尺寸跟随主输入图（含主图 470 + 第二参考图 475）；可用 `-Steps` 提高步数 |

- 固定上游提交：`0b7d926a3ea5e40a26e930dae06813d79c572b45`（记录在 `UPSTREAM_COMMIT.txt`）
- 许可：MIT，原始许可文本见 `LICENSE.workflow_templates`
- 下载镜像：`https://cdn.jsdelivr.net/gh/Comfy-Org/workflow_templates@<commit>/templates/<file>`

## 模板选择规则

`scripts/bridge.ps1` 默认行为：

1. 传了 `-WorkflowPath <文件>` → 使用该工作流文件，并保留文件中的参数
2. 否则 `-Variant turbo`（默认）→ 本目录官方 Turbo 模板（固定 8 步）
3. 否则 `-Variant full` → 本目录官方完整版模板（默认 25 步/1MP，可加 `-Steps` / `-Megapixels`）

**默认不会自动读取 ComfyUI `user/default/workflows` 下本地保存的工作流**，以免本地实验参数（例如改成 40 步、4MP）悄悄影响默认生成。需要自定义工作流时请显式传 `-WorkflowPath <路径>`。

`bridge.ps1` 只有在显式传 `-Aspect` 或 `-Megapixels` 时才改写完整版文生图纸 `13` 的对应字段；不传则使用所选工作流里的原值。

## 桥接脚本如何改工作流

`bridge.ps1` 不会修改原始模板文件；它读取模板、修改运行输入，并写入 `%LOCALAPPDATA%\comfy-dreamina-kit\runs\*.workflow.json` 后交给 `comfy run`。

当前模板中的重要节点：

- 节点 `13`：`ResolutionSelector`（仅 t2i；写入 `aspect_ratio` 与 `megapixels`，仅在显式覆盖时）
- 节点 `459`：Qwen Image 2.1 子图实例
  - t2i：`widgets_values[0]` = `prompt`
  - edit：`widgets_values[0]` = `resolution`，`widgets_values[1]` = `prompt`
  - `steps`、`cfg`、`scheduler`、`seed`、模型名等采样参数默认原样保留；只有显式传 `-Steps` 时才覆盖 `steps`
- 节点 `470`：`LoadImage` 主输入图（edit）
- 节点 `475`：`LoadImage` 第二参考图（仅完整版 edit；传入 `-ReferenceImage` 时写入第二张图，否则复用主图）
- 节点 `461`：`SaveImageAdvanced`（输出节点；`comfy run --output-node-ids 461` 会跳过仅用于预览比较的 `ImageCompare` 节点）

新版本官方模板同时保存 `widgets_values` 位置数组与 `widgets_values_named` 具名映射；`comfy-cli` 的 UI→API 转换会优先使用具名映射，因此 `bridge.ps1` 同步修改二者。

## 需要下载的模型（完整版与 Turbo 共用）

- `models/diffusion_models/qwen_image_2.1_int8_convrot.safetensors`（完整版）
- `models/diffusion_models/qwen_image_2.1_turbo_int8_convrot.safetensors`（Turbo）
- `models/text_encoders/qwen3vl_8b_int8_convrot.safetensors`
- `models/text_encoders/qwen3.5_9b_qwen_image_2.1_pe_t2i.int8_convrot.safetensors`
- `models/text_encoders/qwen3.5_9b_qwen_image_2.1_pe_i2i.int8_convrot.safetensors`
- `models/vae/qwen_image_2.1_vae_bf16.safetensors`

模板中的提示词增强器默认关闭；这些 PE 模型仍被工作流引用，因此 `bootstrap.ps1` 会确保它们存在。模型权重不在本仓库中分发，由脚本从 [Comfy-Org/Qwen-Image-2.1](https://huggingface.co/Comfy-Org/Qwen-Image-2.1) 下载，许可以模型发布页为准。

## 提示词增强器

官方模板的提示词增强器默认关闭（`refine_prompt=false`）。如果通过 `-WorkflowPath` 指定了打开了 `refine_prompt`/`thinking` 的自定义工作流，桥接脚本不会改动这些字段，会按该文件的值运行。
