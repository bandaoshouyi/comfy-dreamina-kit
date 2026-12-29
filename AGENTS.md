# AGENTS.md

本文件给所有能执行终端命令的 Agent 使用。你不需要支持 MCP，也不需要安装任何专有 Skill 就能完成部署和日常调用。

## 项目定位

- **一次性部署**：`scripts/bootstrap.ps1`
- **只读验证**：`scripts/verify.ps1`
- **长期调用**：`scripts/bridge.ps1`
- 详细说明见 `README.md`；给用户复制的口令见 `PROMPTS.md`
- 仅支持 Windows 10/11（当前版本）。若宿主不是 Windows，明确告诉用户当前版本未支持，不要伪造成功。

## 硬性约束

1. 只操作本仓库和脚本声明的目录。不要修改用户其他文件，不要写系统级设置。
2. 不要索取、打印、保存或提交任何 Token、Cookie、密码、OAuth 凭据、私有画布 ID 或生成的私人图片到仓库。
3. 不要使用即梦内置生图来完成本仓库的生成任务；本仓库的生成走本机 ComfyUI，只有结果上传/建节点使用 `dreamina-canvas`。
4. 需要用户完成的步骤只有：即梦浏览器登录授权、可能出现的 Windows 权限/UAC 确认、以及用户自己决定的付费/积分操作。不要绕过授权或替用户确认积分。
5. 任何命令失败时如实报告退出码和关键错误，不要声称成功。不要反复盲目重试写操作。
6. 不要把 `-LocalOnly` 误当成已上传画布；只有返回 JSON 中 `resource_id` 和 `node_id` 非空才算上画布成功。

## 场景一：用户让你部署或复刻

1. 克隆仓库或确认当前目录就是本仓库根目录（包含 `scripts/bootstrap.ps1`）。
2. 先只读检查环境；若已有组件，`bootstrap.ps1` 会复用，不会删除。
3. 执行：

   ```powershell
   pwsh -NoProfile -ExecutionPolicy Bypass -File .\scripts\bootstrap.ps1
   ```

   若没有 `pwsh`，改用 `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\bootstrap.ps1`。
   可能需要数十分钟（取决于是否下载 ComfyUI 依赖和模型）。参数按用户要求添加，例如 `-Workspace <路径>`、`-SkipModels`、`-ModelBaseUrl <镜像>`。
4. 观察退出码与日志。退出码非 0 时停止，汇报日志末段和可执行的下一步。
5. 如果 Dreamina 未登录，告诉用户：
   - 需要完成授权后，马上就可以开始使用啦。
   - 请用户在浏览器完成 `dreamina-canvas auth login`，并授权确认。
   - 若你调用 `auth login` 拿到了 `verificationUriComplete` 和 `deviceCode`，把链接交给用户打开，然后按即梦官方说明使用 `dreamina-canvas auth wait --device-code '<deviceCode>' --timeout 5m` 等待；不要用循环 `auth status` 代替等待，也不要重复发起 login。
   - 用户授权超时/暂不授权时停止等待，不要清除登录态或用 `--force`。
6. 登录完成后运行 `scripts/verify.ps1`。只有 `RESULT: PASS`（退出码 0）才能说部署完成；否则逐条报告 FAIL 项。
7. 部署成功后向用户说明：一次性安装 Skill 可以删除，长期只需保留工具、模型和 `bridge.ps1`。

## 场景二：用户让你生成/编辑并放到即梦画布

先确认用户已给目标画布 ID（`projectId`）；没给就询问，或让用户提供已有画布 ID。不要猜测 ID。仅本地生成时使用 `-LocalOnly`。

模型选择策略：**用户未指定模型时优先用默认 Turbo（`-Variant turbo`，固定 8 步）**，速度快。只有在结果细节/精度不够、需要修复杂纹理或用户明确要求高质量时，才改用完整版 `-Variant full`（官方默认 25 步/1MP）；需要时可加 `-Megapixels <N>` 提高文生图分辨率，或用 `-Steps <N>` 增加完整版步数（例如 40），也可以显式传 `-WorkflowPath <路径>` 使用自定义工作流。Turbo 不能调步数。两种默认模板都不会自动读取本地已保存工作流。

### 文生图

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\scripts\bridge.ps1 `
  -Kind t2i -Prompt "<用户提示词>" `
  -ProjectId "<画布ID>" -Title "<图片标题>"
```

### 图像编辑（单张输入图）

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\scripts\bridge.ps1 `
  -Kind edit -InputImage "<输入图绝对路径>" -Prompt "<编辑指令>" `
  -ProjectId "<画布ID>" -Title "<图片标题>"
```

如果用户要求完整版多参考图编辑，可额外加 `-ReferenceImage "<第二张图绝对路径>"`。如果 Turbo 结果细节不够，切换 `-Variant full` 并按需加 `-Steps` / `-Megapixels`；不要默认直接用更慢的完整版。

执行要点：

- 检查命令退出码。成功时 stdout 只有 JSON；解析并使用其中 `prompt_id`、`image_path`、`resource_id`、`node_id`。
- stderr 是进度日志，不要把日志当成错误输出污染 stdout 解析。
- 如果 `bridge.ps1` 报错，读取返回的错误信息和 `log_path` 指向的日志；最多根据明确原因修复/重试一次，仍失败就停止并如实汇报。
- 本机生成免费但消耗 GPU/时间；上传到即梦画布会让图片进入即梦云服务，必要时先向用户说明。
- 不要直接用 `dreamina-canvas node create image --mode t2i --run` 等即梦生成命令替代本地 ComfyUI，除非用户明确要求改用即梦内置生图。

## 场景三：只做检查/排障

- 运行 `scripts/verify.ps1`；它是只读的，不生成、不上传、不改配置。
- 详细排障见 `docs/troubleshooting.md`。
- 常见 `verify.ps1` 结果：
  - `Dreamina authorization` FAIL → 让用户完成 `dreamina-canvas auth login`
  - `ComfyUI server` FAIL → 可运行 `.\scripts\bootstrap.ps1 -SkipModels` 或 `comfy --workspace <工作区> launch --background`
  - `Qwen Image 2.1 weights` FAIL → 重跑 `bootstrap.ps1`（可加 `-ModelBaseUrl` 镜像）
  - `comfy-cli executable` FAIL → 重跑 `bootstrap.ps1`

## 画布不可用

如果 `dreamina-canvas` 返回 `The canvas is unavailable`（错误码 20009），说明传入的 `projectId` 不存在、已删除或当前账号无权访问。用 `dreamina-canvas canvas ls --format json` 查看可用画布，或由用户决定是否新建；不要编造新的 projectId 假装完成。

## 备选：支持 Skill 的宿主

根目录 `SKILL.md` 是可选的运行时/部署 Skill 说明。支持 Skill 的宿主可以把整个仓库目录加入技能扫描目录；不支持 Skill 的宿主直接读本 `AGENTS.md` 和 `README.md` 即可。部署完成后不依赖这个 Skill。
