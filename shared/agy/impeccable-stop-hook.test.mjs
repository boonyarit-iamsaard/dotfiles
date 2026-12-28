import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const HOOK_PATH = fileURLToPath(
  new URL("./impeccable-stop-hook.mjs", import.meta.url),
);

function createFixture({
  consent = null,
  enabled = null,
  stubBehavior = { exitCode: 0, stdout: "", stderr: "" },
  includeLauncher = true,
} = {}) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "impeccable-hook-test-"));
  const homeDir = path.join(root, "home");
  const cwdDir = path.join(root, "project");
  const markerPath = path.join(root, "invoked.marker");

  fs.mkdirSync(homeDir, { recursive: true });
  fs.mkdirSync(cwdDir, { recursive: true });

  if (consent !== null || enabled !== null) {
    const impeccableDir = path.join(cwdDir, ".impeccable");
    fs.mkdirSync(impeccableDir, { recursive: true });
    if (consent !== null) {
      fs.writeFileSync(
        path.join(impeccableDir, "config.local.json"),
        JSON.stringify({ hook: { consent } }),
      );
    }
    if (enabled !== null) {
      fs.writeFileSync(
        path.join(impeccableDir, "config.json"),
        JSON.stringify({ hook: { enabled } }),
      );
    }
  }

  if (includeLauncher) {
    const scriptsDir = path.join(
      homeDir,
      ".agents",
      "skills",
      "impeccable",
      "scripts",
    );
    fs.mkdirSync(scriptsDir, { recursive: true });

    const stubJsPath = path.join(scriptsDir, "stub.mjs");
    fs.writeFileSync(
      stubJsPath,
      [
        'import fs from "node:fs";',
        `fs.writeFileSync(${JSON.stringify(markerPath)}, process.argv.slice(2).join(" "));`,
        `if (${JSON.stringify(stubBehavior.stdout)}) process.stdout.write(${JSON.stringify(stubBehavior.stdout)});`,
        `if (${JSON.stringify(stubBehavior.stderr)}) process.stderr.write(${JSON.stringify(stubBehavior.stderr)});`,
        `process.exit(${Number(stubBehavior.exitCode)});`,
      ].join("\n"),
    );

    if (process.platform === "win32") {
      fs.writeFileSync(
        path.join(scriptsDir, "impeccable.cmd"),
        `@echo off\r\n"${process.execPath}" "${stubJsPath}" %*\r\n`,
      );
    } else {
      const shPath = path.join(scriptsDir, "impeccable");
      fs.writeFileSync(
        shPath,
        `#!/bin/sh\nexec "${process.execPath}" "${stubJsPath}" "$@"\n`,
        { mode: 0o755 },
      );
    }
  }

  return {
    root,
    homeDir,
    cwdDir,
    markerPath,
    cleanup() {
      fs.rmSync(root, { recursive: true, force: true });
    },
  };
}

function runHook({ homeDir, input, extraEnv = {} }) {
  return spawnSync(process.execPath, [HOOK_PATH], {
    input: typeof input === "string" ? input : JSON.stringify(input),
    encoding: "utf8",
    env: {
      ...process.env,
      HOME: homeDir,
      USERPROFILE: homeDir,
      ...extraEnv,
    },
  });
}

test("returns {} without invoking launcher when project is not opted in", () => {
  const fx = createFixture({ consent: null });
  try {
    const res = runHook({
      homeDir: fx.homeDir,
      input: {
        cwd: fx.cwdDir,
        terminationReason: "NO_TOOL_CALL",
        continuationActive: false,
      },
    });
    assert.equal(res.status, 0);
    assert.deepEqual(JSON.parse(res.stdout), {});
    assert.equal(fs.existsSync(fx.markerPath), false);
  } finally {
    fx.cleanup();
  }
});

test("returns continue decision with findings when opted in and detector exits 2", () => {
  const fx = createFixture({
    consent: "accepted",
    stubBehavior: {
      exitCode: 2,
      stderr: "gradient-text: apps/web/src/App.tsx:10",
    },
  });
  try {
    const res = runHook({
      homeDir: fx.homeDir,
      input: {
        cwd: fx.cwdDir,
        terminationReason: "NO_TOOL_CALL",
        continuationActive: false,
      },
    });
    assert.equal(res.status, 0);
    assert.equal(fs.existsSync(fx.markerPath), true);
    assert.equal(fs.readFileSync(fx.markerPath, "utf8"), "detect --changed");
    const out = JSON.parse(res.stdout);
    assert.equal(out.decision, "continue");
    assert.match(out.reason, /gradient-text: apps\/web\/src\/App\.tsx:10/);
  } finally {
    fx.cleanup();
  }
});

