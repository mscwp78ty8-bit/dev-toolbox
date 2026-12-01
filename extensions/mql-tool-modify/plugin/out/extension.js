'use strict';
const url = require('url');
const vscode = require('vscode');
const childProcess = require('child_process');
const fs = require('fs');
const pathModule = require('path');
const sleep = require('util').promisify(setTimeout);
const language = vscode.env.language;
const { Help } = require("./help");
const { ShowFiles, InsertNameFileMQH, InsertMQH, InsertNameFileMQL, InsertMQL, InsertResource, InsertImport, InsertTime, InsertIcon, OpenFileInMetaEditor, CreateComment } = require("./contextMenu");
const { IconsInstallation } = require("./addIcon");
const { Hover_log, DefinitionProvider, Hover_MQL, ItemProvider, HelpProvider, ColorProvider } = require("./provider");
const { Cpp_prop, CreateProperties } = require("./createProperties");
const outputChannel = vscode.window.createOutputChannel('MQL', 'mql-output');
const os = process.platform;
const homeDir = require('os').homedir();
const EXPERTS_COPY_DIR = '/Users/mac/Library/Application Support/CrossOver/Bottles/win10_64/drive_c/users/crossover/AppData/Roaming/MetaQuotes/Terminal/2191F4A3D14D7B4B1EBB84F924777883/MQL4/Experts';
const MT5_PREFIX_DIR = pathModule.join(homeDir, 'Library', 'Application Support', 'net.metaquotes.wine.metatrader5');

const MT5_WINE_CACHE = pathModule.join(MT5_PREFIX_DIR, '.mql-tools-wine');

let _psCache = { at: 0, val: null };

function runningMt5Wine() {
    if (os !== 'darwin') return null;
    if (Date.now() - _psCache.at < 60000) return _psCache.val;
    try {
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
    } catch (e) { return null; }
}

function ensureWineServer(wine, prefix) {
    try {
        const ws = pathModule.join(pathModule.dirname(wine), 'wineserver');
        if (!fs.existsSync(ws)) return;
        childProcess.spawnSync(ws, ['-p'], {
            env: Object.assign({}, process.env, { WINEPREFIX: prefix, WINEDEBUG: '-all' }),
            timeout: 5000,
            stdio: 'ignore'
        });
    } catch (e) { }
}

function findMt5Wine() {
    if (os !== 'darwin') return null;
    if (process.env.MQL_TOOLS_WINE && fs.existsSync(process.env.MQL_TOOLS_WINE)) return process.env.MQL_TOOLS_WINE;
    const running = runningMt5Wine();
    if (running) {
        try { fs.writeFileSync(MT5_WINE_CACHE, running); } catch (e) { }
        return running;
    }
    try {
        const cached = fs.readFileSync(MT5_WINE_CACHE, 'utf8').trim();
        if (cached && fs.existsSync(cached)) return cached;
    } catch (e) { }
    let apps = [];
    try {
        apps = fs.readdirSync('/Applications').filter(n => n.startsWith('MetaTrader 5') && n.endsWith('.app'));
    } catch (e) { apps = []; }
    apps.sort((a, b) => a.length - b.length || a.localeCompare(b));
    for (const app of apps) {
        const wine = pathModule.join('/Applications', app, 'Contents', 'SharedSupport', 'wine', 'bin', 'wine64');
        if (fs.existsSync(wine)) return wine;
    }
    return null;
}

function resolveMt5Env() {
    if (os !== 'darwin') return null;
    if (!fs.existsSync(MT5_PREFIX_DIR)) return null;
    const wine = findMt5Wine();
    return wine ? { wine: wine, prefix: MT5_PREFIX_DIR } : null;
}

