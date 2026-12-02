# mt5-vm-remote

在 **Mac 上用 VS Code 编辑 MQL 源码，编译交给 Parallels 里 Win11 虚拟机的原生 MetaTrader 5**，产物直接落在 VM 内 MT5 的 `MQL5/Experts` 目录，终端立即可用。

本目录记录这套「Mac 编辑 + Windows 虚拟机原生编译」方案的完整搭建流程、可复用脚本，以及过程中踩过的坑。

- 编译器：VM 内 `C:\Program Files\MetaTrader 5\MetaEditor64.exe`
- 连接方式：VS Code Remote-SSH（免密）
- 扩展：仓库内的 [`extensions/mql-tool-modify`](../extensions/mql-tool-modify)（`L-I-V.mql-tools`）

---

## 1. 为什么这样做

macOS 上编译 MQL 的传统做法是在 [mql-tool-modify](../extensions/mql-tool-modify) 里通过 CrossOver / MT5 内置 Wine 调用 Windows 版 `MetaEditor64.exe`。这条路能用，但有两个硬伤：

| 问题 | 表现 | 本方案如何规避 |
|---|---|---|
| **Wine 反调试误报** | 编译器在 Wine 下偶发弹出「调试器检测」或直接崩溃，产物不生成 | 在真正的 Windows 里编译，没有 Wine 层，不触发 |
| **编译器与终端版本不一致** | Mac 版 MT5 的 Wine 可能带的是旧编译器，与 VM 里运行的新终端不匹配，出现语法/运行时差异 | 编译器、终端、运行环境是**同一台机器上的同一套 MT5（build 6361）**，完全一致 |

核心思路：**让代码和编译都待在 Windows 里**。Mac 只承担「编辑器 + SSH 管道」，通过 Remote-SSH 把 VS Code 的窗口「搬」到 VM 上，扩展在 VM 侧原生运行。

```
┌─────────────────────────────┐         ┌──────────────────────────────────────┐
│  Mac                        │         │  Parallels · Windows 11 (用户 mac)     │
│                             │         │                                      │
│  VS Code（本地 UI）          │  SSH    │  VS Code Server（远端）                │
│    └ Remote-SSH 扩展 ───────┼────────►│    └ MQL Tools 扩展（远端原生运行）     │
│                             │  免密   │         │                            │
│                             │         │         ▼                            │
│                             │         │  MetaEditor64.exe（原生，无 Wine）      │
│                             │         │         │                            │
│                             │         │         ▼                            │
│                             │         │  MQL5\Experts\...\xxx.ex5            │
│                             │         │         │                            │
│                             │         │         ▼                            │
│                             │         │  MT5 终端（build 6361）加载运行          │
└─────────────────────────────┘         └──────────────────────────────────────┘
```

一次完整编译实测约 **4.6s**（`0 errors, 0 warnings, cpu='X64 Regular'`）。

---

## 2. 前置条件

| 项 | 要求 |
|---|---|
| Parallels Desktop | 已创建并安装 Win11 虚拟机，**Parallels Tools 已安装**（共享目录依赖它） |
| 虚拟机网络 | 建议**桥接模式**（VM 有独立局域网 IP，Mac 可直连） |
| MT5 | 已在 VM 内安装并**成功登录账号**（终端要能正常运行） |
| 虚拟机用户 | 具备**管理员权限**（装 OpenSSH Server 需要） |
| Mac 侧 VS Code | 已安装 **Remote-SSH** 扩展（`ms-vscode-remote.remote-ssh`） |

> 共享目录约定：Parallels 把 Mac 的 `$HOME` 映射为 VM 内的 `\\Mac\Home`。本仓库的路径在 VM 里就是 `\\Mac\Home\Projects\dev-toolbox\...`。如果改了仓库位置，脚本里的路径要跟着改。

---

## 3. 搭建步骤

### 步骤 1 · 在 VM 内安装 OpenSSH Server

Windows 自带的「可选功能 → OpenSSH Server」在某些环境下会**卡死**（`InstallPending` / `UninstallPending`，根因是 Windows Update 链路超时）。本方案改用 **Win32-OpenSSH 独立版**（`v9.5.0.0p1-Beta`）直接部署，绕开系统安装队列。

脚本：[`scripts/01-install-openssh.ps1`](./scripts/01-install-openssh.ps1)

