import assert from "node:assert/strict";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { executePowerShell } from "../src/powershell.mjs";

test("exécute un script PowerShell et récupère sa sortie", async () => {
  const result = await executePowerShell({
    script: "[Console]::Write('powershell-mcp-ok')",
    timeoutSeconds: 10
  });

  assert.equal(result.exitCode, 0);
  assert.match(result.stdout, /powershell-mcp-ok/);
  assert.equal(result.timedOut, false);
});

test("propage le code de sortie d'une commande native Windows", async () => {
  const result = await executePowerShell({
    script: "cmd.exe /d /c exit 17",
    timeoutSeconds: 10
  });

  assert.equal(result.exitCode, 17);
  assert.equal(result.timedOut, false);
});

test("préserve les caractères Unicode sur une sortie découpée en plusieurs blocs", async () => {
  const expected = "漢".repeat(40000);
  const result = await executePowerShell({
    script: "[Console]::Write(('漢' * 40000))",
    timeoutSeconds: 10
  });

  assert.equal(result.exitCode, 0);
  assert.equal(result.stdout, expected);
});

test("respecte le délai maximal demandé", async () => {
  const result = await executePowerShell({
    script: "Start-Sleep -Seconds 10",
    timeoutSeconds: 1
  });

  assert.equal(result.timedOut, true);
  assert.notEqual(result.exitCode, 0);
});

test("arrête aussi les processus enfants après un timeout", async () => {
  const temporaryDirectory = await mkdtemp(path.join(os.tmpdir(), "powershell-mcp-"));
  const pidPath = path.join(temporaryDirectory, "child.pid").replaceAll("'", "''");

  try {
    const result = await executePowerShell({
      script: [
        "$child = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\\WindowsPowerShell\\v1.0\\powershell.exe') -ArgumentList '-NoProfile -Command \"Start-Sleep -Seconds 30\"' -PassThru -WindowStyle Hidden",
        "[IO.File]::WriteAllText('" + pidPath + "', [string]$child.Id)",
        "Start-Sleep -Seconds 30"
      ].join("\r\n"),
      timeoutSeconds: 2
    });

    assert.equal(result.timedOut, true);
    const childPid = Number((await readFile(path.join(temporaryDirectory, "child.pid"), "utf8")).trim());
    assert.ok(Number.isInteger(childPid) && childPid > 0);

    const probe = await executePowerShell({
      script: "if (Get-Process -Id " + childPid + " -ErrorAction SilentlyContinue) { exit 9 }; [Console]::Write('child-stopped')",
      timeoutSeconds: 10
    });
    assert.equal(probe.exitCode, 0);
    assert.match(probe.stdout, /child-stopped/);
  } finally {
    await rm(temporaryDirectory, { recursive: true, force: true });
  }
});

test("refuse un délai hors limites", async () => {
  await assert.rejects(
    executePowerShell({
      script: "Get-Date",
      timeoutSeconds: 101
    }),
    /compris entre 1 et 100/
  );
});
