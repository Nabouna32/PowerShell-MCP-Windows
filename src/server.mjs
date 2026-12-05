import { McpServer } from "@modelcontextprotocol/server";
import { serveStdio } from "@modelcontextprotocol/server/stdio";
import * as z from "zod/v4";
import { executePowerShell } from "./powershell.mjs";

// Keep the tunnel runtime credential out of the environment inherited by PowerShell commands.
delete process.env.CONTROL_PLANE_API_KEY;

function createServer() {
  const server = new McpServer({
    name: "powershell-mcp-windows",
    version: "0.1.12"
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
      try {
        const result = await executePowerShell({
          script,
          workingDirectory,
          timeoutSeconds
        });
        return {
          content: [{ type: "text", text: JSON.stringify(result, null, 2) }],
          isError: result.exitCode !== 0 || result.timedOut || result.outputTruncated || Boolean(result.terminationError)
        };
      } catch (error) {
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
console.error("PowerShell MCP Windows prêt sur stdio.");
