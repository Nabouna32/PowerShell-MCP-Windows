import fs from "node:fs";

const logPath = process.env.FAKE_TUNNEL_LOG;
if (!logPath) {
  process.stderr.write("FAKE_TUNNEL_LOG is required\n");
  process.exit(90);
}

const record = {
  args: process.argv.slice(2),
  hasRuntimeKey: Boolean(process.env.CONTROL_PLANE_API_KEY),
  tunnelId: process.env.CONTROL_PLANE_TUNNEL_ID ?? null
};
fs.appendFileSync(logPath, JSON.stringify(record) + "\n");
process.exit(Number(process.env.FAKE_TUNNEL_EXIT_CODE ?? "0"));
