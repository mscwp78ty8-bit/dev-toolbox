# trae-ai-fix

在 **Parallels 的 Win11 ARM64 虚拟机**里用 VS Code 跑 Trae（MarsCode 扩展）时，AI 对话面板**能打开、能输入、但永远等不到回复**，Marscode 日志每 10 秒刷一次 `AhaIPC connect error: server-unavailable`。

本目录记录这次问题的完整定位过程、根因（一共 5 个坑）、可复用脚本与关键证据日志。

| 项 | 值 |
|---|---|
| 宿主 | Apple Silicon Mac + Parallels Desktop |
| 虚拟机 | Windows 11 **ARM64**（`cpptools-1.35.6-win32-arm64`、`binaries\win32-arm64.7z` 的查找路径可印证） |
| 编辑器 | VS Code 1.146.0 **arm64**（`VSCodeSetup-arm64-1.146.0.exe`） |
| 扩展 | `marscode.marscode-extension-1.7.16`（Trae 的 VS Code 版） |
| 原生侧 | `C:\Users\mac\.marscode\ai-chat\binary\1.7.16\`，其中 `ai-agent.exe` 是 **x64**（PE machine `0x8664`） |

> 一句话结论：**扩展里的 ripgrep 平台映射表没有 `Windows_NT-arm64` 这个键**，在 ARM64 Windows 上取到 `undefined`，`path.join()` 抛 `TypeError`，导致 `ai-agent` 进程从来没被拉起；前端连不上 agent，于是无限重连。补上这个键（74 字节）即恢复。

---

## 1. 现象

- 侧边栏 Trae 对话面板可以正常打开、可以输入文字，点发送后**一直停在等待状态**，没有任何回复。
- 输出面板 / 日志里反复出现：

```
[AhaIPC] ahaIpc connect error: server-unavailable
[AhaIPC] ahaIpc connect server disconnected while connecting
```

每 10 秒一轮，永不停歇。
- 部分时候面板是**全黑**（webview 渲染问题，见坑 3）。
- 同一台机器上 `ckg_server_windows_x64.exe`、`toolhost` 等进程有时能起来、有时起不来，看起来像"网络问题"，但实际与网络无关。

---

## 2. 定位过程

### 2.1 先看扩展侧日志

VS Code 扩展日志在：

```
C:\Users\<user>\AppData\Roaming\Code\logs\<时间戳>\window1\exthost\exthost.log
```

这里只有 `ExtHostCommands#registerCommand trae.apply.reject...` 之类的正常行，**没有 ERROR**，说明扩展本身加载没问题，问题在它的后台服务。

### 2.2 再顺着 Marscode 自己的日志往下挖

Trae 的服务端日志在：

```
C:\Users\<user>\.marscode\logs\<日期>\servers\<pid>\server-main-*.log
```

一打开就看到真正的报错（`evidence/01-server-main-startup.txt`）：

```
[server] dylibPath C:\Users\mac\.marscode\ai-chat\binary\1.7.16\modules\ai-agent\ai-agent.exe
[server] [ICubeProcessManager] ckg start options: {...}
[server] global exception: [unhandledRejection] The "path" argument must be of type string. Received undefined

TypeError [ERR_INVALID_ARG_TYPE]: The "path" argument must be of type string. Received undefined
    at Object.join (node:path:507:7)
    at _0x323612.getRipgrepPath (aiServerMainV2.js:2:3016081)
    at XU.getAhaProcessStartOptions (aiServerMainV2.js:2:13218330)
    at XU.startProcess (aiServerMainV2.js:2:13197896)
```

链路就清楚了：

```
getRipgrepPath() 抛 TypeError
   └─ startProcess() 直接失败 → ai-agent 进程根本没被 spawn
        └─ AhaIPC 客户端连不上 → 每 10s 重连 → server-unavailable（无限循环）
             └─ 前端 webview 收不到任何 AI 回复
```

`TypeError hits = 4`，且只在启动阶段出现——这不是网络问题，是**进程根本没起来**。

---

## 3. 五个坑

### 坑 1 · ripgrep 平台映射表缺 `Windows_NT-arm64`（决定性根因）

