import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { mkdtemp, readFile, realpath, rm } from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { executePowerShell } from "../src/powershell.mjs";

const configuredPowerShellExecutable = process.env.POWERSHELL_MCP_EXECUTABLE;
if (configuredPowerShellExecutable !== undefined && configuredPowerShellExecutable.trim().length === 0) {
  throw new Error("POWERSHELL_MCP_EXECUTABLE est défini mais ne contient aucun chemin.");
}
const powerShellExecutable = configuredPowerShellExecutable !== undefined
  ? path.resolve(configuredPowerShellExecutable)
  : path.join(process.env.SystemRoot, "System32", "WindowsPowerShell", "v1.0", "powershell.exe");
const powerShellExecutableLiteral = "'" + powerShellExecutable.replaceAll("'", "''") + "'";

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

async function waitForFile(filePath, timeoutMs = 5000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      return await readFile(filePath, "utf8");
    } catch (error) {
      if (error.code !== "ENOENT") throw error;
      await new Promise((resolve) => setTimeout(resolve, 50));
    }
  }
  throw new Error("Le processus PowerShell n'a pas créé le fichier attendu.");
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
    const actualDirectory = await realpath(result.stdout);
    const expectedDirectory = await realpath(workingDirectory);
    assert.equal(actualDirectory.toLowerCase(), expectedDirectory.toLowerCase());
  } finally {
    await rm(workingDirectory, { recursive: true, force: true });
  }
});

test("refuse un répertoire de travail absent ou qui désigne un fichier", async () => {
  const temporaryDirectory = await mkdtemp(path.join(os.tmpdir(), "powershell-mcp-invalid-cwd-"));
  try {
    await assert.rejects(
      executePowerShell({ script: "Get-Date", workingDirectory: path.join(temporaryDirectory, "missing") }),
      /Impossible de vérifier le répertoire de travail demandé/
    );
    await assert.rejects(
      executePowerShell({ script: "Get-Date", workingDirectory: path.join(process.cwd(), "package.json") }),
      /ne désigne pas un répertoire/
    );
    await assert.rejects(
      executePowerShell({ script: "Get-Date", workingDirectory: "" }),
      /chemin non vide/
    );
  } finally {
    await rm(temporaryDirectory, { recursive: true, force: true });
  }
});

test("refuse le cinquième appel simultané puis libère une place à la fin", async () => {
  const temporaryDirectory = await mkdtemp(path.join(os.tmpdir(), "powershell-mcp-concurrency-"));
  const markerPaths = Array.from({ length: 4 }, (_, index) =>
    path.join(temporaryDirectory, "started-" + index + ".txt").replaceAll("'", "''")
  );
  const runningCalls = markerPaths.map((markerPath) => executePowerShell({
    script: "[IO.File]::WriteAllText('" + markerPath + "', [string]$PID); Start-Sleep -Seconds 2",
    timeoutSeconds: 10
  }));

  try {
    await Promise.all(markerPaths.map((markerPath) => waitForFile(markerPath, 15000)));
    await assert.rejects(
      executePowerShell({ script: "[Console]::Write('must-not-run')", timeoutSeconds: 10 }),
      /Limite de concurrence atteinte : quatre commandes PowerShell/
    );

    const results = await Promise.all(runningCalls);
    assert.equal(results.length, 4);
    assert.ok(results.every((result) => result.exitCode === 0));

    const nextResult = await executePowerShell({
      script: "[Console]::Write('slot-released')",
      timeoutSeconds: 10
    });
    assert.equal(nextResult.exitCode, 0);
    assert.match(nextResult.stdout, /slot-released/);
  } finally {
    await Promise.allSettled(runningCalls);
    await rm(temporaryDirectory, { recursive: true, force: true });
  }
});

test("exécute un script multiligne en préservant les lignes vides", async () => {
  const result = await executePowerShell({
    script: [
      "$lines = @(",
      "  'première ligne',",
      "  '',",
      "  'troisième ligne'",
      ")",
      "[Console]::Write(($lines -join '|'))"
    ].join("\r\n"),
    timeoutSeconds: 10
  });

  assert.equal(result.exitCode, 0);
  assert.equal(result.stdout, "première ligne||troisième ligne");
});

test("transmet correctement les here-strings avec des lignes vides", async () => {
  const result = await executePowerShell({
    script: [
      "$value = @'",
      "première ligne",
      "",
      "troisième ligne",
      "'@",
      "[Console]::Write($value.TrimEnd().Replace([Environment]::NewLine, '|'))"
    ].join("\r\n"),
    timeoutSeconds: 10
  });

  assert.equal(result.exitCode, 0);
  assert.equal(result.stdout, "première ligne||troisième ligne");
});

test("exécute les fonctions définies dans le script transmis sur stdin", async () => {
  const result = await executePowerShell({
    script: [
      "function Get-McpGreeting {",
      "  param([string]$Name)",
      "  return 'bonjour ' + $Name",
      "}",
      "",
      "[Console]::Write((Get-McpGreeting -Name 'MCP'))"
    ].join("\r\n"),
    timeoutSeconds: 10
  });

  assert.equal(result.exitCode, 0);
  assert.equal(result.stdout, "bonjour MCP");
});

