const vscode = require('vscode');
const fs = require('fs');

const OUT = 'C:\\Temp\\webprobe.json';
const result = { ts: new Date().toISOString(), messages: [], steps: [] };

function save() {
    try { fs.writeFileSync(OUT, JSON.stringify(result, null, 2)); } catch (e) { }
}

function log(step, extra) {
    result.steps.push(Object.assign({ step: step, t: Date.now() }, extra || {}));
    save();
}

exports.activate = function (context) {
    setTimeout(async () => {
        try {
            const panel = vscode.window.createWebviewPanel(
                'zzWebProbe',
                'ZZ Web Probe',
                vscode.ViewColumn.One,
                { enableScripts: true, retainContextWhenHidden: true }
            );
            log('panelCreated', { viewType: panel.viewType });

            panel.webview.onDidReceiveMessage(function (msg) {
                result.messages.push({ t: Date.now(), msg: msg });
                save();
            });

            const html = [
                '<!DOCTYPE html>',
                '<html><head><meta charset="utf-8"><style>',
                'body{background:#222;color:#0f0;font:20px monospace;padding:20px}',
                '#s{padding:10px;border:2px solid #0f0}',
                '</style></head><body>',
                '<div id="s">LOADING</div>',
                '<script>',
                'var api;try{api=acquireVsCodeApi();}catch(e){document.getElementById("s").textContent="NO_API:"+e;}',
                'document.getElementById("s").textContent="JS_RUNNING " + window.innerWidth + "x" + window.innerHeight;',
                'try{api.postMessage({type:"ready",ua:navigator.userAgent,w:window.innerWidth,h:window.innerHeight,dpr:window.devicePixelRatio});}catch(e){api.postMessage({type:"readyErr",msg:String(e)});}',
                'window.onerror=function(m,src,l,c,err){try{api.postMessage({type:"error",msg:String(m),src:String(src),line:l});}catch(e){}};',
                '</script></body></html>'
            ].join('\n');

            panel.webview.html = html;
            log('htmlSet', { htmlLen: html.length });

            setTimeout(function () {
                result.messagesSnapshotAt3s = result.messages.length;
                save();
            }, 3000);

            setTimeout(async function () {
                try {
                    await vscode.commands.executeCommand('workbench.view.extension.trae');
                    log('traeViewFocusCommand', { ok: true });
                } catch (e) {
                    log('traeViewFocusCommand', { ok: false, err: String(e) });
                }
            }, 6000);
        } catch (e) {
            result.fatal = String((e && e.stack) || e);
            save();
        }
    }, 6000);
};