`aiServerMainV2.js` 里有两张按「平台-架构」索引的表（混淆后是 `_Z` 与 `DNe`）：

```js
// 文件名表（_Z）：决定下载哪个 ripgrep 二进制
_Z  = { 'Darwin-arm64':..., 'Darwin-x64':..., 'Linux-arm64':..., 'Linux-x64':...,
        'Windows_NT-x64': _0x4e970e(0x60cc) }

// sha256 表（DNe）：决定下载后校验用的哈希
DNe = { 'Darwin-arm64':..., 'Darwin-x64':..., 'Linux-arm64':..., 'Linux-x64':...,
        'Windows_NT-x64': _0x4e970e(0x74e2) }
```

键名由 `${process.platform}-${process.arch}` 拼出来。在 **ARM64 Windows** 上得到的是 `Windows_NT-arm64`，两张表都查不到 → `undefined` → `path.join(undefined, 'ripgrep-...')` 抛 `ERR_INVALID_ARG_TYPE`。

同一份日志里还有佐证：`[BinaryExtractor] 7z archive not found at ...\resources\binaries\win32-arm64.7z, skip pre-extraction`——扩展本来为 ARM64 准备了预置包路径，但包里没这个文件，于是只能走"运行时下载 ripgrep"这条路径，而这条路径恰好就是上面那两张表（`evidence/03-arm64-binary-missing.txt`、`04-ripgrep-platform-map.txt`）。

**修复**：两张表各补一个键，都指向 **x64 windows-msvc 版** ripgrep（ARM64 Windows 可以直接跑 x64 二进制，走系统仿真层），sha256 用 x64 版的哈希，保证下载校验通过：

```js
'Windows_NT-x64': _0x4e970e(0x60cc), 'Windows_NT-arm64': _0x4e970e(0x60cc)
'Windows_NT-x64': _0x4e970e(0x74e2), 'Windows_NT-arm64': _0x4e970e(0x74e2)
```

补丁只加 74 字节，脚本先备份 `aiServerMainV2.js.bak_orig`，改完自动复核 `Windows_NT-arm64` 出现次数（应为 2）。

### 坑 2 · `ai-agent.exe` 缺 `VCRUNTIME140_1.dll` 起不来

补完映射表后 `ai-agent` 终于会被 spawn，但它是个 **x64 原生二进制**，在 ARM64 Windows 上跑仿真层时缺 VC 运行时，手动执行 `ai-agent.exe --help` **无输出、立即退出**。

系统里 `C:\Windows\System32\HealthAttestationClient\vcruntime140_1.dll` 是一份正版 x64 拷贝，把它（以及 `msvcp140.dll` / `vcruntime140.dll`）放进：

```
C:\Users\<user>\.marscode\ai-chat\binary\1.7.16\modules\ai-agent\
```

补齐后 `modules\ai-agent\debug.log` 开始出现 `ttnet` 初始化日志，说明二进制真正跑起来了（`evidence/02-agent-vcruntime-fix.txt`）。

### 坑 3 · webview 黑屏 —— 关掉硬件加速

ARM64 Win11 + 虚拟 GPU 组合下 webview 容易整块黑屏。在 `argv.json` 里加：

```json
"disable-hardware-acceleration": true
```

验证方式：看 gpu 进程命令行里出现 `--use-angle=d3d11-warp-webgl`（WARP 软件渲染）；再用探针扩展在 webview 内部 `postMessage` 回 `JS_RUNNING 900x1200`，说明脚本已执行、尺寸正常。

### 坑 4 · MarsCode 需要 proposed API 白名单

扩展用到 `inlineCompletionsAdditions` 等 proposed API，不放进白名单会在 activate 阶段被拒。`argv.json`：

```json
"enable-proposed-api": ["MarsCode.marscode-extension"]
```

完整的可用配置见 [`config/argv.json`](./config/argv.json)。

### 坑 5 · 扩展自动更新会把补丁覆盖掉

补丁打在扩展目录内部（`...\extensions\marscode.marscode-extension-1.7.16\resource\aiserver\aiServerMainV2.js`），扩展一升级（例如 1.7.16 → 1.7.18）就会被覆盖，问题原样复发。所以顺手关掉自动更新：