test("capture une erreur PowerShell non terminante sans interrompre le script", async () => {
  const result = await executePowerShell({
    script: [
      "$ErrorActionPreference = 'Continue'",
      "Write-Error -Message 'non-terminating-error-marker'",
      "[Console]::Write('script-continued')"
    ].join("\r\n"),
    timeoutSeconds: 10
  });

  assert.equal(result.exitCode, 0);
  assert.equal(result.stdout, "script-continued");
  assert.match(result.stderr, /non-terminating-error-marker/);
});

test("capture une sortie stderr volumineuse sans la tronquer", async () => {
  const expectedBytes = 2 * 1024 * 1024;
  const expectedOutput = "e".repeat(expectedBytes);
  const result = await executePowerShell({
    script: "[Console]::Error.Write('e' * " + expectedBytes + ")",
    timeoutSeconds: 15
  });

  assert.equal(result.exitCode, 0);
  assert.equal(result.stdout, "");
  assert.ok(result.stderr.includes(expectedOutput));
  assert.ok(Buffer.byteLength(result.stderr, "utf8") >= expectedBytes);
  assert.equal(result.outputTruncated, false);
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
  const result = await executePowerShell({
    script: "[Console]::Write(('x' * 5242880)); Start-Sleep -Seconds 5",
    timeoutSeconds: 10
  });

  assert.equal(result.timedOut, false);
  assert.equal(result.outputTruncated, true);
  assert.ok(Buffer.byteLength(result.stdout, "utf8") <= 4 * 1024 * 1024);
  assert.equal(result.terminationError, undefined);
});

test("limite conjointement les sorties standard et d'erreur à quatre Mio", async () => {
  const result = await executePowerShell({
    script: "[Console]::Write(('o' * 3145728)); [Console]::Error.Write(('e' * 3145728)); Start-Sleep -Seconds 5",
    timeoutSeconds: 10
  });

  assert.equal(result.outputTruncated, true);
  assert.ok(Buffer.byteLength(result.stdout, "utf8") + Buffer.byteLength(result.stderr, "utf8") <= 4 * 1024 * 1024);
  assert.equal(result.terminationError, undefined);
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

test("arrête les processus descendants imbriqués après un timeout", async () => {
  const temporaryDirectory = await mkdtemp(path.join(os.tmpdir(), "powershell-mcp-descendants-"));
  const childPidPath = path.join(temporaryDirectory, "child.pid").replaceAll("'", "''");
  const grandchildPidPath = path.join(temporaryDirectory, "grandchild.pid").replaceAll("'", "''");
  const parentPidPath = path.join(temporaryDirectory, "parent.pid").replaceAll("'", "''");
  const grandchildScript = [
    "[IO.File]::WriteAllText('" + grandchildPidPath + "', [string]$PID)",
    "Start-Sleep -Seconds 30"
  ].join("\r\n");
  const encodedGrandchildScript = Buffer.from(grandchildScript, "utf16le").toString("base64");
  const childScript = [
    "$grandchild = Start-Process -FilePath " + powerShellExecutableLiteral + " -ArgumentList @('-NoProfile', '-EncodedCommand', '" + encodedGrandchildScript + "') -PassThru -WindowStyle Hidden",
    "[IO.File]::WriteAllText('" + childPidPath + "', [string]$PID)",
    "Start-Sleep -Seconds 30"
  ].join("\r\n");
  const encodedChildScript = Buffer.from(childScript, "utf16le").toString("base64");
  let parentPid;
  let result;

  try {
    const resultPromise = executePowerShell({
      script: [
        "[IO.File]::WriteAllText('" + parentPidPath + "', [string]$PID)",
        "Start-Process -FilePath " + powerShellExecutableLiteral + " -ArgumentList @('-NoProfile', '-EncodedCommand', '" + encodedChildScript + "') -WindowStyle Hidden | Out-Null",
        "Start-Sleep -Seconds 30"
      ].join("\r\n"),
      timeoutSeconds: 3
    });
    parentPid = Number((await waitForFile(path.join(temporaryDirectory, "parent.pid"))).trim());
    assert.ok(Number.isInteger(parentPid) && parentPid > 0);
    const childPid = Number((await waitForFile(path.join(temporaryDirectory, "child.pid"))).trim());
    const grandchildPid = Number((await waitForFile(path.join(temporaryDirectory, "grandchild.pid"))).trim());
    assert.ok(Number.isInteger(childPid) && childPid > 0);
    assert.ok(Number.isInteger(grandchildPid) && grandchildPid > 0);
    result = await resultPromise;

    assert.equal(result.timedOut, true);
    const probe = await executePowerShell({
      script: "@(" + childPid + ", " + grandchildPid + ") | ForEach-Object { if (Get-Process -Id $_ -ErrorAction SilentlyContinue) { exit 9 } }; [Console]::Write('descendants-stopped')",
      timeoutSeconds: 10
    });
    assert.equal(probe.exitCode, 0);
    assert.match(probe.stdout, /descendants-stopped/);
  } finally {
    if (parentPid && !result) await terminateProcessTreeForTest(parentPid);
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
