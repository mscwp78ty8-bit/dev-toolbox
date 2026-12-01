# MQL Tools（macOS + CrossOver 改版）

本目录保存了 IDE 扩展 **MQL Tools** 的完整资源，以及针对 macOS（CrossOver / MT5 官方内置 Wine）环境所做的编译流程改造。

- 扩展 ID：`L-I-V.mql-tools`
- 版本：`0.1.0`
- 上游仓库：<https://github.com/L-I-V/MQL-Tools>
- 插件本体：[plugin/](./plugin)（可直接覆盖安装，见“安装”一节）
- 测试用例：[FractalMaRsiEaStrategy.mq4](./FractalMaRsiEaStrategy.mq4) / `FractalMaRsiEaStrategy.ex4`

支持的运行环境：

| 环境 | 编译器 | 状态 |
|---|---|---|
| CrossOver + MT4（Bottle `win10_64`） | `metaeditor.exe` | 可用 |
| MetaQuotes 官方 macOS 版 MT5（内置 Wine） | `MetaEditor64.exe` | 可用 |
| **Windows 11 虚拟机 + VS Code Remote-SSH** | VM 内原生 `MetaEditor64.exe` | 可用（见 [mt5-vm-remote](../../mt5-vm-remote)） |
| Windows（本机） | `metaeditor.exe` / `MetaEditor64.exe` | 沿用上游 |
| Linux（系统 wine） | `metaeditor.exe` | 沿用上游 |

> 除了 macOS 的 Wine 方案，本仓库还有一份「**Mac 编辑 + Windows 11 虚拟机原生编译**」的方案：VS Code 通过 Remote-SSH 直连 Parallels 里的 Win11，扩展在 VM 侧原生运行，没有 Wine 层、编译器与终端版本完全一致。搭建流程与踩坑见 [mt5-vm-remote/README.md](../../mt5-vm-remote/README.md)。本目录的扩展源码已同步应用该方案所需的三处修复（`extensionDependencies` 移除、`Cpp_prop` 空值防护、`including` 输出收敛），两种方案共用同一份源码。

---

## 1. 目录结构

```
extensions/mql-tool-modify/
├── README.md                    本文件
├── FractalMaRsiEaStrategy.mq4   测试源码（编译对象）
├── FractalMaRsiEaStrategy.ex4   测试产物
└── plugin/                      插件完整资源（= 已安装扩展目录的内容）
    ├── package.json             扩展清单（命令、菜单、快捷键、配置项）
    ├── package.nls.json         界面文案（英文）
    ├── package.nls.ru.json      界面文案（俄文）
    ├── landes.json              多语言运行时文案
    ├── landes.ru.json
    ├── changelog.md             上游更新日志
    ├── readme.md                上游原始说明
    ├── .vsixmanifest            扩展清单（VSIX 元数据）
    ├── out/                     运行时 JS（main = out/extension.js）
    │   ├── extension.js         编译流程（本次改造集中在此文件）
    │   ├── provider.js          悬停 / 补全 / 签名帮助 / 颜色预览
    │   ├── contextMenu.js       右键菜单功能（插入模板、导入、时间等）
    │   ├── addIcon.js           图标安装
    │   ├── createProperties.js  配置生成
    │   └── help.js              F1 帮助（CHM）
    ├── data/                    函数库、颜色表、错误码（必需）
    ├── files/                   MetaEditor 辅助程序 + 图标（必需）
    │   ├── MQL Tools_Compiler.exe   Compile Script 用（macOS 下不生效）
    │   ├── KeyHH.exe                打开 CHM 帮助的 Windows 程序
    │   └── icons/                   文件图标资源
    ├── images/  media/  syntaxes/   图标与语法定义
    ├── .gitignore               忽略 files/help/*.chm
    └── ...
```

> 说明 1：`out/extension.js.backup`、`out/extension.js.bak` 是历史上一次失败改动留下的**截断损坏文件**，未纳入本目录。
>
> 说明 2：`plugin` 目录约 **4.2 MB**。上游原包里 `files/help/` 的 13 个 `.chm` 离线帮助文档（约 79 MB）**已剔除**，原因见第 8 节第 5 条——插件首次按 F1 时会自动从上游 GitHub 下载所需语言的那一个 `.chm`。

---

## 2. 相对原始版本改了什么

原始版本（上游 `L-I-V/MQL-Tools` v0.1.0，`out/extension.js` 共 342 行）**只支持 Windows**：

