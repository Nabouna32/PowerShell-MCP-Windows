import { spawn } from "node:child_process";
import path from "node:path";
import { performance } from "node:perf_hooks";
import { StringDecoder } from "node:string_decoder";

const MAX_OUTPUT_BYTES = 4 * 1024 * 1024;
const TERMINATION_FAILURE_GRACE_MS = 1000;
const TASKKILL_TIMEOUT_MS = 5000;

function terminateProcessTree(pid) {
  if (!Number.isInteger(pid)) {
    return Promise.reject(new Error("Identifiant du processus PowerShell indisponible."));
  }

  const executable = path.join(process.env.SystemRoot, "System32", "taskkill.exe");
  return new Promise((resolve, reject) => {
    const killer = spawn(executable, ["/PID", String(pid), "/T", "/F"], {
      windowsHide: true,
      stdio: "ignore"
    });
    let settled = false;
    const timeout = setTimeout(() => {
      killer.kill();
      if (!settled) {
        settled = true;
        reject(new Error("taskkill.exe n'a pas répondu dans le délai de cinq secondes."));
      }
    }, TASKKILL_TIMEOUT_MS);

    killer.once("error", (error) => {
      if (settled) return;
      settled = true;
      clearTimeout(timeout);
      reject(error);
    });
    killer.once("close", (exitCode) => {
      if (settled) return;
      settled = true;
      clearTimeout(timeout);
      if (exitCode === 0) resolve();
      else reject(new Error("taskkill.exe n'a pas confirmé l'arrêt de l'arbre de processus PowerShell."));
    });
  });
}

export async function executePowerShell({
  script,
  workingDirectory,
  timeoutSeconds = 90,
  terminateProcessTree: terminateTree = terminateProcessTree
}) {
  if (process.platform !== "win32") {
    throw new Error("PowerShell MCP Windows ne peut être exécuté que sous Windows.");
  }
  if (typeof script !== "string" || script.trim().length === 0) {
    throw new Error("Le paramètre script doit contenir un script PowerShell non vide.");
  }
  if (!Number.isInteger(timeoutSeconds) || timeoutSeconds < 1 || timeoutSeconds > 100) {
    throw new Error("timeoutSeconds doit être un entier compris entre 1 et 100.");
  }
  if (!process.env.SystemRoot) {
    throw new Error("La variable Windows SystemRoot est absente.");
  }

  const cwd = workingDirectory ? path.resolve(workingDirectory) : process.cwd();
  const executableOverride = process.env.POWERSHELL_MCP_EXECUTABLE;
  if (executableOverride !== undefined && executableOverride.trim().length === 0) {
    throw new Error("POWERSHELL_MCP_EXECUTABLE est défini mais ne contient aucun chemin.");
  }
  const executable = executableOverride !== undefined
    ? path.resolve(executableOverride)
    : path.join(
      process.env.SystemRoot,
      "System32",
      "WindowsPowerShell",
      "v1.0",
      "powershell.exe"
    );
  const startedAt = performance.now();

  return await new Promise((resolve, reject) => {
    const child = spawn(
      executable,
      ["-NoLogo", "-NoProfile", "-NonInteractive", "-Command", "-"],
      {
        cwd,
        windowsHide: true,
        stdio: ["pipe", "pipe", "pipe"],
        env: process.env
      }
    );

    let stdout = "";
    let stderr = "";
    let outputBytes = 0;
    let outputTruncated = false;
    let timedOut = false;
    let terminationError;
    let terminationPromise;
    let terminationFailureTimer;
    let settled = false;

    const stdoutDecoder = new StringDecoder("utf8");
    const stderrDecoder = new StringDecoder("utf8");

    const requestTermination = () => {
      if (!terminationPromise) {
        terminationPromise = Promise.resolve()
          .then(() => terminateTree(child.pid))
          .catch((error) => {
            terminationError = error.message;
            terminationFailureTimer = setTimeout(() => {
              if (child.exitCode === null && !settled) {
                settled = true;
                clearTimeout(timeout);
                reject(new Error(
                  "Impossible de confirmer l'arrêt de l'arbre PowerShell ; le processus (PID " +
                  child.pid +
                  ") peut encore être actif. " +
                  terminationError
                ));
              }
            }, TERMINATION_FAILURE_GRACE_MS);
          });
      }
      return terminationPromise;
    };

    const appendOutput = (target, chunk) => {
      const remaining = MAX_OUTPUT_BYTES - outputBytes;
      const accepted = chunk.subarray(0, Math.max(0, remaining));
      outputBytes += accepted.length;
      if (target === "stdout") stdout += stdoutDecoder.write(accepted);
      else stderr += stderrDecoder.write(accepted);

      if (accepted.length !== chunk.length) {
        outputTruncated = true;
        void requestTermination();
      }
    };

    child.stdout.on("data", (chunk) => appendOutput("stdout", chunk));
    child.stderr.on("data", (chunk) => appendOutput("stderr", chunk));

    const timeout = setTimeout(() => {
      timedOut = true;
      void requestTermination();
    }, timeoutSeconds * 1000);

    child.once("error", (error) => {
      clearTimeout(timeout);
      if (terminationFailureTimer) clearTimeout(terminationFailureTimer);
      if (!settled) {
        settled = true;
        reject(new Error("Impossible de démarrer PowerShell : " + error.message));
      }
    });

    child.once("close", async (exitCode, signal) => {
      clearTimeout(timeout);
      if (terminationFailureTimer) clearTimeout(terminationFailureTimer);
      if (terminationPromise) await terminationPromise;
      stdout += stdoutDecoder.end();
      stderr += stderrDecoder.end();
      if (!settled) {
        settled = true;
        resolve({
          exitCode: exitCode ?? -1,
          signal,
          stdout,
          stderr,
          durationMs: Math.round(performance.now() - startedAt),
          timedOut,
          outputTruncated,
          terminationError
        });
      }
    });

    child.stdin.on("error", (error) => {
      if (error.code !== "EPIPE") {
        stderr += "\nErreur d'entrée PowerShell : " + error.message;
      }
    });

    const wrappedScript = [
      "$ErrorActionPreference = 'Stop'",
      "$global:LASTEXITCODE = 0",
      script,
      "if ($global:LASTEXITCODE -ne 0) { exit [int]$global:LASTEXITCODE }"
    ].join("\r\n");

    const scriptInput = [
      "$OutputEncoding = [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false",
      wrappedScript
    ].join("\r\n");
    child.stdin.end(Buffer.concat([
      Buffer.from([0xef, 0xbb, 0xbf]),
      Buffer.from(scriptInput, "utf8")
    ]));
  });
}
