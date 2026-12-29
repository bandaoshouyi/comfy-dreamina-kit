# 工作流模板

本目录包含来自 ComfyUI 官方模板仓库的固定版本工作流，作为 `scripts/bridge.ps1` 的默认/回退模板：

| 文件 | 来源 | 用途 |
| --- | --- | --- |
| `image_qwen_image_2_1_t2i.json` | [Comfy-Org/workflow_templates](https://github.com/Comfy-Org/workflow_templates) `templates/image_qwen_image_2_1_t2i.json` | 完整版 Qwen Image 2.1 文生图（回退模板，官方默认 25 步/1MP，可在 ComfyUI 中修改保存） |
| `image_qwen_image_2_1_image_edit.json` | 同上 `templates/image_qwen_image_2_1_image_edit.json` | 完整版 Qwen Image 2.1 指令编辑（回退模板，含主图 470 + 第二参考图 475） |
| `image_qwen_image_2_1_turbo_t2i.json` | 同上 `templates/image_qwen_image_2_1_turbo_t2i.json` | Qwen Image 2.1 Turbo 文生图（固定 8 步 `ManualSigmas`） |
| `image_qwen_image_2_1_turbo_image_edit.json` | 同上 `templates/image_qwen_image_2_1_turbo_image_edit.json` | Qwen Image 2.1 Turbo 单图指令编辑（固定 8 步） |

- 固定上游提交：`0b7d926a3ea5e40a26e930dae06813d79c572b45`（记录在 `UPSTREAM_COMMIT.txt`）
- 许可：MIT，原始许可文本见 `LICENSE.workflow_templates`
- 下载镜像：`https://cdn.jsdelivr.net/gh/Comfy-Org/workflow_templates@<commit>/templates/<file>`

## 完整版优先读取 ComfyUI 保存的工作流

运行 `bridge.ps1`（默认 `-Variant full`）时，按以下顺序寻找模板：

1. 显式 `-WorkflowPath <文件>`
2. 当前 ComfyUI 工作区中保存的工作流：
   - `<ComfyUI>\user\default\workflows\image_qwen_image_2_1_t2i.json`
   - `<ComfyUI>\user\default\workflows\image_qwen_image_2_1_image_edit.json`
3. 本目录内置的官方完整版回退模板

因此你在 ComfyUI 中修改并保存的参数（例如 40 步、CFG、4MP、32 倍数、种子、模型文件等）会原样带入生成。**`bridge.ps1` 只有在显式传 `-Aspect` 或 `-Megapixels` 时才覆盖完整版文生图的对应字段；不传就保持保存值。**

`-Variant turbo` 使用本目录的两个 Turbo 内置模板，固定 8 步 `ManualSigmas`，没有可调 `steps` 字段。

## 桥接脚本如何改工作流

`bridge.ps1` 不会修改原始保存的工作流；它读取模板、修改运行输入，并写入 `%LOCALAPPDATA%\comfy-dreamina-kit\runs\*.workflow.json` 后交给 `comfy run`。

当前模板中的重要节点：

- 节点 `13`：`ResolutionSelector`（仅 t2i；写入 `aspect_ratio` 与 `megapixels`，仅在显式覆盖时）
- 节点 `459`：Qwen Image 2.1 子图实例
  - t2i：`widgets_values[0]` = `prompt`
  - edit：`widgets_values[0]` = `resolution`，`widgets_values[1]` = `prompt`
  - 完整版额外暴露了 `steps`、`cfg`、`scheduler` 等采样参数；桥接不修改这些字段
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

所有官方模板的提示词增强器默认关闭（`refine_prompt=false`）。如果已在 ComfyUI 保存的工作流里打开 `refine_prompt`/`thinking`，桥接脚本不会改动它们，会按保存值运行。
