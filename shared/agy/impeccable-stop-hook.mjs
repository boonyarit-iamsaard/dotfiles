import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

function emit(payload) {
  process.stdout.write(`${JSON.stringify(payload)}\n`);
}

function readJsonFile(filePath) {
  try {
    return JSON.parse(fs.readFileSync(filePath, "utf8"));
  } catch {
    return null;
  }
}

function getLauncherPath() {
  const name = process.platform === "win32" ? "impeccable.cmd" : "impeccable";
  return path.join(os.homedir(), ".agents", "skills", "impeccable", "scripts", name);
}

function runDetector(launcherPath, cwd) {
  if (process.platform === "win32") {
    return spawnSync(process.env.ComSpec || "cmd.exe", ["/d", "/c", launcherPath, "detect", "--changed"], {
      cwd,
      encoding: "utf8",
      windowsHide: true,
    });
  }
  return spawnSync(launcherPath, ["detect", "--changed"], {
    cwd,
    encoding: "utf8",
  });
}

function main() {
  const raw = fs.readFileSync(0, "utf8").trim();
  if (!raw) {
    emit({});
    return;
  }

  let input;
  try {
    input = JSON.parse(raw);
  } catch {
    emit({});
    return;
  }

  if (
    input?.terminationReason !== "NO_TOOL_CALL" ||
    input?.continuationActive === true
  ) {
    emit({});
    return;
  }

  const envDisabled = (process.env.IMPECCABLE_HOOK_DISABLED || "").toLowerCase();
  if (envDisabled === "1" || envDisabled === "true") {
    emit({});
    return;
  }

  const cwd = typeof input?.cwd === "string" && input.cwd ? input.cwd : process.cwd();
  const localConfig = readJsonFile(path.join(cwd, ".impeccable", "config.local.json"));
  const projectConfig = readJsonFile(path.join(cwd, ".impeccable", "config.json"));
  if (
    localConfig?.hook?.consent !== "accepted" ||
    projectConfig?.hook?.enabled === false
  ) {
    emit({});
    return;
  }

  const launcherPath = getLauncherPath();
  if (!fs.existsSync(launcherPath)) {
    emit({});
    return;
  }

  const result = runDetector(launcherPath, cwd);
  if (result.status === 2) {
    const details = (result.stderr || result.stdout || "").trim();
    const reason = details
      ? `Impeccable design detector reported findings:\n${details}`
      : "Impeccable design detector reported findings.";
    emit({ decision: "continue", reason });
    return;
  }

  emit({});
}

try {
  main();
} catch {
  emit({});
}
