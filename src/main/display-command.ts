export type DisplayMode = "off" | "on" | "auto";

export type DisplayArg = DisplayMode | "get";

export type DisplayCommand = {
  cmd: string;
  stdin?: string;
};

export function isDisplayMode(value: unknown): value is DisplayMode {
  return value === "off" || value === "on" || value === "auto";
}

export function parseProbedMode(text: string): DisplayMode | "unknown" | null {
  if (text.includes("MODE_AUTO")) return "auto";
  if (text.includes("MODE_OFF")) return "off";
  if (text.includes("MODE_ON")) return "on";
  if (text.includes("MODE_UNKNOWN")) return "unknown";
  return null;
}

export function encodeDisplayCommand(
  script: string,
  arg: DisplayArg,
  sudo: boolean,
  secret = "",
): DisplayCommand {
  if (arg !== "off" && arg !== "on" && arg !== "auto" && arg !== "get") {
    throw new Error("bad display arg");
  }
  const b64 = Buffer.from(script, "utf8").toString("base64");
  const inner = `bash -c "$(printf '%s' '${b64}' | openssl base64 -d -A)" bash ${arg}`;
  if (!sudo) return { cmd: inner };
  if (secret) return { cmd: `sudo -S -p '' ${inner}`, stdin: secret };
  return { cmd: `sudo -n ${inner}` };
}
