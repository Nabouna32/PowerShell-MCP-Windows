import { spawnSync } from "node:child_process";
import { readdir } from "node:fs/promises";
import path from "node:path";
import { fileURLToPath } from "node:url";

const projectRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const roots = ["src", "test", "fixtures", "scripts"];

async function collectJavaScriptFiles(directory) {
  const entries = await readdir(directory, { withFileTypes: true });
  const files = [];

  for (const entry of entries) {
    const filePath = path.join(directory, entry.name);
    if (entry.isDirectory()) {
      files.push(...await collectJavaScriptFiles(filePath));
    } else if (entry.isFile() && path.extname(entry.name) === ".mjs") {
      files.push(filePath);
    }
  }

  return files;
}

const groups = await Promise.all(
  roots.map((root) => collectJavaScriptFiles(path.join(projectRoot, root)))
);
const files = groups.flat().sort();

if (files.length === 0) {
  throw new Error("Aucun fichier JavaScript .mjs n'a été trouvé dans les répertoires contrôlés.");
}

for (const file of files) {
  const result = spawnSync(process.execPath, ["--check", file], {
    encoding: "utf8",
    windowsHide: true
  });

  if (result.error) {
    throw new Error("Impossible de vérifier " + path.relative(projectRoot, file) + " : " + result.error.message);
  }

  if (result.status !== 0) {
    if (result.stdout) process.stderr.write(result.stdout);
    if (result.stderr) process.stderr.write(result.stderr);
    if (result.status === null) process.exitCode = 1;
    else process.exitCode = result.status;
    break;
  }
}

if (process.exitCode === undefined) {
  process.stdout.write("Syntaxe JavaScript vérifiée : " + files.length + " fichier(s).\n");
}
