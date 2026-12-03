const fs = require('fs');
const path = require('path');
const cp = require('child_process');

console.log("=== M5 Ultimate Reversible Switch ===");

const userHome = process.env.REAL_HOME || process.env.HOME || '/Users/fox';
const m5EnginesBuild = path.join(__dirname, 'build');
const isRevert = process.argv.includes('--revert');

const backendRoots = [
    path.join(userHome, '.lmstudio/extensions/backends'),
    path.join(userHome, '.cache/lm-studio/extensions/backends')
];

function isMachOBinary(filePath) {
    if (!fs.existsSync(filePath)) return false;
    try {
        const stat = fs.lstatSync(filePath);
        if (!stat.isFile()) return false;
        const fd = fs.openSync(filePath, 'r');
        const buf = Buffer.alloc(4);
        fs.readSync(fd, buf, 0, 4, 0);
        fs.closeSync(fd);
        // Mach-O 64-bit arm64 magic: 0xfeedfacf (little endian: cf fa ed fe)
        return buf[0] === 0xcf && buf[1] === 0xfa && buf[2] === 0xed && buf[3] === 0xfe;
    } catch (e) {
        return false;
    }
}

function removeOldAppHooks() {
    const APP_PATH = '/Applications/LM Studio.app';
    const MAIN_JS = path.join(APP_PATH, 'Contents/Resources/app/.webpack/main/index.js');
    const WORKER_JS = path.join(APP_PATH, 'Contents/Resources/app/.webpack/lib/llmworker.js');

    [MAIN_JS, WORKER_JS].forEach(filePath => {
        if (!fs.existsSync(filePath)) return;
        try {
            let content = fs.readFileSync(filePath, 'utf8');
            if (content.includes('M5_HOOK_ACTIVE')) {
                const regex = /\/\/ --- M5 ULTIMATE HOOK START ---[\s\S]*?\/\/ --- M5 ULTIMATE HOOK END ---\s*/;
                content = content.replace(regex, '');
                const tmpPath = '/tmp/m5_tmp_' + path.basename(filePath);
                fs.writeFileSync(tmpPath, content, 'utf8');
                cp.execSync(`rm -f "${filePath}"`);
                cp.execSync(`cp "${tmpPath}" "${filePath}"`);
                cp.execSync(`rm -f "${tmpPath}"`);
                console.log(`[+] Cleaned up legacy app hook from ${path.basename(filePath)}`);
            }
        } catch(e) {}
    });
}

function cleanupLegacyArtifacts(dir) {
    const legacyFiles = [
        path.join(dir, 'llama-server.patched'),
        path.join(dir, 'llama-server_ents.xml'),
        path.join(dir, 'libmetal_interceptor.dylib'),
        path.join(dir, 'insert_dylib')
    ];
    for (const f of legacyFiles) {
        if (fs.existsSync(f)) {
            try { fs.unlinkSync(f); } catch (e) {}
        }
    }
}

function getWrapperScript(origBinName) {
    return `#!/bin/bash
# ==============================================================================
# M5 Ultimate ANE+GPU Hybrid Switch Wrapper
# Automatically managed by M5 Ultimate - Safe & 100% Reversible
# ==============================================================================
DIR="$(cd "$(dirname "$0")" && pwd)"
export GGML_BACKEND_PATH="${m5EnginesBuild}:$GGML_BACKEND_PATH"
export M5_ANE_ENABLE=1
exec "$DIR/${origBinName}" "$@"
`;
}

function processLlamaServer(llamaServerPath) {
    const dir = path.dirname(llamaServerPath);
    const origBin = path.join(dir, 'llama-server.orig');

    cleanupLegacyArtifacts(dir);

    if (isRevert) {
        // --- REVERT MODE: Restore 100% Stock Binary ---
        if (fs.existsSync(origBin)) {
            if (fs.existsSync(llamaServerPath)) {
                try { fs.unlinkSync(llamaServerPath); } catch (e) {}
            }
            fs.renameSync(origBin, llamaServerPath);
            fs.chmodSync(llamaServerPath, 0o755);
            console.log(`[+] Reverted to stock binary: ${llamaServerPath}`);
        } else if (fs.existsSync(llamaServerPath) && isMachOBinary(llamaServerPath)) {
            console.log(`[i] Already 100% stock binary: ${llamaServerPath}`);
        } else {
            console.warn(`[!] Warning: ${llamaServerPath} state is unknown (no .orig).`);
        }
    } else {
        // --- INJECT MODE: Safe wrapper pointing to GGML_BACKEND_PATH ---
        if (fs.existsSync(llamaServerPath)) {
            if (isMachOBinary(llamaServerPath)) {
                if (fs.existsSync(origBin)) {
                    try { fs.unlinkSync(origBin); } catch (e) {}
                }
                fs.renameSync(llamaServerPath, origBin);
                console.log(`[+] Preserved stock binary as: ${origBin}`);
            }
        }

        if (!fs.existsSync(origBin)) {
            console.error(`[-] Cannot find original binary to wrap at ${llamaServerPath}`);
            return;
        }

        const wrapper = getWrapperScript('llama-server.orig');
        fs.writeFileSync(llamaServerPath, wrapper, { mode: 0o755 });
        fs.chmodSync(llamaServerPath, 0o755);
        console.log(`[+] Installed clean M5 ANE wrapper: ${llamaServerPath}`);
    }
}

removeOldAppHooks();

// Process all discovered llama.cpp backend directories
let processedCount = 0;
for (const bRoot of backendRoots) {
    if (!fs.existsSync(bRoot)) continue;
    try {
        const subdirs = fs.readdirSync(bRoot);
        for (const d of subdirs) {
            if (!d.startsWith('llama.cpp-')) continue;
            const lsPath = path.join(bRoot, d, 'llama-server');
            const origPath = path.join(bRoot, d, 'llama-server.orig');
            if (fs.existsSync(lsPath) || fs.existsSync(origPath)) {
                processLlamaServer(lsPath);
                processedCount++;
            }
        }
    } catch (e) {
        console.error(`[-] Error reading ${bRoot}: ${e.message}`);
    }
}

console.log(`[*] Processed ${processedCount} llama-server backend(s).`);
console.log(isRevert ? "=== Revert Complete: LM Studio 100% Stock ===" : "=== Injection Complete: M5 ANE+GPU Active ===");