在 **VM 内的 PowerShell（管理员）** 里执行：

```powershell
# 从共享目录读取并运行
powershell -NoProfile -ExecutionPolicy Bypass `
  -File \\Mac\Home\Projects\dev-toolbox\mt5-vm-remote\scripts\01-install-openssh.ps1
```

脚本会依次完成：下载独立版 → 校验 zip → 解压到 `C:\Program Files\OpenSSH` → 注册 `sshd` 服务并设为自启 → 写入公钥（用户级 + `administrators_authorized_keys`）→ 修正密钥文件权限 → 开启密码/公钥认证 → 放行防火墙 22 端口 → 重启服务并验证。

> 脚本里内置了一把公钥（注释 `mac-mt5-vm`）。**请换成你自己的公钥**：见下一步。

### 步骤 2 · 生成 SSH 密钥并配置别名（Mac 侧）

```bash
ssh-keygen -t ed25519 -C "mac-mt5-vm" -f ~/.ssh/id_ed25519 -N ""
cat ~/.ssh/id_ed25519.pub   # 把这行贴进步骤 1 脚本的 $pubkey 变量，或手动追加到 VM 的 authorized_keys
```

在 `~/.ssh/config` 写入别名（把 IP 换成你 VM 的实际地址）：

```
Host mt5vm
    HostName 192.168.2.163
    User mac
    IdentityFile ~/.ssh/id_ed25519
