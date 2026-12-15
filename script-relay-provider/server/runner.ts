import { spawn } from 'node:child_process';
import { mkdtemp, readFile, writeFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, isAbsolute } from 'node:path';

export interface LocalConfig {
  powershell: string;
  scriptPath: string;
  relayConfigPath: string;
  destinationThreadId: string;
  mode: 'Preview' | 'Send';
  allowSend: boolean;
  timeoutMs: number;
  maxMessageCharacters?: number;
  maxPayloadCharacters?: number;
}
export const DEFAULT_MESSAGE_LIMIT = 1500; // exclusive, as with the original 500 policy
export interface RunResult { exitCode: number | null; stdout: string; stderr: string; result?: Record<string, unknown>; error?: string }
export type Runner = (text: string, signal: AbortSignal, env: Readonly<Record<string,string>>) => Promise<RunResult>;

export async function readConfig(path: string): Promise<LocalConfig> {
  const c = JSON.parse(await readFile(path, 'utf8')) as LocalConfig;
  for (const key of ['powershell','scriptPath','relayConfigPath'] as const) {
    if (typeof c[key] !== 'string' || !isAbsolute(c[key])) throw new Error(`${key} must be an absolute path`);
  }
  if (!/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(c.destinationThreadId)) throw new Error('Invalid destination UUID');
  if (!['Preview','Send'].includes(c.mode)) throw new Error('Only Preview or Send modes are allowed');
  if (c.mode === 'Send' && c.allowSend !== true) throw new Error('Provider Send is not approved');
  if (!Number.isInteger(c.timeoutMs) || c.timeoutMs < 1000 || c.timeoutMs > 120000) throw new Error('Invalid timeoutMs');
  if (c.maxMessageCharacters === undefined) c.maxMessageCharacters = DEFAULT_MESSAGE_LIMIT;
  if (!Number.isSafeInteger(c.maxMessageCharacters) || c.maxMessageCharacters < 1) throw new Error('Invalid maxMessageCharacters');
  c.maxPayloadCharacters ??= 500;
  if (!Number.isSafeInteger(c.maxPayloadCharacters) || c.maxPayloadCharacters < 1) throw new Error('Invalid maxPayloadCharacters');
  return c;
}

export function createRunner(configPath: string, snapshot?: LocalConfig): Runner {
  // One immutable configuration snapshot per runner. A provider reload creates a new runner.
  let loaded: Promise<LocalConfig> | undefined = snapshot ? Promise.resolve({...snapshot}) : undefined;
  return async (text, signal, env) => {
    const config = await (loaded ??= readConfig(configPath));
    signal.throwIfAborted();
    const dir = await mkdtemp(join(tmpdir(), 'paseo-script-relay-'));
    try {
      const inputPath = join(dir, 'message.txt');
      await writeFile(inputPath, text, 'utf8');
      // All message content travels in a file, never in executable command text.
      // Constant bootstrap only: none of this code is assembled from message/config text.
      // Explicit UTF-8 avoids Windows console-codepage corruption of JSON stdout.
      const bootstrap = '[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false); $OutputEncoding = [Console]::OutputEncoding; & $env:PASEO_RELAY_SCRIPT -ConfigPath $env:PASEO_RELAY_CONFIG -DestinationThreadId $env:PASEO_RELAY_DESTINATION -InputPath $env:PASEO_RELAY_INPUT -Mode $env:PASEO_RELAY_MODE -PayloadLimitExclusive $env:PASEO_RELAY_PAYLOAD_LIMIT -MessageLimitExclusive $env:PASEO_RELAY_MESSAGE_LIMIT; $relaySucceeded=$?; if ($null -ne $LASTEXITCODE) { exit $LASTEXITCODE }; if (-not $relaySucceeded) { exit 1 }';
      const args = ['-NoLogo','-NoProfile','-NonInteractive','-EncodedCommand',Buffer.from(bootstrap,'utf16le').toString('base64')];
      return await new Promise<RunResult>((resolve, reject) => {
        const child = spawn(config.powershell, args, { shell: false, windowsHide: true, env: {
          ...env, PASEO_RELAY_SCRIPT:config.scriptPath, PASEO_RELAY_CONFIG:config.relayConfigPath,
          PASEO_RELAY_PAYLOAD_LIMIT:String(config.maxPayloadCharacters ?? 500), PASEO_RELAY_MESSAGE_LIMIT:String(config.maxMessageCharacters ?? 1500),
          PASEO_RELAY_DESTINATION:config.destinationThreadId, PASEO_RELAY_INPUT:inputPath, PASEO_RELAY_MODE:config.mode,
        }, stdio: ['ignore','pipe','pipe'] });
        let stdout = '', stderr = '', stopped: string | undefined;
        const stop = (reason: string) => {
          if (stopped) return;
          stopped = reason;
          if (process.platform === 'win32' && child.pid) {
            const killer = spawn(join(process.env.SystemRoot ?? 'C:\\Windows','System32','taskkill.exe'), ['/pid',String(child.pid),'/T','/F'], { shell:false, windowsHide:true, stdio:'ignore' });
            killer.on('error', () => child.kill());
          } else child.kill('SIGKILL');
        };
        const onAbort = () => stop('canceled');
        signal.addEventListener('abort', onAbort, { once:true });
        if (signal.aborted) onAbort();
        const timer = setTimeout(() => stop('Script timeout; reconcile queue before retry'), config.timeoutMs);
        child.stdout.setEncoding('utf8'); child.stderr.setEncoding('utf8');
        child.stdout.on('data', (s: string) => { stdout += s; if (stdout.length > 2_000_000) stop('Output limit exceeded'); });
        child.stderr.on('data', (s: string) => { stderr += s; if (stderr.length > 2_000_000) stop('Output limit exceeded'); });
        const cleanup = () => { clearTimeout(timer); signal.removeEventListener('abort', onAbort); };
        child.once('error', (e) => { cleanup(); reject(e); });
        child.once('close', (exitCode) => {
          cleanup();
          let result: Record<string,unknown> | undefined;
          try { result = JSON.parse(stdout); } catch { /* Retain raw output for diagnosis. */ }
          resolve({ exitCode, stdout, stderr, result, ...(stopped ? {error:stopped} : {}) });
        });
      });
    } finally { await rm(dir, {recursive:true, force:true}); }
  };
}
