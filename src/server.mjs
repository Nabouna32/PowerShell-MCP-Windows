import { performance } from "node:perf_hooks";
import { McpServer } from "@modelcontextprotocol/server";
import { serveStdio } from "@modelcontextprotocol/server/stdio";
import * as z from "zod/v4";
import { executePowerShell } from "./powershell.mjs";

// Keep the tunnel runtime credential out of the environment inherited by PowerShell commands.
delete process.env.CONTROL_PLANE_API_KEY;

const COLORS = {
  INFO: "\u001b[32m",
  WARN: "\u001b[33m",
  ERROR: "\u001b[31m",
  DEBUG: "\u001b[90m",
  TIME: "\u001b[36m",
  COMPONENT: "\u001b[35m",
  MESSAGE: "\u001b[37m",
  RESET: "\u001b[0m"
};

function writeLog(level, component, message, details = "") {
  const normalizedLevel = level.toUpperCase();
  const color = COLORS[normalizedLevel] ?? COLORS.INFO;
  const time = new Date().toLocaleTimeString("fr-FR", { hour12: false });
  const suffix = details ? `  ${details}` : "";
  process.stderr.write(
    `${COLORS.TIME}${time}${COLORS.RESET}  ${color}${normalizedLevel.padEnd(5)}${COLORS.RESET}  ${COLORS.COMPONENT}[${component}]${COLORS.RESET} ${COLORS.MESSAGE}${message}${COLORS.RESET}${suffix}\n`
  );
}

function createServer() {
  const server = new McpServer({
    name: "powershell-mcp-windows",
    version: "0.1.13"
  });

  server.registerTool(
    "powershell_execute",
    {
      title: "Exécuter PowerShell",
      description: "Exécute un script PowerShell arbitraire sur le PC Windows avec les droits du processus MCP. Si le serveur a été lancé en administrateur, le script dispose des droits administrateur complets. Aucune liste blanche de commandes n'est appliquée.",
      inputSchema: z.object({
        script: z.string().min(1).describe("Script PowerShell complet à exécuter."),
        workingDirectory: z.string().optional().describe("Répertoire de travail facultatif."),
        timeoutSeconds: z.number().int().min(1).max(100).default(90).describe("Délai maximal en secondes, entre 1 et 100.")
      }),
      annotations: {
        destructiveHint: true,
        openWorldHint: true
      }
    },
    async ({ script, workingDirectory, timeoutSeconds }) => {
      const startedAt = performance.now();
      writeLog("INFO", "MCP", "Début powershell_execute");
      try {
        const result = await executePowerShell({
          script,
          workingDirectory,
          timeoutSeconds
        });
        const duration = Math.round(performance.now() - startedAt);
        const failed = result.exitCode !== 0 || result.timedOut || result.outputTruncated || Boolean(result.terminationError);
        writeLog(failed ? "WARN" : "INFO", "MCP", failed ? "Échec powershell_execute" : "Terminé powershell_execute", `durée=${duration} ms code=${result.exitCode}`);
        return {
          content: [{ type: "text", text: JSON.stringify(result, null, 2) }],
          isError: failed
        };
      } catch (error) {
        const duration = Math.round(performance.now() - startedAt);
        writeLog("ERROR", "MCP", "Erreur powershell_execute", `durée=${duration} ms`);
        return {
          content: [{ type: "text", text: error.message }],
          isError: true
        };
      }
    }
  );

  return server;
}

serveStdio(createServer);
writeLog("INFO", "MCP", "Serveur PowerShell MCP Windows prêt sur stdio");
