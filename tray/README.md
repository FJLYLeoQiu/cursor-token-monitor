# Windows 任务栏 / 托盘用量监控 (Cursor & Antigravity Tray)

这是一个专为 Windows 设计的免安装轻量监控程序，可以让 **Cursor** 和 **Antigravity** 的剩余额度与用量直接在 **Windows 系统任务栏右下角** 实时显示，并支持通过下拉列表手动切换。

---

## 隐私说明（重要）

**本仓库是公开的，所有人都能看到源码。**

但请放心：

- 源码中**没有任何**账号、密码、Token 或个人数据
- 脚本只在**你自己的电脑上运行**时，读取本地登录状态：
  - **Cursor**：读取本地 `%APPDATA%\Cursor\User\globalStorage\state.vscdb` 中的 `cursorAuth/accessToken`（支持新版 `cursor-safe-storage:v1` 本地 DPAPI 解密）
  - **Antigravity**：通过本地 `agy usage --json` CLI 或本地 Language Server RPC（`GetUserStatus`）读取
- 凭据不会上传到任何第三方，仅用于查询本地或官方只读用量接口
- 查询用量本身不消耗额度
- 别人看到源码，也无法获取你的账号或用量数据

如果你担心本地 Token 被脚本读取，可以随时退出登录，或删除/重命名 `state.vscdb` 后再运行。

---

## 功能特性

1. **Windows 任务栏动态数字图标**：
   - 任务栏右下角系统托盘（System Tray）直接显示当前最高使用率数字徽章（例如 `0%`、`12%`、`85%`）。
   - 绿色表示安全（<65%），黄色表示预警（65%-85%），红色表示超限风险（>=85%）。
2. **任务栏 Tooltip 悬停详情**：
   - Cursor 模式：`Cursor: 46.9% | Other: 0.0% | Reset: MM-dd`
   - Antigravity 模式：`AG Gemini | 5h: 35.7% | Wk: 27.5%`
3. **桌面半透明置顶迷你挂件**：
   - 默认吸附在 Windows 任务栏上方右侧边缘，暗黑半透明设计，支持鼠标随意拖拽。
   - 右上角内置**下拉列表**，可直接切换 **`Cursor`** 或 **`Antigravity`**（Antigravity 显示 5 小时限额、每周限额、模型名称及重置日期）。
   - 左键点击任务栏托盘图标可一键隐藏/唤起该挂件。
4. **右键托盘菜单**：
   - `Refresh Usage`：立即拉取最新用量
   - `Show/Hide Widget`：显示/隐藏悬浮小窗
   - `Provider: Cursor` / `Provider: Antigravity`：切换监控数据源（与悬浮窗下拉列表同步）
   - `Open Cursor Dashboard (Web)`：一键打开 Cursor 官方 Web 计费页面
   - `Exit`：退出程序

---

## 快速使用

- **无黑窗口后台启动（推荐）**：
  双击 [`StartTray.bat`](StartTray.bat) 或 [`StartTray_Silent.vbs`](StartTray_Silent.vbs)，程序会在后台静默启动并立即关闭控制台窗口，仅保留任务栏托盘图标与桌面悬浮小窗。

---

## 设置开机自启（可选）

1. 按下 <kbd>Win</kbd> + <kbd>R</kbd> 打开运行窗口，输入 `shell:startup` 回车；
2. 会打开 Windows 的“启动”文件夹；
3. 将 `StartTray_Silent.vbs` 右键 **创建快捷方式**，并将快捷方式移动到该“启动”文件夹中即可。
