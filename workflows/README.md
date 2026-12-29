# 工作流模板

本目录包含两个来自 ComfyUI 官方模板仓库的固定版本工作流，供 `scripts/bridge.ps1` 使用：

| 文件 | 来源 | 用途 |
| --- | --- | --- |
| `image_qwen_image_2_1_turbo_t2i.json` | [Comfy-Org/workflow_templates](https://github.com/Comfy-Org/workflow_templates) `templates/image_qwen_image_2_1_turbo_t2i.json` | Qwen Image 2.1 Turbo 文生图（8 步） |
| `image_qwen_image_2_1_turbo_image_edit.json` | [Comfy-Org/workflow_templates](https://github.com/Comfy-Org/workflow_templates) `templates/image_qwen_image_2_1_turbo_image_edit.json` | Qwen Image 2.1 Turbo 单图指令编辑（8 步） |

- 固定上游提交：`0b7d926a3ea5e40a26e930dae06813d79c572b45`（记录在 `UPSTREAM_COMMIT.txt`）
- 许可：MIT，原始许可文本见 `LICENSE.workflow_templates`
- 下载镜像：`https://cdn.jsdelivr.net/gh/Comfy-Org/workflow_templates@<commit>/templates/<file>`

## 桥接脚本如何改工作流

`bridge.ps1` 不会修改本目录中的原始模板；它读取模板、修改字段并写入 `%LOCALAPPDATA%\comfy-dreamina-kit\runs\*.workflow.json` 后交给 `comfy run`。

当前固定模板中的重要节点：

- 节点 `13`：`ResolutionSelector`（仅 t2i，`bridge.ps1` 写入 `aspect_ratio` 与 `megapixels`）
- 节点 `459`：Qwen Image 2.1 Turbo 子图实例
  - t2i：`widgets_values[0]` = `prompt`
  - edit：`widgets_values[0]` = `resolution`，`widgets_values[1]` = `prompt`
- 节点 `470`：`LoadImage`（仅 edit，`bridge.ps1` 写入上传后的输入图文件名）
- 节点 `461`：`SaveImageAdvanced`（输出节点；`comfy run --output-node-ids 461` 会跳过仅用于预览比较的 `ImageCompare` 节点）

新版本官方模板同时保存 `widgets_values` 位置数组与 `widgets_values_named` 具名映射；`comfy-cli` 的 UI→API 转换会优先使用具名映射，因此 `bridge.ps1` 同步修改二者。若手动编辑模板或用脚本替换模板，请一并更新这两个字段，或直接用 `comfy workflow set-slot` 修改副本。

## 需要下载的模型（Qwen Image 2.1 Turbo 两种模式共用）

- `models/diffusion_models/qwen_image_2.1_turbo_int8_convrot.safetensors`
- `models/text_encoders/qwen3vl_8b_int8_convrot.safetensors`
- `models/text_encoders/qwen3.5_9b_qwen_image_2.1_pe_t2i.int8_convrot.safetensors`
- `models/text_encoders/qwen3.5_9b_qwen_image_2.1_pe_i2i.int8_convrot.safetensors`
- `models/vae/qwen_image_2.1_vae_bf16.safetensors`

模板中的提示词增强器默认关闭；这些 PE 模型仍被工作流引用，因此 `bootstrap.ps1` 会确保它们存在。模型权重不在本仓库中分发，由脚本从 [Comfy-Org/Qwen-Image-2.1](https://huggingface.co/Comfy-Org/Qwen-Image-2.1) 下载，许可以模型发布页为准。