```

验证免密登录：

```bash
ssh mt5vm "whoami"
```

> IP 是路由器 DHCP 分配的，可能变化。取新 IP：
> `prlctl list -i "Windows 11" | grep "IP Addresses"`

### 步骤 3 · VS Code 连接虚拟机

1. 安装 Remote-SSH 扩展；
2. `Cmd+Shift+P` → **`Remote-SSH: Connect to Host...`** → 选 `mt5vm`；
3. 首次连接时 VS Code 会自动把 **VS Code Server** 部署到 VM（约 1~2 分钟）；
4. 连上后窗口左下角显示 `SSH: mt5vm`，此时**打开文件夹**输入：

```
C:\Users\mac\AppData\Roaming\MetaQuotes\Terminal\D0E8209F77C8CF37AD8BF550E51FF075\MQL5
```

> 这个终端 ID（`D0E8209F...`）每台机器不同，换成你自己的。也可以在 MT5 里「文件 → 打开数据文件夹」拿到实际路径。

### 步骤 4 · 把扩展部署到「远端」

**关键概念**：Remote-SSH 下扩展分两套，**不通用**。MQL Tools 属于「工作区扩展」，必须装在 **VM 侧**才能在远程窗口里工作；你在 Mac 本地装的同一扩展不会在远程生效。

脚本：[`scripts/02-deploy-extension.ps1`](./scripts/02-deploy-extension.ps1)

从 Mac 执行（通过 SSH 在 VM 侧运行）：

```bash
ssh mt5vm "powershell -NoProfile -ExecutionPolicy Bypass -File \\\\Mac\\Home\\Projects\\dev-toolbox\\\\mt5-vm-remote\\\\scripts\\\\02-deploy-extension.ps1"
```

脚本做四件事：把仓库的 [`plugin/`](../extensions/mql-tool-modify/plugin) 内容复制到 VM 的 `C:\Users\mac\.vscode-server\extensions\L-I-V.mql-tools-0.1.0` → 校验 `out/extension.js` 与补丁 → 删除 `extensions.json` 让 Server 重建注册表 → 重启 Server 的 node 进程使其重新扫描。

> 部署后那个远程窗口会短暂断开，**重新连接即可**。Server 重新启动时会扫描扩展目录、自动重建 `extensions.json`，把 `L-I-V.mql-tools` 正常注册进去。

### 步骤 5 · 配置工作区 `settings.json`

在远程窗口里，`.vscode/settings.json`（即上面打开的 `MQL5` 目录下）写入：

```json
{
    "mql_tools.Metaeditor.Metaeditor5Dir": "C:\\Program Files\\MetaTrader 5\\MetaEditor64.exe",
    "mql_tools.Metaeditor.Include5Dir": "",
    "mql_tools.LogFile.DeleteLog": true,
    "mql_tools.Script.CloseME": true
}
```

**`Include5Dir` 必须留空**（原因见第 5 节「踩坑 3」）。`Metaeditor5Dir` 指向 VM 里的原生编译器。

### 步骤 6 · 验证

**① 编译能力**（编译一份放在 Mac 共享目录的源码，产物回落到 Mac 目录）：

```bash
ssh mt5vm "powershell -NoProfile -ExecutionPolicy Bypass -File \\\\Mac\\Home\\\\Projects\\\\dev-toolbox\\\\mt5-vm-remote\\\\scripts\\\\03-test-compile.ps1"
```

预期日志末尾出现 `Result: 0 errors 0 warnings`，且 `EX5_AT_SRC=True`。

**② 端到端**（在真实 `Experts` 目录建一个测试 EA 并编译）：

```bash
ssh mt5vm "powershell -NoProfile -ExecutionPolicy Bypass -File \\\\Mac\\Home\\\\Projects\\\\dev-toolbox\\\\mt5-vm-remote\\\\scripts\\\\04-e2e-test.ps1"
```

预期生成 `MQL5\Experts\mql_sshtest.ex5`，MT5 导航器里出现该 EA。

**③ 在 VS Code 里点编译按钮**：打开任意 `.mq5`，点编辑器标题栏的编译图标，输出面板出现 `[Done] Result: 0 errors, 0 warnings`。

---

## 4. 日常使用

1. VS Code 连接 `mt5vm`，打开 `MQL5` 目录；
2. 在 `Experts/`（或 `Indicators/`、`Scripts/`）下新建 / 编辑 `.mq5`；
3. 点编译按钮 → `.ex5` 生成在同目录 → MT5 自动识别；
4. 在 MT5 里「导航器 → 智能交易系统」刷新，拖到图表上运行。

源码与产物都在 VM 上，**不再有 Wine 反调试误报，编译器与终端同为 build 6361**。

---

## 5. 踩坑记录

### 坑 1 · 扩展装了却不激活：`depends on the 'ms-vscode.cpptools' extension`

上游 [`package.json`](../extensions/mql-tool-modify/plugin/package.json) 声明了 `extensionDependencies: ["ms-vscode.cpptools"]`。VM 侧没装 C/C++ 扩展，于是 VS Code **拒绝激活** MQL Tools，命令 `mql_tools.compileFile` 随之不存在（报 `command not found`）。

实测该依赖是**虚的**：`out/` 代码里没有任何一处调用 cpptools 的 API，只往设置里写 `C_Cpp.errorSquiggles` 和 `C_Cpp.default.includePath`——不装 cpptools 也能写。

**处理**：从仓库源码的 `package.json` 中移除该依赖（本仓库已改）。cpptools 仅提供 IntelliSense，不装不影响编译；VS Code 内置的 C++ 语法高亮仍在。

### 坑 2 · 编译只停在 `[Starting]`：`Cannot read properties of undefined (reading 'includePath')`

```
TypeError: Cannot read properties of undefined (reading 'includePath')
    at Cpp_prop (createProperties.js:86)
    at Compile (extension.js:221)
```

没装 cpptools 时 `config.C_Cpp` 不存在，`Cpp_prop` 直接读 `.default.includePath` 抛出异常，`Compile` 在 221 行中断，**编译命令根本没执行**。

**处理**：[`out/createProperties.js`](../extensions/mql-tool-modify/plugin/out/createProperties.js) 两处改为空值防护（本仓库已改）：

```js
const cppCfg = config.C_Cpp && config.C_Cpp.default;
Object.assign(objectcpp, (cppCfg && cppCfg.includePath) || {});
```

### 坑 3 · 头文件找不到：`Include\Include\Expert\Expert.mqh`（双层 Include）

```
error : file 'Include\Include\Expert\Expert.mqh' not found (12,10)
```

源码写的是 `#include <Expert\Expert.mqh>`，真实文件在 `MQL5\Include\Expert\Expert.mqh`。而 **MetaEditor 的 `/include:` 参数会自动再追加一层 `Include\`**。若把 `Include5Dir` 设成 `...\MQL5\Include`，就变成 `...\MQL5\Include` + `Include\Expert\Expert.mqh` = 双层 Include。

实测三种传法：

| `Include5Dir` | 结果 |
|---|---|
| 留空（不传 `/include`） | ✅ `0 errors`（MetaEditor 从源文件路径自动推断根目录） |
| `...\MQL5`（根目录） | ✅ `0 errors` |
| `...\MQL5\Include` | ❌ `1 error`（双层 Include） |

