import { appendFileSync, readFileSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { collectComponentVersions, renderComponentSummary } from "./component-version-monitor.mjs";

const manifestPath = fileURLToPath(new URL("./component-versions.json", import.meta.url));
const ciWorkflowPath = fileURLToPath(new URL("../.github/workflows/ci.yml", import.meta.url));
const currentManifestContent = readFileSync(manifestPath, "utf8");
const currentManifest = JSON.parse(currentManifestContent);
const ciWorkflowContent = readFileSync(ciWorkflowPath, "utf8");

const updatedManifest = await collectComponentVersions({
  manifest: currentManifest,
  fetchImpl: fetch,
  today: new Date().toISOString().slice(0, 10),
  githubToken: process.env.GITHUB_TOKEN
});

const updatedManifestContent = `${JSON.stringify(updatedManifest, null, 2)}\n`;
const changed = updatedManifestContent !== currentManifestContent;
if (changed) {
  writeFileSync(manifestPath, updatedManifestContent, "utf8");
}

const summary = renderComponentSummary(updatedManifest, ciWorkflowContent, changed);
console.log(summary);
if (process.env.GITHUB_STEP_SUMMARY) {
  appendFileSync(process.env.GITHUB_STEP_SUMMARY, `${summary}\n`, "utf8");
}
