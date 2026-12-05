import { spawn } from "node:child_process";
import path from "node:path";
import { performance } from "node:perf_hooks";

const MAX_OUTPUT_BYTES = 4 * 1024 * 1024;

function terminateProcessTree(pid) {
  if (!Number.isInteger(pid)) {
    return Promise.reject(new Error("Identifiant du processus PowerShell indisponible."));
  }

  return new Promise((resolve, reject) => {
    const killer = spawn("taskkill.exe", ["/PID", String(pid), "/T", "/F"], {
      windowsHide: true,
      stdio: "ignore"
    });
    killer.once("error", reject);
    killer.once("close", (exitCode) => {
      if (exitCode === 0) resolve();
      else reject(new Error("taskkill.exe n'a pas pu arrêter l'arbre de processus PowerShell."));
    });
  });
}

export async function executePowerShell({
  script,
  workingDirectory,
  timeoutSeconds = 90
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
  const executable = path.join(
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
    let terminating = false;
    let terminationError;

    const requestTermination = () => {
      if (terminating) return;
      terminating = true;
      void terminateProcessTree(child.pid).catch((error) => {
        terminationError = error.message;
      });
    };

    const appendOutput = (target, chunk) => {
      const remaining = MAX_OUTPUT_BYTES - outputBytes;
      const accepted = chunk.subarray(0, Math.max(0, remaining));
      outputBytes += accepted.length;
      if (target === "stdout") stdout += accepted.toString("utf8");
      else stderr += accepted.toString("utf8");

      if (accepted.length !== chunk.length) {
        outputTruncated = true;
        requestTermination();
      }
    };

    child.stdout.on("data", (chunk) => appendOutput("stdout", chunk));
    child.stderr.on("data", (chunk) => appendOutput("stderr", chunk));

    const timeout = setTimeout(() => {
      timedOut = true;
      requestTermination();
    }, timeoutSeconds * 1000);

    child.once("error", (error) => {
      clearTimeout(timeout);
      reject(new Error("Impossible de démarrer PowerShell : " + error.message));
    });

    child.once("close", (exitCode, signal) => {
      clearTimeout(timeout);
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
    });

    child.stdin.on("error", (error) => {
      if (error.code !== "EPIPE") {
        stderr += "\nErreur d'entrée PowerShell : " + error.message;
      }
    });

    child.stdin.end(
      "$ErrorActionPreference = 'Stop'\r\n" +
      "$OutputEncoding = [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false\r\n" +
      script
    );
  });
}