```js
if (os === 'linux') {            // 只有 Linux 走 wine
    command = `cd "${DirAbsPath}" && wine "${CompRelPath}" ...`;
}
else {command = `"${MetaDir}" /compile:"${path}" ...`;}   // macOS 落在这里 → 直接执行 .exe，必然失败
```

在 macOS 上 `os === 'darwin'`，会进入 `else` 分支，把一个 Windows 的 `.exe` 路径当作可执行文件交给 `child_process.exec`，因此**原始版本在 macOS 上完全无法编译**。本次改造共 6 类：

| # | 改动 | 位置（`out/extension.js`） |
|---|---|---|
| 1 | macOS 走 CrossOver wine 调用 metaeditor | `Compile()` 的 `darwinEnv` 分支 |
| 2 | macOS 路径自动转换为 Windows 盘符路径（`/.../drive_c/` → `C:\`，其余 → `Z:\`） | `toWindowsPath()` |
| 3 | 编译成功后把 `.ex4/.ex5` 自动分发到 MT4 的 `Experts/<源文件父目录名>/` | 常量 `EXPERTS_COPY_DIR`、`resolveDistDir()` |
| 4 | MT5 官方 macOS 版（内置 Wine）适配 | `MT5_PREFIX_DIR`、`findMt5Wine()`、`resolveMt5Env()`、`ensureNoSpaceLink()` |
| 5 | 编译卡死 / 无结果 / 无错误提示的修复（`execFile` 数组传参、禁用 mono/gecko、轮询日志） | `Compile()` 内 `execOpts` / `mt5Args` / `onDone` / `pollTimer` |
| 6 | 编译速度优化（wineserver 常驻、轮询 100ms、`ps` 结果缓存） | `ensureWineServer()`、`runningMt5Wine()` 的 `_psCache`、`activate()` |

### 改动 1/2：macOS 编译命令

```js
if (os === 'linux' || os === 'darwin') {
    ...
    if (os === 'darwin') {
        // 把 macOS 路径转换成 Windows 格式
        let winMetaDir = MetaDir.replace('/Users/mac/Library/Application Support/CrossOver/Bottles/win10_64/drive_c/', 'C:\\').replace(/\//g, '\\');
        let winPath    = path.replace(同上).replace(/\//g, '\\');
        let winLogFile = logFile.replace(同上).replace(/\//g, '\\');

        command = `/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine --bottle win10_64 --cx-app "${winMetaDir}" /compile:"${winPath}"${includefile}${...} /log:"${winLogFile}"`;
    } else {
        command = `cd "${DirAbsPath}" && wine ...`;   // Linux 保持原样
    }
}
```

关键点：`--cx-app` 让 CrossOver 直接以「应用」方式启动 Windows 程序，`/compile:` 与 `/log:` 参数都使用 **Windows 路径**，因为 metaeditor 运行在 Wine 里只认盘符路径。

> 注意：CrossOver 分支目前仍使用字符串 `command` + `exec`（Roadmap 中列了「同步改成 `execFile`」）。MT5 官方版分支已改为 `execFile` 数组传参，见 2.2 节。

### 改动 3：编译成功后自动分发产物（本次新增的核心需求）

常量（`out/extension.js`）：

```js
const EXPERTS_COPY_DIR = '/Users/mac/Library/Application Support/CrossOver/Bottles/win10_64/drive_c/users/crossover/AppData/Roaming/MetaQuotes/Terminal/2191F4A3D14D7B4B1EBB84F924777883/MQL4/Experts';
```

分发逻辑（紧跟在编译日志解析之后，目标目录由 `resolveDistDir(path)` 决定）：

```js
if (os === 'darwin' && rt !== 0 && log && !log.error && (extension === '.mq4' || extension === '.mq5')) {
    const outExt = extension === '.mq5' ? '.ex5' : '.ex4',
        outName = pathModule.basename(path, extension) + outExt,
        outFile = pathModule.join(pathModule.dirname(path), outName),
        subDir  = resolveDistDir(path);
    try {
        fs.existsSync(subDir) || fs.mkdirSync(subDir, { recursive: true });
        if (fs.existsSync(outFile)) {
            fs.copyFileSync(outFile, pathModule.join(subDir, outName));
            outputChannel.appendLine(`[Done] ${outName} >>> ${subDir} <<<`);
        } else {
            outputChannel.appendLine(`[Warning] ${outFile} not found`);
        }
    } catch (err) {
        outputChannel.appendLine(`[Error] ${err.message}`);
    }
}
```

行为规则：

1. 只在**编译成功**时触发（`log.error` 为假）；
2. 只在 `compileFile`(rt=1) 与 `compileScript`(rt=2) 触发，`checkFile`(rt=0) 只检查不拷贝；
3. 子目录名**取源文件的父目录名**，因此 `extensions/mql-tool-modify/FractalMaRsiEaStrategy.mq4` → `Experts/mql-tool-modify/`，路径不写死在代码里；
4. 子目录不存在则递归创建；
5. 拷贝失败只写输出面板，不影响编译结果展示。

以本目录的测试文件为例，最终落点是：

```
.../Terminal/2191F4A3D14D7B4B1EBB84F924777883/MQL4/Experts/mql-tool-modify/FractalMaRsiEaStrategy.ex4
```

---

## 2.1 MT5 官方 macOS 版（内置 Wine）自动适配

除 CrossOver 外，扩展现在也支持 MetaQuotes **官方 macOS 版 MT5**（其内置 Wine 10.0，前缀为 `net.metaquotes.wine.metatrader5`）。

检测顺序：

1. `mql_tools.Metaeditor.Metaeditor5Dir` 所在前缀若为官方版前缀，走官方版逻辑；
2. 自动在 `/Applications` 下查找 `MetaTrader 5*.app`，取其中的 `Contents/SharedSupport/wine/bin/wine64`；也可用环境变量 `MQL_TOOLS_WINE` 强制指定；
3. 找不到官方版则回退到原 CrossOver 逻辑。

官方版逻辑要点（`out/extension.js`）：

- 自动创建无空格符号链接 `drive_c/mt5` → `Program Files/MetaTrader 5`，编译器与 include 全部走 `C:\mt5\...`，避免 `/include:` 参数在空格处被截断（这是官方版最坑的一点）；
- 源码/日志位于 `drive_c` 之外时（如本仓库的 `extensions/`），自动映射为 `Z:\...`（Wine 默认把 `Z:` 指向 `/`）；
- `Include5Dir` 留空时自动使用 `C:\mt5\MQL5`；
- 调用时注入 `WINEPREFIX` 与 `WINEDEBUG=-all`；
- 编译前检查 LiveUpdate 目录是否已 `chflags uchg` 冻结，未冻结则在输出面板给出反调试弹窗告警；
- 产物分发：源文件路径中含 `MQL5` 段时，按相对路径复制到 `<MT5 安装目录>/MQL5/...`（例如 `.../MQL5/Experts/NWE_RSI_ATR_Scalper.ex5`），否则沿用旧的 `Experts/<父目录名>/` 规则；
- `Open in MetaEditor` 同样改用内置 Wine 启动；
- 校验 `Metaeditor5Dir` 文件名改为大小写不敏感（官方版实际文件名是 `MetaEditor64.exe`）。

实测：编译 `extensions/NWE_RSI_ATR_Scalper` 得到 `Result: 0 errors, 0 warnings`，`.ex5` 正常生成，`.log` 正常写入 `Z:` 路径。

---

## 2.2 编译卡死 / 无结果 / 无错误提示的修复

**症状**：点击编辑器标题栏编译按钮后，状态栏 `MQL Tools: Compiling` 转圈十几秒才消失；源码里故意写了错误也**没有编译结果**；输出面板只有两行 `[Info] MT5 wine: ...` / `[Info] MT5 install: ...`，没有 `Result: x errors y warnings`。

三个根因（相互叠加）：

| # | 根因 | 后果 |
|---|---|---|
| 1 | `findMt5Wine()` 按「路径最短」优先，选中了 `/Applications/MetaTrader 5.app`（5.0.5260），而用户实际运行的是 `/Applications/MetaTrader 5 2.app`（5.0.4865） | 两份 wine 二进制不兼容 → 触发 wineboot 前缀升级 → 弹出 `control.exe appwiz.cpl` 模态框 → 子进程永不返回 |
| 2 | 命令行用字面双引号包裹参数（`` `/compile:"${winPath}"` ``） | `MetaEditor64.exe` 把引号当参数内容，识别不到 `/compile:`，静默弹隐藏对话框、不写日志 |
| 3 | 首次启动前缀检查会拉起 Wine Mono Installer | 模态对话框挡住进程，`exec` 回调永不触发 |

对应修复：

**① 选对 wine：探测「正在运行的 MT5」并缓存结果**

`ps -o command=` 会截断命令行导致探测失败，改用 `ps -ww` 拿完整参数，并按「带 `explorer.exe` 的会话」加权打分；结果同时写入前缀目录的 `.mql-tools-wine` 缓存，下次直接复用，不再按路径长短猜。

```js
function runningMt5Wine() {
    if (os !== 'darwin') return null;
    if (Date.now() - _psCache.at < 60000) return _psCache.val;
    const ps = childProcess.execSync('ps -ww -o command= -ax', { encoding: 'utf8' });
    const reg = /(\/Applications\/.+?\.app)\/Contents\/(?:SharedSupport\/wine|MacOS)/;
    const score = {};
    for (const line of ps.split('\n')) {
        if (!line.includes('wine64-preloader') && !line.includes('.app/Contents/MacOS')) continue;
        const m = line.match(reg);
        if (!m) continue;
        const app = m[1];
        if (!fs.existsSync(pathModule.join(app, 'Contents', 'SharedSupport', 'wine', 'bin', 'wine64'))) continue;
        score[app] = (score[app] || 0) + (line.includes('explorer.exe') ? 10 : 1);
    }
    const best = Object.keys(score).sort((a, b) => score[b] - score[a])[0];
    const val = best ? pathModule.join(best, 'Contents', 'SharedSupport', 'wine', 'bin', 'wine64') : null;
    _psCache = { at: Date.now(), val: val };
    return val;
}
```

**② 改用 `execFile` + 参数数组，彻底去掉字面引号**

传给 wine 的就是干净的 4 个参数，引号不再参与解析：

```js
mt5Args = [
    `${shortRoot}\\${Nm}`,              // C:\mt5\MetaEditor64.exe
    `/compile:${toWindowsPath(path)}`,  // Z:\...\Foo.mq5
    `/include:${incWin}`,               // C:\mt5\MQL5
    `/log:${toWindowsPath(logFile)}`
];
if (!(rt === 1 || (rt === 2 && cme))) mt5Args.push('/s');
// ...
childProcess.execFile(darwinEnv.wine, mt5Args, execOpts, onDone);
```

**③ 禁用 mono / gecko，杜绝安装弹窗**

```js
const execOpts = {
    env: Object.assign({}, process.env, {
        WINEPREFIX: darwinEnv.prefix,
        WINEDEBUG: '-all',
        WINEDLLOVERRIDES: 'mscoree=d;mshtml=d'   // 无头 wine 任务的标准配置
    }),
    timeout: 120000,
    maxBuffer: 20 * 1024 * 1024
};
```

MQL5 的 MetaEditor 是原生 Win32 程序，完全不需要 .NET / Mono；装 Mono 只会多花时间并扰动正在使用的前缀。

**④ 不再死等进程退出，改为轮询日志**

日志文件出现的时间点早于进程退出，只要日志里出现 `Result:` 就可以收尾：

```js
pollTimer = setInterval(() => {
    if (finished) return clearInterval(pollTimer);
    try {
        if (fs.existsSync(logFile) && /Result:/i.test(fs.readFileSync(logFile, 'ucs-2'))) onDone(null, '', '');
    } catch (e) { }
}, 100);
```

**⑤ 附带修掉日志解析里的 `null` 行**

`including` 行的正则原本要求行尾存在一个单引号，实际日志没有，`match()` 返回 `null` 被 `String()` 转成了字面量 `null` 输出。已去掉多余的引号匹配并加 `trim()`。

**⑥ 右键 `Open in MetaEditor` 同步改造**

`out/contextMenu.js` 同样改为 `execFile` 数组传参并注入 `WINEDLLOVERRIDES`，避免另开一条会弹窗的路径。

---

## 2.3 编译速度优化

编译日志里编译器自报的 `xxxx msec elapsed` 只是**编译器自身**的耗时，完整链路还要加上 wine 启动。实测分解如下：

| 阶段 | 冷启动 | 热启动 |
|---|---|---|
| 前置开销（`ps` 探测等） | 76ms | 76ms |
| **wine 启动 → 编译器开始工作** | **2900ms** | 470ms |
| **编译本身**（编译器自报） | **1200ms** | 1200ms |
| 日志落盘 + 轮询发现 | ~200ms | ~90ms |
| **合计** | **~4.5s** | **~2.4s** |

真正的元凶是 **wine 冷启动**：`wineserver` 在最后一个客户端退出后约 **3 秒**自杀，两次编译间隔一长就每次都要付 2.9s。

优化手段：

**① 让 `wineserver` 常驻（最大收益，约 1.3s）**

`wineserver -p`（persistent）可让服务进程不再自杀。实测拉起只需 **31ms**，因此用 `spawnSync` 同步执行，避免与 wine 客户端竞争：

```js
function ensureWineServer(wine, prefix) {
    const ws = pathModule.join(pathModule.dirname(wine), 'wineserver');
    if (!fs.existsSync(ws)) return;
    childProcess.spawnSync(ws, ['-p'], {
        env: Object.assign({}, process.env, { WINEPREFIX: prefix, WINEDEBUG: '-all' }),
        timeout: 5000,
        stdio: 'ignore'
    });
}
```

> 踩坑记录：一开始用异步 `spawn`，它和 wine 客户端**同时**启动 wineserver 产生竞争，冷启动反而从 2.98s 涨到 3.56s。改成 `spawnSync` 后才正常。

**② 扩展激活时预热一次**

打开 IDE 后 5 秒自动拉起 wineserver，第一次点编译就已经是热态：

```js
if (os === 'darwin') {
    setTimeout(() => {
        try {
            const env = resolveMt5Env();
            if (env) ensureWineServer(env.wine, env.prefix);
        } catch (e) { }
    }, 5000);
}
```

**③ 轮询粒度 400ms → 100ms**，最坏情况省 300ms。

**④ `ps` 探测结果 60 秒内存缓存**，省掉每次编译 fork 一次 `ps` 的 35ms。

优化前后实测对比：

| 场景 | 优化前 | 优化后 |
|---|---|---|
| 首次冷启动 | 4.5s | **3.9s** |
| 间隔 10 秒再编译 | 4.5s | **2.93s** |
| 间隔 30 秒再编译 | 4.5s | **2.93s** |
| 连续编译 | 4.5s | **2.42s** |

**代价**：`wineserver -p` 会让前缀常驻一批 `services.exe` / `rpcss.exe` / `winedevice.exe` 进程（约 100MB 内存）。想清理随时执行：

```bash
WINEPREFIX="$HOME/Library/Application Support/net.metaquotes.wine.metatrader5" \
"/Applications/MetaTrader 5 2.app/Contents/SharedSupport/wine/bin/wineserver" -k
```

> 如果编译时 MT5 终端本身是开着的，还能更快（约 2.4s）：终端已经维持着 wineserver 与 desktop 进程，等于天然热启动。

---

## 3. 功能一览

继承自上游的编辑器能力：

- `.mq4 / .mq5 / .mqh` 语法高亮与颜色常量预览（`C'255,0,0'`、`D'2020.01.01'` 等）
- 悬停提示、函数补全、参数签名帮助（基于 `data/items.json` 函数库）
- 一键插入文件头模板、`#resource`、`#import`、编译时间、图标名
- 右键菜单“MQL Tools”子菜单、`F1` 调起离线 CHM 帮助（多语言）
- 编辑器标题栏按钮：编译 / 检查 / 编译脚本

本改版新增：

- macOS 下通过 CrossOver Wine 调用 `metaeditor.exe` 完成编译 / 检查（上游仅 Windows / Linux）
- 支持 MetaQuotes 官方 macOS 版 MT5（内置 Wine），自动探测 wine 与前缀、自动规避带空格路径
- 编译成功后自动把 `.ex4/.ex5` 复制到 `Experts/` 或 MT5 `MQL5/` 下与源目录同名的子目录
- 编译链路可靠性修复：不再卡死、不再弹 Wine Mono 安装框、错误能被完整输出
- 编译速度优化：wineserver 常驻 + 日志轮询，冷启动 4.5s → 稳定 **约 2.9s**

---

## 4. 安装

> 前提：以下二选一——① 已安装 CrossOver，且 Bottle 名为 `win10_64`，其中装有 MetaTrader 4（含 `metaeditor.exe`）；② 已安装 MetaQuotes 官方 macOS 版 MetaTrader 5（内置 Wine，含 `MetaEditor64.exe`）。

### 方式一：覆盖已安装的扩展（推荐，最省事）

先确认 IDE 里已经安装过 `L-I-V.mql-tools`（未安装请用方式二）。

Trae CN：

```bash
rsync -a "extensions/mql-tool-modify/plugin/" "$HOME/.trae-cn/extensions/l-i-v.mql-tools-0.1.0/"
```

VS Code：

```bash
rsync -a "extensions/mql-tool-modify/plugin/" "$HOME/.vscode/extensions/l-i-v.mql-tools-0.1.0/"
```

然后在 IDE 中执行 `Developer: Reload Window`（命令面板 `Cmd+Shift+P`）或直接重启 IDE 生效。

### 方式二：打包成 VSIX 安装（适合全新环境 / 分发给别人）

```bash
cd extensions/mql-tool-modify/plugin
npx @vscode/vsce package --no-dependencies
# 生成 mql-tools-0.1.0.vsix
```

安装：

- VS Code：`code --install-extension mql-tools-0.1.0.vsix --force`
- Trae / 其他 VS Code 内核 IDE：扩展面板右上角 `...` → “Install from VSIX...” → 选择该文件

> 若本机已装同版本 0.1.0，VSIX 安装会被视为“已安装”，请用 `--force`，或先卸载再装。

### 方式三：全新手工安装（无 VSIX、也没有已装扩展时）

1. 把 `plugin/` 内容复制到 `~/.trae-cn/extensions/l-i-v.mql-tools-0.1.0/`（目录名必须是 `发布者.扩展名-版本号`）；
2. 在 `~/.trae-cn/extensions/extensions.json` 中追加一条对应记录（结构与其它条目一致）；
3. 重启 IDE。

---

## 5. 必要配置

在 IDE 的 `settings.json` 中：

```jsonc
{
  // 必须：指向 metaeditor.exe（不是 terminal.exe），代码会校验文件名
  "mql_tools.Metaeditor.Metaeditor4Dir": "/Users/mac/Library/Application Support/CrossOver/Bottles/win10_64/drive_c/Program Files (x86)/MetaTrader 4 EXNESS/metaeditor.exe",

  // 可选：Include 目录（为空则不加 /include 参数）
  "mql_tools.Metaeditor.Include4Dir": "",
  "mql_tools.Metaeditor.Include5Dir": "",

  // MT5 官方 macOS 版（内置 Wine）—— 必须填 MetaEditor64.exe，不能填 terminal64.exe
  "mql_tools.Metaeditor.Metaeditor5Dir": "/Users/mac/Library/Application Support/net.metaquotes.wine.metatrader5/drive_c/Program Files/MetaTrader 5/MetaEditor64.exe",

  // 可选：编译后是否删除 .log
  "mql_tools.LogFile.DeleteLog": true,

  // 可选：编辑器标题栏按钮显隐
  "mql_tools.ShowButton.Compile": true,
  "mql_tools.ShowButton.Check": true,
  "mql_tools.ShowButton.Script": false
}
```

注意：`Metaeditor4Dir` 的**文件名必须是** `metaeditor.exe` 或 `metaeditor64.exe`，否则插件直接报路径错误并中止；`Metaeditor5Dir` 同理（填 `terminal64.exe` 会校验失败，需填 `metaeditor64.exe`）。

---

## 6. 使用

1. 打开 `.mq4/.mq5` 文件；
2. 三种入口任选：
   - 编辑器标题栏的编译按钮；
   - 命令面板：`MQL: Compile File`（编译）/ `MQL: Check File`（只检查）/ `MQL: Compile Script`；
   - 快捷键：编译 `Ctrl+Shift+X`、检查 `Ctrl+Shift+Z`、编译脚本 `Ctrl+Shift+C`（可在 `package.json` 的 `keybindings` 中改）；
3. 结果看输出面板 **MQL** 频道（MT5 官方版实测输出）：

```
[Starting] [11:23:39] Compiling >>> NWE_RSI_ATR_Scalper.mq5 <<<
[Info] MT5 wine: /Applications/MetaTrader 5 2.app/Contents/SharedSupport/wine/bin/wine64
[Info] MT5 install: C:\mt5 -> .../net.metaquotes.wine.metatrader5/drive_c/Program Files/MetaTrader 5
NWE_RSI_ATR_Scalper.mq5
C:\mt5\MQL5\Include\Trade\Trade.mqh
...
error : 'aaaaaaff' - undeclared identifier (1774)
error : 'ddddd' - undeclared identifier (1789)
[Error] Result: 3 errors 0 warnings
```

成功时最后一行是 `[Done] Result: 0 errors 0 warnings 1233 msec elapsed cpu='X64 Regular'`，随后打印分发结果：

```
[Done] NWE_RSI_ATR_Scalper.ex5 >>> .../MQL5/Experts <<<
```

4. 编译成功后到分发目录确认 `.ex4/.ex5`，在 MT4/MT5 里刷新导航器即可看到该 EA。

> 正常一次编译总耗时约 **2.9s**（其中编译器自身约 1.2s）。若超过 10 秒仍无输出，多半是 wine 前缀弹出了模态对话框，见第 2.2 节。

---

## 7. 如何修改分发目标

`out/extension.js` 中有两处写死的 macOS 路径，换 Bottle / 换 MT4 实例时需同步改：

| 用途 | 位置 |
|---|---|
| 分发目标 `Experts` 目录（回退规则） | `out/extension.js` 常量 `EXPERTS_COPY_DIR` |
| 分发目标自动推导（源路径含 `MQL5` 时） | `resolveDistDir()` |
| macOS → Windows 路径转换（`drive_c/` → `C:\`，其余 → `Z:\`） | `toWindowsPath()` |
| 无空格符号链接 `drive_c/mt5` | `ensureNoSpaceLink()` |
| 官方 MT5 前缀与 Wine 探测 | 常量 `MT5_PREFIX_DIR`、`findMt5Wine()`、`runningMt5Wine()`、`resolveMt5Env()` |
| LiveUpdate 冻结检查 | `liveUpdateDirs()`、`checkUpdateFrozen()` |
| wine 服务常驻（性能优化） | `ensureWineServer()` |
| CrossOver 回退：wine 可执行文件与 Bottle 名 | `out/extension.js` 中 `--bottle win10_64` 分支 |

`MetaQuotes/Terminal/<32位ID>` 是 MT4 实例 ID，每台机器/每个安装不同，可在 `~/Library/Application Support/CrossOver/Bottles/win10_64/drive_c/users/crossover/AppData/Roaming/MetaQuotes/Terminal/` 下查看实际目录名。

---

## 8. 已知限制

1. **CrossOver 回退路径写死**：`win10_64` 与 `/Applications/CrossOver.app/...` 仅在未检测到官方 MT5 时使用，与 `mql_tools.Metaeditor.WinePrefixME4` 配置项无关（该配置项在本版本代码中未被读取）。官方 MT5 的 Wine 会按 `/Applications/MetaTrader 5*.app` 自动探测，也可用环境变量 `MQL_TOOLS_WINE` 覆盖。
2. **`Compile Script`（rt=2）在 macOS 上不可用**：编译本身成功后，它会 `execSync` 调用 Windows 专用的 `files/MQL Tools_Compiler.exe`（用于自动拉起 MetaEditor），在 macOS 下会报错。日常请使用 `Compile File`。
3. **`.mqh` 仅能检查**：头文件走 `rt=0`，不会产生可分发产物。
4. **版本号仍是 0.1.0**：便于覆盖安装；若要与上游区分，可在 `package.json` 改 `version`（目录名需同步改）。
5. **离线帮助文档已剔除**：`plugin` 目录现约 **4.2 MB**，上游原包 `files/help/` 下的 13 个 `.chm`（约 79 MB）已删除。`out/help.js` 的 `download()` 会在首次按 F1 时自动从上游 GitHub 拉取**当前语言**对应的那一个 `.chm` 并写入 `files/help/`，因此功能不受影响（仅在 macOS 下因 `KeyHH.exe` 是 Windows 程序而无法真正弹出帮助）。`plugin/.gitignore` 已忽略 `files/help/*.chm`，避免误入库。
6. **已删除两张无引用图片**：`images/ctrlAltD.gif`、`images/mp.gif`（上游 readme 与代码均未引用）。`images/mql_icon_mini.png` 被 `provider.js` 使用，已保留。
7. **wine 服务会常驻**：为提升编译速度，扩展会执行 `wineserver -p`，因此 MT5 前缀下会常驻 `services.exe` / `rpcss.exe` / `winedevice.exe` 等约 5~6 个进程（约 100MB 内存）。这是预期行为，不是泄漏；用 `wineserver -k` 可随时清理（见 2.3 节）。
8. **多份 MT5 安装时依赖「正在运行的进程」判断**：若 `/Applications` 下存在多个 `MetaTrader 5*.app`，扩展优先按正在运行的进程选择对应 wine，并缓存到 `~/Library/Application Support/net.metaquotes.wine.metatrader5/.mql-tools-wine`。若检测不到运行中的进程、缓存也失效，会回退为「路径最短优先」，此时可能选到非预期的版本——用环境变量 `MQL_TOOLS_WINE` 显式指定最稳妥。
9. **不要安装 Wine Mono**：MQL5 的 MetaEditor 是原生 Win32 程序，不需要 .NET。安装 Mono 只会延长首次启动时间并可能扰动正在使用的前缀。

---

## 9. 验证记录

**语法与部署**

- `node --check plugin/out/*.js` 全部通过；
- 已部署到 `~/.trae-cn/extensions/l-i-v.mql-tools-0.1.0/` 与 `~/.vscode/extensions/l-i-v.mql-tools-0.1.0/`，两处 `out/extension.js`、`out/contextMenu.js` 与仓库内文件逐字节一致。

**编译链路（MT5 官方版 5.0.4865，wine-10.0）**

| 用例 | 结果 |
|---|---|
| 源码含 3 个编译错误 | 3.27s 返回，正确输出 3 条 `error` 与 `[Error] Result: 3 errors 0 warnings` |
| 源码无错误 | `[Done] Result: 0 errors 0 warnings`，`.ex5` 正确分发到 `MQL5/Experts/` |
| wine 进程全部退出（冷启动） | 无弹窗、无卡死，3.9s 完成 |
| 连续编译 / 间隔 10s / 间隔 30s | 分别 2.42s / 2.93s / 2.93s，无冷启动惩罚 |
| 编译时 MT5 终端保持开启 | 2.4s |

**回归项**

- 日志解析不再输出字面量 `null` 行；
- `Wine Mono Installer` 弹窗不再出现（`WINEDLLOVERRIDES=mscoree=d;mshtml=d`）；
- 右键 `Open in MetaEditor` 走同一条 `execFile` 路径，行为一致。

**仓库瘦身**

- `plugin` 目录 84 MB → **4.2 MB**（删除 13 个 `.chm` 与 2 张无引用图片，共 48 个文件）；`extensions/mql-tool-modify` 当前 52 个文件、约 4.4 MB。

---

## 附录：提交到 GitHub Desktop

本目录位于 `dev-toolbox` 仓库内，该仓库已有远程：`https://github.com/mscwp78ty8-bit/dev-toolbox.git`（分支 `main` 跟踪 `origin/main`）。

本次改动只涉及 4 个文件：

```
extensions/mql-tool-modify/README.md
extensions/mql-tool-modify/plugin/out/extension.js
extensions/mql-tool-modify/plugin/out/contextMenu.js
README.md                                 ← 仓库根目录（同步更新）
```

提交步骤：

1. GitHub Desktop 中 `File → Add local repository`，选择 `/Users/mac/Projects/dev-toolbox`（若已在列表中则直接选中）；
2. 左侧 **Changes** 里**只勾选**上面 4 个文件。仓库里同时存在一些与本任务无关的改动（`war3-crossover-fix/` 下的脚本、`extensions/NWE_RSI_ATR_Scalper/` 测试工程、`.vscode/`、`.tmp_fix_hitoolbox.py` 等），**不要勾选**，否则会把无关改动一起提交；
3. 填 Summary，例如：

   ```
   fix(mql-tools): 修复 macOS 编译卡死并优化编译速度
   ```

   Description 可写：

   ```
   - exec 改为 execFile 数组传参，去掉字面引号导致的 /compile: 参数解析失败
   - 注入 WINEDLLOVERRIDES=mscoree=d;mshtml=d，禁用 Wine Mono/Gecko 模态弹窗
   - 按运行中的 MT5 进程选择 wine 版本并缓存，避免多份安装选错导致前缀升级卡死
   - 改用轮询日志 Result: 行收尾，不再死等进程退出
   - wineserver -p 常驻 + 日志轮询 100ms + ps 结果缓存，冷启动 4.5s → 稳定 2.9s
   - 修复日志解析 including 行输出 null 的问题
   ```

4. 点 **Commit to main**，再点右上角 **Push origin** 推送；
5. 若推送被拒（远程有新提交），先 **Pull origin** 再 Push。

> `plugin/files/help/*.chm` 已被 `plugin/.gitignore` 忽略，不会出现在 Changes 列表里。`.DS_Store`、`node_modules/`、`*.log` 由仓库根目录 `.gitignore` 忽略。