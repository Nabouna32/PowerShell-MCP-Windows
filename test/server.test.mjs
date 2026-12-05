import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import path from "node:path";
import { createInterface } from "node:readline";
import test from "node:test";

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
      else reject(new Error("Le nettoyage du serveur MCP de test a échoué."));
    });
  });
}

test("le serveur négocie MCP stdio et exécute powershell_execute", async () => {
  const child = spawn(process.execPath, ["src/server.mjs"], {
    cwd: process.cwd(),
    env: { ...process.env, CONTROL_PLANE_API_KEY: "ci-runtime-secret-must-not-reach-powershell" },
    stdio: ["pipe", "pipe", "pipe"]
  });

  const lines = createInterface({ input: child.stdout });
  const pending = [];
  const waiters = [];
  const invalidStdoutLines = [];
  lines.on("line", (line) => {
    let message;
    try {
      message = JSON.parse(line);
    } catch {
      invalidStdoutLines.push(line);
      return;
    }
    const index = waiters.findIndex((waiter) => waiter.id === message.id);
    if (index >= 0) {
      const [waiter] = waiters.splice(index, 1);
      waiter.resolve(message);
    } else {
      pending.push(message);
    }
  });

  const waitFor = (id) => {
    const index = pending.findIndex((message) => message.id === id);
    if (index >= 0) return Promise.resolve(pending.splice(index, 1)[0]);
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        const index = waiters.findIndex((waiter) => waiter.id === id);
        if (index >= 0) waiters.splice(index, 1);
        reject(new Error(`Délai dépassé en attendant la réponse MCP ${id}.`));
      }, 15000);
      waiters.push({
        id,
        resolve: (message) => {
          clearTimeout(timer);
          resolve(message);
        }
      });
    });
  };

  try {
    child.stdin.write(JSON.stringify({
      jsonrpc: "2.0",
      id: 1,
      method: "initialize",
      params: {
        protocolVersion: "2025-03-26",
        capabilities: {},
        clientInfo: { name: "windows-ci", version: "1.0.0" }
      }
    }) + "\\n");
    const initialized = await waitFor(1);
    assert.equal(initialized.error, undefined);
    assert.ok(initialized.result?.protocolVersion);
    assert.deepEqual(invalidStdoutLines, []);

    child.stdin.write(JSON.stringify({
      jsonrpc: "2.0",
      method: "notifications/initialized",
      params: {}
    }) + "\\n");
    child.stdin.write(JSON.stringify({
      jsonrpc: "2.0",
      id: 2,
      method: "tools/list",
      params: {}
    }) + "\\n");
    const tools = await waitFor(2);
    assert.equal(tools.error, undefined);
    assert.ok(tools.result.tools.some((tool) => tool.name === "powershell_execute"));
    assert.deepEqual(invalidStdoutLines, []);

    child.stdin.write(JSON.stringify({
      jsonrpc: "2.0",
      id: 3,
      method: "tools/call",
      params: {
        name: "powershell_execute",
        arguments: {
          script: "if (Test-Path Env:CONTROL_PLANE_API_KEY) { throw 'runtime-key-leaked' }; [Console]::Write('mcp-stdio-integration-ok')",
          timeoutSeconds: 10
        }
      }
    }) + "\\n");
    const call = await waitFor(3);
    assert.equal(call.error, undefined);
    assert.equal(call.result.isError, false);
    assert.match(call.result.content[0].text, /mcp-stdio-integration-ok/);
    assert.deepEqual(invalidStdoutLines, []);

    child.stdin.write(JSON.stringify({
      jsonrpc: "2.0",
      id: 4,
      method: "tools/call",
      params: {
        name: "powershell_execute",
        arguments: {
          script: "throw 'mcp-stdio-integration-error'",
          timeoutSeconds: 10
        }
      }
    }) + "\\n");
    const failedCall = await waitFor(4);
    assert.equal(failedCall.error, undefined);
    assert.equal(failedCall.result.isError, true);
    assert.match(failedCall.result.content[0].text, /mcp-stdio-integration-error/);
    assert.deepEqual(invalidStdoutLines, []);
  } finally {
    if (child.exitCode === null) {
      await terminateProcessTreeForTest(child.pid);
      if (child.exitCode === null) {
        await new Promise((resolve) => child.once("exit", resolve));
      }
    }
    lines.close();
  }
});
