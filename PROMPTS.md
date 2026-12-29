# 给其他 Agent 的中文口令提示词

仓库地址：`https://github.com/bandaoshouyi/comfy-dreamina-kit`

把下面的口令整段复制给另一个能执行终端命令的 Agent 即可。Agent 类型不限（DSH、Claude Code、Codex、Cursor 等），只要它能执行 PowerShell 命令并读写文件。

> 当前仓库第一版仅支持 Windows 10/11。若其他 Agent 运行在 macOS/Linux，请让它先只读评估，不要直接运行 Windows 脚本。

## 1. 全新机器：一键部署（最常用）

```text
请帮我在本机部署 comfy-dreamina-kit。

仓库地址：https://github.com/bandaoshouyi/comfy-dreamina-kit

请严格按以下要求执行：
1. 先把仓库克隆到本机一个合适的工作目录，并完整阅读 README.md、AGENTS.md 和 scripts/bootstrap.ps1。
2. 先做只读环境检查；优先复用本机已有的 uv、comfy-cli、ComfyUI、dreamina-canvas 和已有模型，不要重复下载已经存在的东西。
3. 运行 scripts/bootstrap.ps1 完成部署。若某一步失败（比如网络问题），先如实报告失败日志和原因，再按文档中的安全恢复方式最多重试一次。
4. 需要我本人操作的只有两类：即梦浏览器登录授权，以及可能出现的 Windows 权限确认。遇到登录授权时请停下告诉我具体要做什么，并把授权链接发给我；不要尝试自动填写验证码，不要索取或输出我的 Token/Cookie。
5. 部署后运行 scripts/verify.ps1，把每一项 PASS/FAIL/WARN 结果如实汇报。只有出现 RESULT: PASS 才能告诉我部署完成。
6. 不要使用即梦内置生图，不要上传或修改任何与本次部署无关的文件，不要把账号信息、画布 ID、密钥或生成图片写入仓库。

如果当前系统不是 Windows，请先告诉我当前版本不支持，并让我知晓，不要直接运行脚本。
```

## 2. 已有 ComfyUI：只接入即梦画布桥接

```text
请用 comfy-dreamina-kit 把本机已有的 ComfyUI 和即梦画布接起来。

仓库：https://github.com/bandaoshouyi/comfy-dreamina-kit
我的 ComfyUI 工作区是：<例如 D:\ComfyUI>

要求：
1. 克隆仓库并阅读 README.md、AGENTS.md。
2. 运行 scripts/bootstrap.ps1 -Workspace "<我的工作区>" 并复用已有模型（如已存在会自动跳过）；如需下载缺失权重再按 README 说明执行。
3. 需要即梦登录授权时停下来让我在浏览器确认；不要使用我的账号信息做额外操作。
4. 运行 scripts/verify.ps1，如实报告每项结果，出现 RESULT: PASS 才算完成。
5. 不要使用即梦内置生图，不要泄露任何凭据或私有画布 ID。
```

## 3. 只做只读检查或修复

```text
请对已安装的 comfy-dreamina-kit 做只读检查，不要生成图片、不要上传文件、不要修改配置：
1. 运行 scripts/verify.ps1，原样汇报每一项 PASS/FAIL/WARN/SKIP 结果和最后的 RESULT。
2. 如果有 FAIL，只做只读诊断并告诉我需要运行什么命令来修复；不要擅自重装或修改。
3. 如果 Dreamina authorization 失败，请告诉我应在哪个终端运行 dreamina-canvas auth login 并在浏览器完成授权。
```

## 4. 部署后日常文生图到即梦画布

```text
请用 comfy-dreamina-kit 在本地 ComfyUI 生成一张图，并把结果放到即梦画布。

画布项目 ID：<projectId>
画幅：3:4
标题：<例如：秋日窗景>
提示词：<完整提示词>

仓库在：<本机仓库路径，例如 C:\Users\你的用户名\projects\comfy-dreamina-kit>

请按 README.md 使用 scripts/bridge.ps1 的 -Kind t2i 模式执行；不要使用即梦内置生图。完成后只汇报 prompt_id、图片本地路径、resourceId、nodeId；如果失败请如实说明错误和日志路径。

默认优先使用 Turbo 快速版（固定 8 步、1:1/1MP，约 1024×1024），不要传 -Variant full；只有我明确说细节/精度不够、需要高质量，或指定“完整版/加步数/加分辨率”时，才改用 -Variant full（官方默认 25 步/1MP），并按需加 -Megapixels 提高分辨率、-Steps 提高完整版步数（Turbo 不能调步数）。不要额外传 -Aspect 或 -Megapixels，除非我要求改变画幅/像素；只有我明确给出 -WorkflowPath 时才使用自定义工作流。
```

## 5. 部署后图像编辑到即梦画布

```text
请用 comfy-dreamina-kit 对下面这张本地图片做图像编辑，并把编辑结果放到即梦画布。

输入图片绝对路径：<C:\path\to\input.png>
编辑要求：<例如：把背景换成简洁的米色摄影棚背景，保持人物、姿势、光线和构图不变>
画布项目 ID：<projectId>
标题：<例如：图像编辑演示图>

请使用 scripts/bridge.ps1 的 -Kind edit 模式执行，不要使用即梦内置生图，也不要修改除本地生成的临时工作流副本之外的任何文件。完成后只汇报 prompt_id、图片本地路径、resourceId、nodeId；失败时如实说明原因和日志路径。

默认优先使用 Turbo 版图像编辑（固定 8 步，输出尺寸跟随主输入图）。只有我明确说细节精度不够或要求完整版时，才改用 -Variant full（官方默认 25 步，可加 -Steps 提高步数）；完整版的第二张参考图可加 -ReferenceImage "<第二张图绝对路径>"，没有提供时复用主图。只有我明确给出 -WorkflowPath 时才使用自定义工作流。
```

## 6. 只生成本地、不上传（不消耗即梦上传）

```text
请用 comfy-dreamina-kit 在本机 ComfyUI 生成一张图片，只保存本地，不要上传到即梦画布。

提示词：<完整提示词>
画幅：16:9

请使用 scripts/bridge.ps1 的 -Kind t2i 模式并加上 -LocalOnly。完成后汇报 prompt_id 和图片本地绝对路径。
```

## 7. 给支持 Skill 的宿主的极简口令

如果你的 Agent 支持直接从目录/Skill 加载，并且已经把本仓库目录放入其技能目录，可以这样说：

```text
请按照当前技能目录中的 SKILL.md 和 AGENTS.md，用 comfy-dreamina-kit 完成任务：
<这里写具体任务，例如：在本地生成一张阅读角落图并上传到画布项目 xxxx>
```

如果 Agent 没有自动识别 Skill，也没关系：直接使用上面的通用口令即可，长期运行只需要 `scripts/bridge.ps1`，不需要安装或保留这个 Skill。