test("returns {} without invoking launcher when continuationActive is true", () => {
  const fx = createFixture({
    consent: "accepted",
    stubBehavior: { exitCode: 2, stderr: "finding" },
  });
  try {
    const res = runHook({
      homeDir: fx.homeDir,
      input: {
        cwd: fx.cwdDir,
        terminationReason: "NO_TOOL_CALL",
        continuationActive: true,
      },
    });
    assert.equal(res.status, 0);
    assert.deepEqual(JSON.parse(res.stdout), {});
    assert.equal(fs.existsSync(fx.markerPath), false);
  } finally {
    fx.cleanup();
  }
});

test("returns {} without invoking launcher when terminationReason is not NO_TOOL_CALL", () => {
  const fx = createFixture({
    consent: "accepted",
    stubBehavior: { exitCode: 2, stderr: "finding" },
  });
  try {
    const res = runHook({
      homeDir: fx.homeDir,
      input: {
        cwd: fx.cwdDir,
        terminationReason: "ERROR",
        continuationActive: false,
      },
    });
    assert.equal(res.status, 0);
    assert.deepEqual(JSON.parse(res.stdout), {});
    assert.equal(fs.existsSync(fx.markerPath), false);
  } finally {
    fx.cleanup();
  }
});

for (const disabledVal of ["1", "true"]) {
  test(`returns {} without invoking launcher when IMPECCABLE_HOOK_DISABLED=${disabledVal}`, () => {
    const fx = createFixture({
      consent: "accepted",
      stubBehavior: { exitCode: 2, stderr: "finding" },
    });
    try {
      const res = runHook({
        homeDir: fx.homeDir,
        input: {
          cwd: fx.cwdDir,
          terminationReason: "NO_TOOL_CALL",
          continuationActive: false,
        },
        extraEnv: { IMPECCABLE_HOOK_DISABLED: disabledVal },
      });
      assert.equal(res.status, 0);
      assert.deepEqual(JSON.parse(res.stdout), {});
      assert.equal(fs.existsSync(fx.markerPath), false);
    } finally {
      fx.cleanup();
    }
  });
}

test("returns {} without invoking launcher when config.json disables hook", () => {
  const fx = createFixture({
    consent: "accepted",
    enabled: false,
    stubBehavior: { exitCode: 2, stderr: "finding" },
  });
  try {
    const res = runHook({
      homeDir: fx.homeDir,
      input: {
        cwd: fx.cwdDir,
        terminationReason: "NO_TOOL_CALL",
        continuationActive: false,
      },
    });
    assert.equal(res.status, 0);
    assert.deepEqual(JSON.parse(res.stdout), {});
    assert.equal(fs.existsSync(fx.markerPath), false);
  } finally {
    fx.cleanup();
  }
});

for (const rawInput of ["", "{not-json"]) {
  test(`returns {} on invalid stdin (${JSON.stringify(rawInput)})`, () => {
    const fx = createFixture({ consent: "accepted" });
    try {
      const res = runHook({ homeDir: fx.homeDir, input: rawInput });
      assert.equal(res.status, 0);
      assert.deepEqual(JSON.parse(res.stdout), {});
      assert.equal(fs.existsSync(fx.markerPath), false);
    } finally {
      fx.cleanup();
    }
  });
}

for (const exitCode of [0, 1]) {
  test(`returns {} when detector exits ${exitCode}`, () => {
    const fx = createFixture({
      consent: "accepted",
      stubBehavior: { exitCode, stderr: "info or error" },
    });
    try {
      const res = runHook({
        homeDir: fx.homeDir,
        input: {
          cwd: fx.cwdDir,
          terminationReason: "NO_TOOL_CALL",
          continuationActive: false,
        },
      });
      assert.equal(res.status, 0);
      assert.deepEqual(JSON.parse(res.stdout), {});
      assert.equal(fs.existsSync(fx.markerPath), true);
    } finally {
      fx.cleanup();
    }
  });
}

test("returns {} when launcher is missing", () => {
  const fx = createFixture({
    consent: "accepted",
    includeLauncher: false,
  });
  try {
    const res = runHook({
      homeDir: fx.homeDir,
      input: {
        cwd: fx.cwdDir,
        terminationReason: "NO_TOOL_CALL",
        continuationActive: false,
      },
    });
    assert.equal(res.status, 0);
    assert.deepEqual(JSON.parse(res.stdout), {});
  } finally {
    fx.cleanup();
  }
});
