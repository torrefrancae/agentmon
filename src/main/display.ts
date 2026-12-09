import { spawn } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { app } from "electron";
import { resolveHostPassword, sshProcessEnv } from "@src/main/host-env";
import {
  encodeDisplayCommand,
  isDisplayMode,
  parseProbedMode,
  type DisplayCommand,
  type DisplayMode,
} from "@src/main/display-command";
import {
  resolveHosts,
  type HostConfig,
  type HostId,
} from "@src/shared/hosts";

export type { DisplayMode } from "@src/main/display-command";

export type DisplayResult = {
  id: HostId;
  label: string;
  ok: boolean;
  mode?: DisplayMode | null;
  error?: string;
};

const TOKENS: Record<DisplayMode, string> = {
  off: "SCREEN_OFF",
  on: "SCREEN_ON",
  auto: "SCREEN_AUTO",
};

function scrub(err: unknown, secrets: string[]): string {
  let message = err instanceof Error ? err.message : String(err);
  for (const secret of secrets) {
    if (secret && message.includes(secret)) {
      message = message.split(secret).join("***");
    }
  }
  return message.slice(0, 180);
}

function sudoSecret(host: HostConfig): string {
  const direct = resolveHostPassword(host);
  if (direct) return direct;
  for (const other of resolveHosts()) {
    const pw = resolveHostPassword(other);
    if (pw) return pw;
  }
  return process.env.SUDO_PASSWORD || "";
}

function scriptText(kind: HostConfig["kind"]): string {
  const name = kind === "darwin" ? "display-darwin.sh" : "display-linux.sh";
  const file = path.resolve(__dirname, "..", "..", "src", "main", name);
  return fs.readFileSync(file, "utf8");
}

function storeFile(): string {
  return path.join(app.getPath("userData"), "display-mode.json");
}

function readStore(): Record<string, DisplayMode> {
  try {
    const parsed = JSON.parse(fs.readFileSync(storeFile(), "utf8")) as Record<
      string,
      unknown
    >;
    const out: Record<string, DisplayMode> = {};
    for (const [id, mode] of Object.entries(parsed)) {
      if (isDisplayMode(mode)) out[id] = mode;
    }
    return out;
  } catch {
    return {};
  }
}

function writeStore(id: string, mode: DisplayMode): void {
  const next = readStore();
  next[id] = mode;
  const file = storeFile();
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, `${JSON.stringify(next, null, 2)}\n`, "utf8");
}

function runChild(
  file: string,
  args: string[],
  env: NodeJS.ProcessEnv,
  stdinText: string | undefined,
): Promise<string> {
  return new Promise((resolve, reject) => {
    const child = spawn(file, args, { env, stdio: ["pipe", "pipe", "pipe"] });
    let stdout = "";
    let stderr = "";
    const timer = setTimeout(() => {
      child.kill("SIGKILL");
      reject(new Error("display command timed out"));
    }, 25000);
    child.stdout.on("data", (chunk: Buffer) => {
      stdout += chunk.toString("utf8");
    });
    child.stderr.on("data", (chunk: Buffer) => {
      stderr += chunk.toString("utf8");
    });
    child.on("error", (err) => {
      clearTimeout(timer);
      reject(err);
    });
    child.on("close", (code) => {
      clearTimeout(timer);
      if (code === 0) resolve(`${stdout}\n${stderr}`);
      else reject(new Error((stderr || stdout || `exit ${code || 1}`).slice(0, 180)));
    });
    if (stdinText != null) {
      child.stdin.write(stdinText.endsWith("\n") ? stdinText : `${stdinText}\n`);
    }
    child.stdin.end();
  });
}

async function runOnHost(
  host: HostConfig,
  command: DisplayCommand,
): Promise<string> {
  if (host.source === "local") {
    return runChild("/bin/bash", ["-lc", command.cmd], process.env, command.stdin);
  }
  if (!host.sshScript) throw new Error("missing ssh script");
  return runChild(host.sshScript, [command.cmd], sshProcessEnv(host), command.stdin);
}

function findHost(id: HostId): HostConfig | null {
  if (id === "fleet") return null;
  return resolveHosts().find((host) => host.id === id) ?? null;
}

function setCommand(host: HostConfig, mode: DisplayMode, secret: string): DisplayCommand {
  if (!secret && host.kind === "darwin" && mode === "off") {
    return {
      cmd: "pkill -x caffeinate >/dev/null 2>&1 || true; pmset displaysleepnow && { printf '%s\\n' off > /tmp/agmon-display.mode; chmod 644 /tmp/agmon-display.mode; echo SCREEN_OFF; }",
    };
  }
  const sudo = Boolean(secret) || host.kind === "darwin";
  return encodeDisplayCommand(scriptText(host.kind), mode, sudo, secret);
}

export async function getDisplayMode(id: HostId): Promise<DisplayResult> {
  const host = findHost(id);
  if (!host) {
    return { id, label: String(id), ok: false, error: "unknown host" };
  }
  const stored = readStore()[host.id] ?? null;
  try {
    const command = encodeDisplayCommand(scriptText(host.kind), "get", false);
    const out = await runOnHost(host, command);
    const probed = parseProbedMode(out);
    if (probed === "unknown") {
      return { id: host.id, label: host.label, ok: true, mode: null };
    }
    return {
      id: host.id,
      label: host.label,
      ok: true,
      mode: probed ?? stored,
    };
  } catch {
    return { id: host.id, label: host.label, ok: true, mode: stored };
  }
}

export async function setDisplayMode(
  id: HostId,
  mode: DisplayMode,
): Promise<DisplayResult> {
  if (!isDisplayMode(mode)) {
    return { id, label: String(id), ok: false, error: "unknown screen mode" };
  }
  const host = findHost(id);
  if (!host) {
    return { id, label: String(id), ok: false, error: "unknown host" };
  }
  const secret = sudoSecret(host);
  try {
    const out = await runOnHost(host, setCommand(host, mode, secret));
    if (!out.includes(TOKENS[mode])) {
      throw new Error("display command did not confirm");
    }
    writeStore(host.id, mode);
    return { id: host.id, label: host.label, ok: true, mode };
  } catch (err) {
    return {
      id: host.id,
      label: host.label,
      ok: false,
      error: scrub(err, [secret]),
    };
  }
}