**处理**：`Include5Dir` 留空。源码本来就在 `MQL5` 目录下，MetaEditor 能自动推断根目录，且以后新建任何 EA/指标都无需再改配置。

### 坑 4 · 输出面板刷出几十行 `.mqh` 路径

编译输出里那一长串 `...\Include\Expert\Expert.mqh` 不是错误，是扩展把 `information: including` 的每条记录都打进了输出面板。

**处理**：[`out/extension.js`](../extensions/mql-tool-modify/plugin/out/extension.js) 的 `replaceLog()` 里删掉了 `text += name_icl` 这一行（本仓库已改）。`obj_hover` 的赋值保留，**悬停跳转 `.mqh` 的功能不受影响**，只是不再刷屏。同时给匹配失败处加了 `if (!m) return;`，消除输出里的 `null`。另外把取源码名的正则 `(?<=compiling.).+'` 改成了 `(?<=compiling.).+`——Windows 版 MetaEditor 日志里的路径**不带引号**，旧正则只在 Wine/Linux 版（路径带 `'...'`）能匹配，在 Windows 上匹配失败就是 `null` 的来源，改后源码行能正常显示。

> 改完需要把 `plugin/out/extension.js` 重新部署到 VM 的 `~/.vscode-server/extensions/L-I-V.mql-tools-0.1.0/` 并 `Developer: Reload Window`，否则跑的还是旧代码。

### 坑 5 · 编译成功但 VS Code 文件树里看不到 `.ex5`

`.ex5` 是 `MetaEditor64.exe` 这个**外部进程**写到磁盘的，Remote-SSH 的文件监听器主要跟踪编辑器内的保存动作，对外部进程的写入有时不刷新。

**处理**：在文件树右键 **Refresh**，或 `Developer: Reload Window`。文件其实已经在磁盘上（可用终端 `dir` 确认）。

> 另注：**编译失败时 MetaEditor 会删掉旧的 `.ex5`**。所以「有 `.mq5` 没 `.ex5`」通常是上次编译失败的佐证，重新编译成功即恢复。

---

## 6. 目录结构

```
mt5-vm-remote/
├── README.md                    本文件
├── test.mq5                     最小可编译源码（供 03 脚本用）
└── scripts/
    ├── 01-install-openssh.ps1   在 VM 内装 Win32-OpenSSH（独立版，绕开可选功能卡死）
    ├── 02-deploy-extension.ps1  把 plugin/ 部署到 VM 的远端扩展目录并重启 Server
    ├── 03-test-compile.ps1      验证「共享目录源码 → 原生编译 → 产物回落」
    └── 04-e2e-test.ps1          在真实 Experts 目录建测试 EA 并编译
```

> 脚本里的 Mac 共享路径写作 `\\Mac\Home\Projects\dev-toolbox\...`，若仓库位置或 Parallels 共享映射不同，需相应修改。

---

## 7. 已知限制

- **IP 可能变化**：桥接模式下的 IP 由 DHCP 分配。连不上时先查新 IP 并更新 `~/.ssh/config`。
- **VM 需开机**：编译依赖 VM 内 MT5 与 `MetaEditor64.exe`，虚拟机没启动就无法编译。
- **首连部署 Server**：新机器首次连接 Remote-SSH 会花 1~2 分钟下载并部署 Server，属正常现象。
- **`.ex5` 不自动刷新**：见踩坑 5，手动 Refresh 即可。

---

## 8. 与 macOS Wine 方案的关系

本方案与 [mql-tool-modify](../extensions/mql-tool-modify) 的 macOS 改版**共用同一份扩展源码**，只是运行位置不同：

| 方案 | 扩展运行在 | 编译器 | 适用 |
|---|---|---|---|
| macOS Wine（原方案） | Mac 本地 | CrossOver / MT5 内置 Wine 的 `MetaEditor64.exe` | 不想开虚拟机，接受 Wine 的不确定性 |
| **Windows VM 原生（本方案）** | VM 远端（Remote-SSH） | VM 内原生 `MetaEditor64.exe` | 追求零误报、版本完全一致 |

两份方案对扩展源码的修复（坑 1、2、4）都已回写到仓库，互相兼容。