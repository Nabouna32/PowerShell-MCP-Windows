import { performance } from "node:perf_hooks";
import { McpServer } from "@modelcontextprotocol/server";
import { serveStdio } from "@modelcontextprotocol/server/stdio";
import * as z from "zod/v4";
import { executePowerShell } from "./powershell.mjs";

// Keep the tunnel runtime credential out of the environment inherited by PowerShell commands.
delete process.env.CONTROL_PLANE_API_KEY;

function writeLog(level, component, message, details = {}) {
  process.stderr.write(`${JSON.stringify({
    timestamp: new Date().toISOString(),
    level,
    component,
    message,
    ...details
  })}\n`);
}

function createServer() {
  const server = new McpServer({
    name: "powershell-mcp-windows",
    version: "0.1.22"
  });

  server.registerTool(
    "powershell_execute",
    {
      title: "Exécuter PowerShell",
      description: "Exécute un script PowerShell arbitraire sur le PC Windows avec les droits du processus MCP. Si le serveur a été lancé en administrateur, le script dispose des droits administrateur complets. Aucune liste blanche de commandes n'est appliquée. Quatre commandes au maximum peuvent s'exécuter simultanément ; les appels supplémentaires sont refusés explicitement.",
      inputSchema: z.object({
        script: z.string().min(1).describe("Script PowerShell complet à exécuter."),
        workingDirectory: z.string().min(1).optional().describe("Chemin facultatif vers un répertoire existant ; un fichier ou un chemin absent est refusé."),
        timeoutSeconds: z.number().int().min(1).max(3600).default(90).describe("Délai maximal en secondes, entre 1 et 3600.")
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
        writeLog(failed ? "WARN" : "INFO", "MCP", failed ? "Échec powershell_execute" : "Terminé powershell_execute", { duration: `${duration} ms`, exitCode: result.exitCode });
        return {
          content: [{ type: "text", text: JSON.stringify(result, null, 2) }],
          isError: failed
        };
      } catch (error) {
        const duration = Math.round(performance.now() - startedAt);
        writeLog("ERROR", "MCP", "Erreur powershell_execute", { duration: `${duration} ms` });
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