```json
// settings.json
"extensions.autoUpdate": false
```

**升级扩展后必须重新打坑 1、坑 2 的补丁**，这是本方案唯一的维护成本。

---

## 4. 诊断工具：用 CDP 看 webview 内部

光看日志判断"面板是不是真的渲染了"并不可靠，所以直接开调试端口读 DOM：

```powershell
# VM 内：带调试端口启动 VS Code
& "C:\Users\<user>\AppData\Local\Programs\Microsoft VS Code\Code.exe" --remote-debugging-port=9222
```

```bash
# Mac 侧：把 VM 的 9222 隧道到本地 9223
ssh -L 9223:127.0.0.1:9222 mac@<vm-ip>
```

```bash
python scripts/cdp.py targets                       # 列出所有 webview / 页面
python scripts/cdp.py eval <target> "<js 表达式>"    # 在目标 webview 里求值
python scripts/cdp.py reload <target> 15            # 重载并收集异常 / console
```

`cdp.py` 里 `REMOTE_PORT = 9222`、`LOCAL_PORT = 9223` 的映射就是为 SSH 隧道准备的：`/json/list` 返回的 `webSocketDebuggerUrl` 指向 VM 内地址，脚本会自动改写到本地端口。

用它可以确认三件事：webview 目标存在、脚本执行无 `Runtime.exceptionThrown`、`workbench.view.extension.trae` 命令可正常聚焦。

如果连 webview 都打不开，用探针扩展绕开 Trae 单独验证渲染能力：

```powershell
Copy-Item .\probe\zz-webprobe C:\Temp\zz-webprobe -Recurse -Force
.\probe\build-webprobe.ps1                  # 产出 C:\Temp\zz-webprobe.vsix
code --install-extension C:\Temp\zz-webprobe.vsix --force
```

`zz-webprobe` 会自己开一个 webview 面板，把 `JS_RUNNING <宽>x<高>`、UA、DPR 通过 `postMessage` 写进 `C:\Temp\webprobe.json`。`zz-probe` 更简单，只验证扩展能否 activate。用完记得跑 `cleanup.ps1` 卸载。

---

## 5. 目录结构

```
trae-ai-fix/
├── config/
│   └── argv.json                    # 可用的 argv.json（proposed API + 关硬件加速）
├── scripts/
│   ├── fix-ripgrep-platform.ps1     # 坑 1：给两张平台表补 Windows_NT-arm64（带备份 + 自校验）
│   ├── fix-agent-vcruntime.ps1      # 坑 2：补 VCRUNTIME140_1.dll 并复测 ai-agent.exe
│   ├── fix-disable-autoupdate.ps1   # 坑 5：settings.json 关掉 extensions.autoUpdate
│   ├── diag-logs.ps1                # 看 exthost.log + Trae 相关进程
│   ├── diag-server-main.ps1         # 扫 server-main 日志里的 TypeError / ripgrep / spawn 失败
│   ├── diag-agent-startup.ps1       # 看 ai-agent 的 debug.log 与模块加载行
│   ├── diag-native.ps1              # 在全部历史日志里 grep 原生模块 / arm64 相关线索
│   ├── diag-webview.ps1             # 汇总 webview 异常与 client 日志尾部
│   ├── cdp.py                       # 极简 CDP 客户端（targets / eval / reload）
│   └── cleanup.ps1                  # 清场：去掉快捷方式的调试端口、卸载探针扩展
├── probe/
│   ├── zz-probe/                    # 最小探针：验证扩展能否 activate
│   ├── zz-webprobe/                 # webview 探针：验证脚本执行 / 尺寸 / 消息通道
│   └── build-webprobe.ps1           # 把 zz-webprobe 打成 vsix
└── evidence/
    ├── 01-server-main-startup.txt   # 关键：TypeError 栈 + ai-agent 未被 spawn
    ├── 02-agent-vcruntime-fix.txt   # 补齐 VC 运行时后 ai-agent 能跑
    ├── 03-arm64-binary-missing.txt  # win32-arm64.7z 缺失的历史记录
    ├── 04-ripgrep-platform-map.txt  # 平台表上下文（确认只有 Windows_NT-x64）
    ├── 05-webview-health-ok.txt     # 修复后：心跳成功 + 登录 RPC 正常
    └── 06-exthost-trust.txt         # 排除项：exthost 干净、无 workspace trust 限制
```

