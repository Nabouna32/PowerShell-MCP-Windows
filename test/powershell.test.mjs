import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { access, mkdtemp, readFile, rm } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { executePowerShell } from "../src/powershell.mjs";

function terminateProcessTreeForTest(pid) {
  const executable = path.join(process.env.SystemRoot, "System32", "taskkill.exe");
  return new Promise((resolve, reject) => {
    const killer = spawn(executable, ["/PID", String(pid), "/T", "/F"], {
      windowsHide: true,
      stdio: "ignore"
    });
    killer.once("error", reject);
    killer.once("close", (exitCode) => {
      if (exitCode === 0) resolve();
      else reject(new Error("Le nettoyage du processus PowerShell de test a échoué."));
    });
  });
}

async function waitForFile(filePath) {
  const deadline = Date.now() + 5000;
  while (Date.now() < deadline) {
    try {
      return await readFile(filePath, "utf8");
    } catch (error) {
      if (error.code !== "ENOENT") throw error;
      await new Promise((resolve) => setTimeout(resolve, 50));
    }
  }
  throw new Error("Le processus PowerShell n'a pas créé son fichier PID.");
}

test("exécute un script PowerShell et récupère sa sortie", async () => {
  const result = await executePowerShell({
    script: "[Console]::Write('powershell-mcp-ok')",
    timeoutSeconds: 10
  });

  assert.equal(result.exitCode, 0);
  assert.match(result.stdout, /powershell-mcp-ok/);
  assert.equal(result.timedOut, false);
});

test("capture séparément la sortie d'erreur PowerShell", async () => {
  const result = await executePowerShell({
    script: "[Console]::Error.Write('powershell-mcp-stderr')",
    timeoutSeconds: 10
  });

  assert.equal(result.exitCode, 0);
  assert.equal(result.stdout, "");
  assert.match(result.stderr, /powershell-mcp-stderr/);
});

test("respecte le répertoire de travail demandé", async () => {
  const workingDirectory = await mkdtemp(path.join(os.tmpdir(), "powershell-mcp-cwd-"));
  try {
    const result = await executePowerShell({
      script: "[Console]::Write((Get-Location).Path)",
      workingDirectory,
      timeoutSeconds: 10
    });

    assert.equal(result.exitCode, 0);
    assert.equal(path.normalize(result.stdout), path.normalize(workingDirectory));
  } finally {
    await rm(workingDirectory, { recursive: true, force: true });
  }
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

test("arrête le processus lorsque la limite de sortie est dépassée", async () => {
  const temporaryDirectory = await mkdtemp(path.join(os.tmpdir(), "powershell-mcp-output-"));
  const pidPath = path.join(temporaryDirectory, "process.pid").replaceAll("'", "''");
  let processId;
  let result;

  try {
    const resultPromise = executePowerShell({
      script: "[IO.File]::WriteAllText('" + pidPath + "', [string]$PID); [Console]::Write(('x' * 5242880)); Start-Sleep -Seconds 30",
      timeoutSeconds: 10
    });
    processId = Number((await waitForFile(path.join(temporaryDirectory, "process.pid"))).trim());
    assert.ok(Number.isInteger(processId) && processId > 0);
    result = await resultPromise;

    assert.equal(result.timedOut, false);
    assert.equal(result.outputTruncated, true);
    assert.ok(Buffer.byteLength(result.stdout, "utf8") <= 4 * 1024 * 1024);
    assert.equal(result.terminationError, undefined);
  } finally {
    if (processId && !result) await terminateProcessTreeForTest(processId);
    await rm(temporaryDirectory, { recursive: true, force: true });
  }
});

test("respecte le délai maximal demandé", async () => {
  const result = await executePowerShell({
    script: "Start-Sleep -Seconds 10",
    timeoutSeconds: 1
  });

  assert.equal(result.timedOut, true);
  assert.notEqual(result.exitCode, 0);
});

test("signale un échec d'arrêt au lieu d'attendre indéfiniment", async () => {
  const temporaryDirectory = await mkdtemp(path.join(os.tmpdir(), "powershell-mcp-kill-"));
  const pidPath = path.join(temporaryDirectory, "process.pid").replaceAll("'", "''");
  let processId;

  try {
    const resultPromise = executePowerShell({
      script: "[IO.File]::WriteAllText('" + pidPath + "', [string]$PID); Start-Sleep -Seconds 30",
      timeoutSeconds: 1,
      terminateProcessTree: async () => {
        throw new Error("Échec simulé de taskkill.");
      }
    });
    processId = Number((await waitForFile(path.join(temporaryDirectory, "process.pid"))).trim());
    assert.ok(Number.isInteger(processId) && processId > 0);
    await assert.rejects(resultPromise, /peut encore être actif.*Échec simulé de taskkill/);
  } finally {
    if (processId) await terminateProcessTreeForTest(processId);
    await rm(temporaryDirectory, { recursive: true, force: true });
  }
});

test("arrête aussi les processus enfants après un timeout", async () => {
  const temporaryDirectory = await mkdtemp(path.join(os.tmpdir(), "powershell-mcp-child-"));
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
