const vscode = require('vscode');
const fs = require('fs');
const path = require('path');

const DIR = 'C:\\Temp\\zz_test';
const FILE = path.join(DIR, 'zz_test.mq5');
const OUT = 'C:\\Temp\\probe.json';

const res = { ts: new Date().toISOString(), steps: [] };

function dump(o) {
    try { fs.writeFileSync(OUT, JSON.stringify(o, null, 2)); } catch (e) { }
}

exports.activate = function () {
    setTimeout(async () => {
        try {
            if (!fs.existsSync(DIR)) fs.mkdirSync(DIR, { recursive: true });
            fs.writeFileSync(FILE, [
                '#property copyright "probe"',
                '#property version   "1.00"',
                '#property strict',
                'int OnInit() { return(INIT_SUCCEEDED); }',
                'void OnDeinit(const int reason) {}',
                'void OnTick() {}',
                ''
            ].join('\r\n'), 'utf8');
            res.steps.push({ step: 'writeTestFile', ok: fs.existsSync(FILE) });

            const doc = await vscode.workspace.openTextDocument(FILE);
            await vscode.window.showTextDocument(doc, { preview: false });
            res.steps.push({ step: 'openEditor', ok: true, file: FILE, languageId: doc.languageId });

            await new Promise(r => setTimeout(r, 3000));
            const cmdsNatural = await vscode.commands.getCommands(true);
            res.hasCompileFileNatural = cmdsNatural.indexOf('mql_tools.compileFile') >= 0;

            const ext = vscode.extensions.getExtension('l-i-v.mql-tools');
            res.extFound = !!ext;
            res.extActiveNaturally = ext ? ext.isActive : null;
            if (ext) {
                try {
                    await ext.activate();
                    res.extActivated = true;
                } catch (e) {
                    res.extActivated = false;
                    res.extActivateError = String((e && e.stack) || e);
                }
            }

            const cmds = await vscode.commands.getCommands(true);
            res.hasCompileFile = cmds.indexOf('mql_tools.compileFile') >= 0;

            const t0 = Date.now();
            try {
                await vscode.commands.executeCommand('mql_tools.compileFile');
                res.compileInvoked = true;
            } catch (e) {
                res.compileInvoked = false;
                res.compileError = String((e && e.stack) || e);
            }
            res.compileMs = Date.now() - t0;

            await new Promise(r => setTimeout(r, 4000));

            const ex5 = path.join(DIR, 'zz_test.ex5');
            const log = path.join(DIR, 'zz_test.log');
            res.ex5Exists = fs.existsSync(ex5);
            res.ex5Size = res.ex5Exists ? fs.statSync(ex5).size : 0;
            res.logExists = fs.existsSync(log);
            if (res.logExists) {
                try {
                    const buf = fs.readFileSync(log);
                    res.logRaw = buf.toString('utf16le');
                } catch (e) { res.logErr = String(e); }
            }
        } catch (e) {
            res.fatal = String((e && e.stack) || e);
        }
        dump(res);
    }, 8000);
};