---

## 6. 修复步骤

在 VM 内用**管理员 PowerShell**，按顺序执行（脚本里的路径是按 `C:\Users\mac` 写的，换机器需改 `$user`）：

```powershell
# 0) 先全部关掉 VS Code
Get-Process Code -ErrorAction SilentlyContinue | Stop-Process -Force

# 1) 坑 1：补平台映射表（会生成 aiServerMainV2.js.bak_orig）
.\scripts\fix-ripgrep-platform.ps1

# 2) 坑 2：补 VC 运行时并复测 ai-agent.exe（看 EXIT 与 stdout）
.\scripts\fix-agent-vcruntime.ps1

# 3) 坑 5：关掉扩展自动更新
.\scripts\fix-disable-autoupdate.ps1
```

```powershell
# 4) 覆盖 argv.json（坑 3 + 坑 4）
Copy-Item .\config\argv.json "$env:APPDATA\Code\argv.json" -Force
```

```powershell
# 5) 重启 VS Code，打开 Trae 面板发一条消息
# 6) 清场（去掉调试端口、卸载探针扩展）
.\scripts\cleanup.ps1
```

每一步的输出都写到 `C:\Temp\diag_*.txt`，可直接对照 `evidence/` 里的样本。

---

## 7. 验证

修复后应同时满足：

| 检查点 | 期望 |
|---|---|
| `server-main-*.log` | 不再出现 `ERR_INVALID_ARG_TYPE` / `getRipgrepPath` |
| `servers\<pid>\` 目录 | 出现 `ai-agent_0_*_stdout.log`、`ckg_0_*_stdout.log`、`toolhost-host\` 等子目录 |
| client 日志 | `checkServerHealth: received ping response, type: success` 持续出现 |
| RPC 追踪 | `[RPCTrace] [serverToClient]-[onRequest]-[authorize/getIsLogin] took 13ms` |
| 面板 | 发消息能收到 AI 回复 |

`evidence/05-webview-health-ok.txt` 就是修复后的实测日志。

---

## 8. 回滚

| 改动 | 回滚方式 |
|---|---|
| `aiServerMainV2.js` | 还原同目录下的 `aiServerMainV2.js.bak_orig` |
| `modules\ai-agent\` 下的 DLL | 直接删除新增的三个 DLL |
| `argv.json` | 删掉 `enable-proposed-api` 与 `disable-hardware-acceleration` 两行 |
| `settings.json` | 删掉 `extensions.autoUpdate` |

---

## 9. 排除过但不成立的怀疑

为了不让人再走一遍弯路，记录几个当时怀疑、最终被排除的方向：

| 怀疑 | 结论 |
|---|---|
| 网络 / 登录态问题 | 排除。`authorize/getIsLogin` 等 RPC 在修复前后都能正常往返 |
| workspace trust 拦截 | 排除。`extensions.json` / 存储里无受限项，`exthost` 无相关日志（`evidence/06`） |
| 扩展加载失败 | 排除。`exthost.log` 里 Trae 的命令全部注册成功，无 ERROR |
| 扩展目录里有多份副本互相打架 | 排除。本次只涉及 `~\.vscode\extensions` 一份，`~\.vscode-server` 为空 |
| 缺少 ARM64 原生二进制 | 不是缺文件，而是**表里没登记**（坑 1）；ARM64 Windows 跑 x64 二进制本身没问题 |

---

## 附：同一时段修复的 MQL Tools 编译输出问题

这次会话里顺带修掉的另一个问题（输出面板刷几十行 `.mqh` 路径 + 夹杂 `null` 行）不在本目录，源码在 [`extensions/mql-tool-modify`](../extensions/mql-tool-modify)，成因与解决办法记在 [`mt5-vm-remote/README.md`](../mt5-vm-remote/README.md) 的「坑 4」：`replaceLog()` 缺少空行 / 空匹配防御，且无条件打印每个 `#include` 条目。