function toWindowsPath(p) {
    const posix = p.replace(/\\/g, '/');
    const i = posix.indexOf('/drive_c/');
    if (i >= 0) return 'C:\\' + posix.slice(i + '/drive_c/'.length).replace(/\//g, '\\');
    return 'Z:' + posix.replace(/\//g, '\\');
}

function ensureNoSpaceLink(installDir) {
    const driveC = pathModule.join(MT5_PREFIX_DIR, 'drive_c');
    let real = installDir;
    try { real = fs.realpathSync(installDir); } catch (e) { }
    for (const name of ['mt5', 'mt5-alt', 'mt5-alt2']) {
        const link = pathModule.join(driveC, name);
        if (!fs.existsSync(link)) {
            try { fs.symlinkSync(installDir, link, 'dir'); return 'C:\\' + name; } catch (e) { return toWindowsPath(installDir); }
        }
        try { if (fs.realpathSync(link) === real) return 'C:\\' + name; } catch (e) { }
    }
    return toWindowsPath(installDir);
}

function bsdFlags(p) {
    try { return parseInt(childProcess.execSync(`stat -f %f "${p}"`, { encoding: 'utf8' }).trim(), 16); }
    catch (e) { return 0; }
}

function liveUpdateDirs() {
    const dirs = [], users = pathModule.join(MT5_PREFIX_DIR, 'drive_c', 'users');
    try {
        fs.readdirSync(users).forEach(u => {
            const term = pathModule.join(users, u, 'AppData', 'Roaming', 'MetaQuotes', 'Terminal');
            try {
                fs.readdirSync(term).forEach(id => {
                    const lu = pathModule.join(term, id, 'liveupdate');
                    if (fs.existsSync(lu)) dirs.push(lu);
                });
            } catch (e) { }
        });
    } catch (e) { }
    return dirs;
}

function checkUpdateFrozen() {
    const targets = liveUpdateDirs();
    if (!targets.length) return null;
    return targets.every(d => (bsdFlags(d) & 0x2) !== 0);
}

function resolveDistDir(srcPath) {
    const parts = srcPath.split(pathModule.sep), idx = parts.lastIndexOf('MQL5');
    if (idx >= 0) {
        const root = pathModule.join(pathModule.dirname(vscode.workspace.getConfiguration('mql_tools').Metaeditor.Metaeditor5Dir), 'MQL5');
        if (fs.existsSync(root)) return pathModule.join(root, parts.slice(idx + 1, -1).join(pathModule.sep));
    }
    return pathModule.join(EXPERTS_COPY_DIR, pathModule.basename(pathModule.dirname(srcPath)));
}

try {
    var lg = require(`../landes.${language}.json`);
}
catch (error) {
    lg = require('../landes.json');
}


function Compile(rt) {
    FixFormatting();
    vscode.commands.executeCommand('workbench.action.files.saveAll');
    const NameFileMQL = rt != 0 ? FindParentFile() : '',
        path = NameFileMQL != undefined ? (fs.existsSync(NameFileMQL) ? NameFileMQL : vscode.window.activeTextEditor.document.fileName) : vscode.window.activeTextEditor.document.fileName,
        config = vscode.workspace.getConfiguration('mql_tools'),
        fileName = pathModule.basename(path),
        extension = pathModule.extname(path),
        PathScript = pathModule.join(__dirname, '../', 'files', 'MQL Tools_Compiler.exe'),
        logDir = config.LogFile.NameLog, Timemini = config.Script.Timetomini,
        mme = config.Script.MiniME, cme = config.Script.CloseME,
        wn = vscode.workspace.name.includes('MQL4'), startT = new Date(),
        time = `${tf(startT, 'h')}:${tf(startT, 'm')}:${tf(startT, 's')}`;

    let logFile, command, MetaDir, incDir, CommM, CommI, teq, includefile, log, darwinEnv = null, mt5Args = null;

    if (extension === '.mq4' || extension === '.mqh' && wn && rt === 0) {
        MetaDir = config.Metaeditor.Metaeditor4Dir;
        incDir = config.Metaeditor.Include4Dir;
        CommM = lg['path_editor4'];
        CommI = lg['path_include_4'];
    } else if (extension === '.mq5' || extension === '.mqh' && !wn && rt === 0) {
        MetaDir = config.Metaeditor.Metaeditor5Dir;
        incDir = config.Metaeditor.Include5Dir;
        CommM = lg['path_editor5'];
        CommI = lg['path_include_5'];
    } else if (extension === '.mqh' && rt !== 0) {
        return vscode.window.showWarningMessage(lg['mqh']);
    } else {
        return undefined;
    }
    console.log('MetaDir:', MetaDir);

    vscode.window.withProgress(
        {
            location: vscode.ProgressLocation.Window,
            title: `MQL Tools: ${rt === 0 ? lg['checking'] : lg['compiling']}`,
        },
        () => {
            return new Promise((resolve) => {

                switch (rt) {
                    case 0: teq = lg['checking'];
                        break;
                    case 1: teq = lg['compiling'];
                        break;
                    case 2: teq = lg['comp_usi_script'];
                        break;
                }

                outputChannel.clear();
                outputChannel.show(true);
                outputChannel.appendLine(`[Starting] [${time}] ${teq} >>> ${fileName} <<<`);

                const Nm = pathModule.basename(MetaDir), Pm = pathModule.dirname(MetaDir);

                const NmLow = Nm.toLowerCase();

                if (!(fs.existsSync(Pm) && (NmLow === 'metaeditor.exe' || NmLow === 'metaeditor64.exe'))) {
                    return resolve(), outputChannel.appendLine(`[Error]  '${CommM}' [ ${MetaDir} ]`);
                }

                if (incDir.length) {
                    if (!fs.existsSync(incDir)) {
                        return resolve(), outputChannel.appendLine(`[Error]  ${CommI} [ ${incDir} ]`);
                    } else {
                        includefile = ` /include:"${incDir}"`;
                        Cpp_prop(incDir);
                    }
                } else {
                    includefile = '';
                }

                if (logDir.length) {
                    if (pathModule.extname(logDir) === '.log') {
                        logFile = path.replace(fileName, logDir);
                    } else {
                        logFile = path.replace(fileName, logDir + '.log');
                    }
                } else {
                    logFile = path.replace(fileName, fileName.match(/.+(?=\.)/) + '.log');
                }

                if (os === 'linux' || os === 'darwin'){
                    let DirAbsPath, CompRelPath, FileRelPath, IncRelPath, LogRelPath;
                    DirAbsPath = pathModule.dirname(MetaDir);
                    CompRelPath = pathModule.relative(DirAbsPath, MetaDir);
                    FileRelPath = pathModule.relative(DirAbsPath, path);
                    IncRelPath = pathModule.relative(DirAbsPath, incDir);
                    LogRelPath = pathModule.relative(DirAbsPath, logFile);
                    // 确保日志文件目录存在
                    const logDir = pathModule.dirname(logFile);
                    if (!fs.existsSync(logDir)) {
                        console.log('00');
                        fs.mkdirSync(logDir, { recursive: true });
                    }
                    if (os === 'darwin') {
                        // 确保日志文件目录存在
                        const logDirMac = pathModule.dirname(logFile);
                        if (!fs.existsSync(logDirMac)) {
                            fs.mkdirSync(logDirMac, { recursive: true });
                        }

                        darwinEnv = MetaDir.startsWith(MT5_PREFIX_DIR + pathModule.sep) ? resolveMt5Env() : null;

                        if (darwinEnv) {
                            // MT5 官方 macOS 版（内置 Wine）
                            const installDir = pathModule.dirname(MetaDir),
                                shortRoot = ensureNoSpaceLink(installDir),
                                incMac = incDir.length ? incDir : pathModule.join(installDir, 'MQL5'),
                                incWin = incDir.length ? toWindowsPath(incDir) : shortRoot + '\\MQL5';

                            if (!incDir.length && fs.existsSync(incMac)) Cpp_prop(incMac);

                            command = `"${darwinEnv.wine}" "${shortRoot}\\${Nm}" /compile:"${toWindowsPath(path)}" /include:"${incWin}"${rt === 1 || (rt === 2 && cme) ? '' : ' /s'} /log:"${toWindowsPath(logFile)}"`;

                            mt5Args = [
                                `${shortRoot}\\${Nm}`,
                                `/compile:${toWindowsPath(path)}`,
                                `/include:${incWin}`,
                                `/log:${toWindowsPath(logFile)}`
                            ];
                            if (!(rt === 1 || (rt === 2 && cme))) mt5Args.push('/s');

                            outputChannel.appendLine(`[Info] MT5 wine: ${darwinEnv.wine}`);
                            outputChannel.appendLine(`[Info] MT5 install: ${shortRoot} -> ${installDir}`);

                            const frozen = checkUpdateFrozen();
                            if (frozen === false) {
                                outputChannel.appendLine(`[Warning] MT5 LiveUpdate 未冻结，自动更新到新版可能触发 "A debugger has been found running in your system" 弹窗，建议执行 chflags uchg 冻结`);
                            }
                        } else {
                            // 对于macOS，使用CrossOver的wine命令
                            // 将macOS路径转换为Windows格式
                            let winMetaDir = MetaDir.replace('/Users/mac/Library/Application Support/CrossOver/Bottles/win10_64/drive_c/', 'C:\\');
                            winMetaDir = winMetaDir.replace(/\//g, '\\');

                            let winPath = path.replace('/Users/mac/Library/Application Support/CrossOver/Bottles/win10_64/drive_c/', 'C:\\');
                            winPath = winPath.replace(/\//g, '\\');

                            let winLogFile = logFile.replace('/Users/mac/Library/Application Support/CrossOver/Bottles/win10_64/drive_c/', 'C:\\');
                            winLogFile = winLogFile.replace(/\//g, '\\');

                            // 使用Windows格式的路径
                            command = `/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine --bottle win10_64 --cx-app "${winMetaDir}" /compile:"${winPath}"${includefile}${rt === 1 || (rt === 2 && cme) ? '' : ' /s'} /log:"${winLogFile}"`;
                        }

                    } else {
                        // 对于Linux，使用普通wine命令
                        command = `cd "${DirAbsPath}" && wine "${CompRelPath}" /compile:"${FileRelPath}" /include:"${IncRelPath}"${rt === 1 || (rt === 2 && cme) ? "" : " /s"} /log:"${LogRelPath}"`;
                    }

                } else {command = `"${MetaDir}" /compile:"${path}"${includefile}${rt === 1 || (rt === 2 && cme) ? '' : ' /s'} /log:"${logFile}"`;}
 
                try { fs.existsSync(logFile) && fs.unlinkSync(logFile); } catch (e) { }

                const execOpts = darwinEnv ? { env: Object.assign({}, process.env, { WINEPREFIX: darwinEnv.prefix, WINEDEBUG: '-all', WINEDLLOVERRIDES: 'mscoree=d;mshtml=d' }), timeout: 120000, maxBuffer: 20 * 1024 * 1024 } : {};

                let finished = false, pollTimer = null;

                const onDone = (err, stdout, stderror) => {

                    if (finished) return;
                    finished = true;
                    pollTimer && clearInterval(pollTimer);

                    if (stderror && os !== 'linux' && os !== 'darwin') {
                        return resolve(), outputChannel.appendLine(`[Error]  ${lg['editor64']} ${CommM} [${MetaDir}] \n[Warning] ${lg['editor64to']} [${Pm}\\${(Nm === 'metaeditor.exe' ? 'metaeditor64.exe' : 'metaeditor.exe')}]`);
                    } 
                    try {
                        if (fs.existsSync(logFile)) { 
                            var data = fs.readFileSync(logFile, 'ucs-2');
                        } else { 
                            return vscode.window.showErrorMessage(`${lg['err_read_log']} ${logFile}`), resolve();
                        }
                    } catch (err) { 
                        return vscode.window.showErrorMessage(`${lg['err_read_log']} ${err}`), resolve();
                    } 
                    config.LogFile.DeleteLog && fs.existsSync(logFile) && fs.unlink(logFile, (err) => {
                            err && vscode.window.showErrorMessage(`${lg['err_remove_log']}`);
                        });

                    switch (rt) {
                        case 0: log = replaceLog(data, false); outputChannel.appendLine(String(log.text)); resolve(); break;
                        case 1: log = replaceLog(data, true); outputChannel.appendLine(String(log.text)); resolve(); break;
                        case 2: log = cme ? replaceLog(data, true) : replaceLog(data, false); break;
                    }
                    if (os === 'darwin' && rt !== 0 && log && !log.error && (extension === '.mq4' || extension === '.mq5')) {
                        const outExt = extension === '.mq5' ? '.ex5' : '.ex4',
                            outName = pathModule.basename(path, extension) + outExt,
                            outFile = pathModule.join(pathModule.dirname(path), outName),
                            subDir = resolveDistDir(path);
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

                    const end = new Date;

                    if (rt === 2 && !log.error) {
                        let TimeClose = (Math.ceil((end - startT) * 0.01) * 100);
                        command = `"${PathScript}" "${MetaDir}" "${path}" ${mme ? 1 : 0} ${Timemini} ${cme ? 1 : 0} ${TimeClose} ${Nm}`;

                        try {
                            childProcess.execSync(command);
                        }
                        catch (error) {
                            return outputChannel.appendLine(`[Error]  ${lg['err_start_script']}`), resolve();
                        }
                        outputChannel.appendLine(String(cme ? log.text : log.text + lg['info_log_compile'])); resolve();
                    } else if (rt === 2 && log.error) {
                        outputChannel.appendLine(log.text);
                        resolve();
                    }
                };

                if (mt5Args) {
                    ensureWineServer(darwinEnv.wine, darwinEnv.prefix);
                    childProcess.execFile(darwinEnv.wine, mt5Args, execOpts, onDone);
                } else {
                    childProcess.exec(command, execOpts, onDone);
                }

                pollTimer = setInterval(() => {
                    if (finished) return clearInterval(pollTimer);
                    try {
                        if (fs.existsSync(logFile) && /Result:/i.test(fs.readFileSync(logFile, 'ucs-2'))) onDone(null, '', '');
                    } catch (e) { }
                }, 100);
            });
        }
    );
}

function replaceLog(str, f) {
    let text = f ? '' : '\n\n', obj_hover = {}, ye;
    str.replace(/\u{FEFF}/gu, '').split('\n').forEach(item => {
        if (item.includes(f ? ': information: compiling' : ': information: checking')) {
            let regEx = new RegExp(`(?<=${f ? 'compiling' : 'checking'}.).+'`, 'gi'),
                m = item.match(regEx);
            if (!m) return;
            let name = String(m).replace(/[\r\n]+/g, '').replace(/^'+|'+$/g, ''),
                link = url.pathToFileURL(String(item.match(/[a-z]:\\.+(?= :)/gi))).href;
            Object.assign(obj_hover, { [name]: { ['link']: link } });
            text += name + '\n';
        }
        else if (item.includes(': information: including')) {
            let m = item.match(/(?<=information: including ).+/gi);
            if (!m) return;
            let name_icl = String(m).replace(/[\r\n]+/g, '').trim(),
                link_icl = url.pathToFileURL(String(item.match(/[a-z]:\\.+(?= :)/gi))).href;
            Object.assign(obj_hover, { [name_icl]: { ['link']: link_icl } });
        }
        else if (item.includes('information: generating code') || item.includes('information: code generated')) return;
        else if (item.includes('information: info')) {
            let name_info = String(item.match(/(?<=information: ).+/gi)),
                link_info = url.pathToFileURL(String(item.match(/[a-z]:\\.+(?= :)/gi))).href;
            Object.assign(obj_hover, { [name_info]: { ['link']: link_info } });
            text += name_info + '\n';
        }
        else if (item.includes(f ? 'Result:' : ': information: result')) {
            let Err = item.match(/(?!0)\d+.error/), War = item.match(/(?!0)\d+.warning/);

            if (Err != null) {
                text += f ? '[Error] ' + item : '[Error] Result: ' + item.match(/\d+.error.+/);
                ye = true;
            } else if (War != null) {
                text += f ? '[Warning] ' + item : '[Warning] Result: ' + item.match(/\d+.error.+/);
                ye = false;
            } else {
                text += f ? '[Done] ' + item : '[Done] Result: ' + item.match(/\d+.error.+/);
                ye = false;
            }
        }
        else {
            let re = /([a-zA-Z]:\\.+(?= :)|^\(\d+,\d+\))(?:.: )(.+)/,
                link_res = item.replace(re, '$1').replace(/[\r\n]+/g, ''),
                name_res = item.replace(re, '$2').replace(/[\r\n]+/g, ''),
                gh = name_res.match(/(?<=error |warning )\d+/);

            name_res = name_res.replace(gh, '');

            if (link_res.match(/[a-z]:\\.+/gi) && name_res != '') {
                Object.assign(obj_hover, { [name_res + ' ' + String(link_res.match(/\((?:\d+\,\d+)\)$/gm))]: { ['link']: String(url.pathToFileURL(link_res).href.replace(/\((?=(\d+,\d+).$)/gm, '#').replace(/\)$/gm, '')), ['number']: String(gh) } });
                text += name_res + ' ' + link_res.match(/(.)(?:\d+,\d+).$/gm) + '\n';
            }
            else {
                if (gh) {
                    Object.assign(obj_hover, { [name_res]: { ['link']: '', ['number']: gh } });
                    text += name_res + '\n';
                }
                else
                    text += name_res + '\n';
            }
        }
    });

    exports.obj_hover = obj_hover;
    return {
        text: text,
        error: ye
    };

}

function FindParentFile() {
    const { document } = vscode.window.activeTextEditor;
    const extension = pathModule.extname(document.fileName);
    if (extension === '.mqh') {
        const workspacepath = vscode.workspace.workspaceFolders[0].uri.fsPath;

        let NameFileMQL, match, regEx = new RegExp('(\\/\\/###<).+(mq[4|5]>)', 'ig');

        while (match = regEx.exec(document.lineAt(0).text))
            NameFileMQL = match[0];        

        if (NameFileMQL != undefined)
            NameFileMQL = pathModule.join(workspacepath, String(NameFileMQL.match(/(?<=<).+(?=>)/)));
        
        return NameFileMQL;
    } else {
        return undefined;
    }
}

function tf(date, t, d) {

    switch (t) {
        case 'Y': d = date.getFullYear(); break;
        case 'M': d = date.getMonth() + 1; break;
        case 'D': d = date.getDate(); break;
        case 'h': d = date.getHours(); break;
        case 'm': d = date.getMinutes(); break;
        case 's': d = date.getSeconds(); break;
    }

    return d < 10 ? '0' + d.toString() : d.toString();
}

function FixFormatting() {
    const { document, edit } = vscode.window.activeTextEditor, array = [],
        data = {
            reg: [
                "\\bC '\\d{1,3},\\d{1,3},\\d{1,3}'",
                "\\bC '0x[A-Fa-f0-9]{2},0x[A-Fa-f0-9]{2},0x[A-Fa-f0-9]{2}'",
                "\\bD '(?:(?:\\d{2}|\\d{4})\\.\\d{2}\\.(?:\\d{2}|\\d{4})|(?:\\d{2}|\\d{4})\\.\\d{2}\\.(?:\\d{2}|\\d{4})\\s{1,}[\\d:]+)'"
            ],
            searchValue: [
                "C ",
                "C ",
                "D "
            ],
            replaceValue: [
                "C",
                "C",
                "D"
            ]
        };

    Array.from(document.getText().matchAll(new RegExp(CollectRegEx(data.reg), 'g'))).map(match => {        
        for (const i in data.reg) {
            if (match[0].match(new RegExp(data.reg[i], 'g'))) {
                let range = new vscode.Range(document.positionAt(match.index), document.positionAt(match.index + match[0].length))
                array.push({ range, to: document.getText(range).replace(data.searchValue[i], data.replaceValue[i]) })
            }
        }
    });

    array.length && edit(edit => array.forEach(({ range, to }) => edit.replace(range, to)));
}

function CollectRegEx(dt, string = "") {
    for (const i in dt) {
        string += dt[i] + '|';
    }
    return string.slice(0, -1);
}

function activate(context) {

    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.checkFile', () => Compile(0)));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.compileFile', () => Compile(1)));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.compileScript', () => Compile(2)));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.help', () => Help(true)));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.configurations', () => CreateProperties()));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.Addicon', () => IconsInstallation()));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.Showfiles', () => ShowFiles('**/*.ex4', '**/*.ex5')));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.InsMQL', () => InsertMQL()));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.InsMQH', () => InsertMQH()));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.InsNameMQL', (uri) => InsertNameFileMQL(uri)));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.InsNameMQH', (uri) => InsertNameFileMQH(uri)));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.InsResource', () => InsertResource()));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.InsImport', () => InsertImport()));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.InsTime', () => InsertTime()));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.InsIcon', () => InsertIcon()));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.openInME', (uri) => OpenFileInMetaEditor(uri)));
    context.subscriptions.push(vscode.commands.registerCommand('mql_tools.commentary', () => CreateComment()));
    context.subscriptions.push(vscode.languages.registerHoverProvider('mql-output', Hover_log()));
    context.subscriptions.push(vscode.languages.registerDefinitionProvider('mql-output', DefinitionProvider()));
    context.subscriptions.push(vscode.languages.registerHoverProvider({ pattern: '**/*.{mq4,mq5,mqh}' }, Hover_MQL()));
    context.subscriptions.push(vscode.languages.registerColorProvider({ pattern: '**/*.{mq4,mq5,mqh}' }, ColorProvider()));
    context.subscriptions.push(vscode.languages.registerCompletionItemProvider({ pattern: '**/*.{mq4,mq5,mqh}' }, ItemProvider()));
    sleep(1000).then(() => { context.subscriptions.push(vscode.languages.registerSignatureHelpProvider({ pattern: '**/*.{mq4,mq5,mqh}' }, HelpProvider(), '(', ',')); });

    if (os === 'darwin') {
        setTimeout(() => {
            try {
                const env = resolveMt5Env();
                if (env) ensureWineServer(env.wine, env.prefix);
            } catch (e) { }
        }, 5000);
    }

}

function deactivate() {
}


module.exports = {
    activate,
    deactivate,
    Compile,
    lg,
    tf,
    MT5_PREFIX_DIR,
    resolveMt5Env,
    toWindowsPath,
    ensureNoSpaceLink
}