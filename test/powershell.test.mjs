import assert from "node:assert/strict";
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

test("respecte le délai maximal demandé", async () => {
  const result = await executePowerShell({
    script: "Start-Sleep -Seconds 10",
    timeoutSeconds: 1
  });

  assert.equal(result.timedOut, true);
  assert.notEqual(result.exitCode, 0);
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
