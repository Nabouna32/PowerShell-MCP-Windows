import { createHash } from "node:crypto";

const tunnelRepository = "openai/tunnel-client";
const nodeScheduleUrl = "https://raw.githubusercontent.com/nodejs/Release/main/schedule.json";
const nodeIndexUrl = "https://nodejs.org/dist/index.json";

function assertCondition(condition, message) {
  if (!condition) {
    throw new Error(message);
  }
}

export function parseVersion(value) {
  assertCondition(typeof value === "string", "Une version doit être une chaîne.");
  const match = /^v?(\d+)\.(\d+)\.(\d+)$/.exec(value);
  assertCondition(match !== null, `Version sémantique invalide : ${value}`);
  return match.slice(1).map(Number);
}

export function compareVersions(left, right) {
  const leftParts = parseVersion(left);
  const rightParts = parseVersion(right);
  for (let index = 0; index < 3; index += 1) {
    if (leftParts[index] !== rightParts[index]) {
      return leftParts[index] - rightParts[index];
    }
  }
  return 0;
}

function normalizeGitHubDigest(value) {
  assertCondition(typeof value === "string" && /^sha256:[a-f0-9]{64}$/i.test(value), "Le digest SHA-256 GitHub est absent ou invalide.");
  return value.slice("sha256:".length).toLowerCase();
}

async function fetchJson(fetchImpl, url, headers) {
  const response = await fetchImpl(url, { headers });
  assertCondition(response.ok, `Échec HTTP ${response.status} pendant la lecture de ${url}`);
  return response.json();
}

export function selectNodeLtsVersions(schedule, index, today) {
  assertCondition(schedule !== null && typeof schedule === "object", "Le calendrier Node.js est invalide.");
  assertCondition(Array.isArray(index), "L'index des versions Node.js est invalide.");
  assertCondition(/^\d{4}-\d{2}-\d{2}$/.test(today), "La date de référence Node.js est invalide.");

  const ltsMajors = Object.entries(schedule)
    .filter(([key, line]) => {
      const match = /^v(\d+)$/.exec(key);
      return match !== null && typeof line.lts === "string" && typeof line.end === "string"
        && line.lts <= today && line.end >= today;
    })
    .map(([key]) => Number(key.slice(1)))
    .sort((left, right) => left - right);

  assertCondition(ltsMajors.length > 0, "Aucune ligne LTS Node.js active n'a été trouvée.");

  const latestLtsVersions = ltsMajors.map((major) => {
    const candidates = index.filter((entry) => {
      if (typeof entry.version !== "string") {
        return false;
      }
      if (!entry.lts) {
        return false;
      }
      return parseVersion(entry.version)[0] === major;
    });

    assertCondition(candidates.length > 0, `Aucune version Node.js publiée pour la ligne LTS ${major}.`);
    const latest = candidates.reduce((current, candidate) => (
      compareVersions(candidate.version, current.version) > 0 ? candidate : current
    ));

    return { major, version: latest.version.replace(/^v/, "") };
  });

  return { ltsMajors, latestLtsVersions };
}

export async function updateTunnelClientManifest(currentTunnelClient, release, fetchImpl) {
  assertCondition(release !== null && typeof release === "object", "La release du client tunnel est invalide.");
  assertCondition(release.draft === false && release.prerelease === false, "La release du client tunnel est une préversion ou un brouillon.");
  assertCondition(typeof release.tag_name === "string" && /^v\d+\.\d+\.\d+$/.test(release.tag_name), "Le tag de release du client tunnel est invalide.");
  assertCondition(Array.isArray(release.assets), "La liste des assets du client tunnel est invalide.");

  const tag = release.tag_name;
  assertCondition(compareVersions(tag, currentTunnelClient.tag) >= 0, "La release tunnel détectée est antérieure à la version épinglée.");
  const releaseUrl = `https://github.com/${tunnelRepository}/releases/tag/${tag}`;
  const assets = {};

  for (const architecture of ["amd64", "arm64"]) {
    const fileName = `tunnel-client-${tag}-windows-${architecture}.zip`;
    const matchingAssets = release.assets.filter((candidate) => candidate.name === fileName);
    assertCondition(matchingAssets.length === 1, `Un seul asset officiel est attendu pour ${fileName}.`);
    const asset = matchingAssets[0];

    const url = `https://github.com/${tunnelRepository}/releases/download/${tag}/${fileName}`;
    assertCondition(asset.browser_download_url === url, `URL officielle inattendue pour ${fileName}`);
    const apiDigest = normalizeGitHubDigest(asset.digest);
    let sha256 = apiDigest;

    if (tag === currentTunnelClient.tag) {
      const pinnedAsset = currentTunnelClient.assets[architecture];
      assertCondition(pinnedAsset !== undefined && typeof pinnedAsset.sha256 === "string" && /^[a-f0-9]{64}$/i.test(pinnedAsset.sha256), `Empreinte locale absente ou invalide pour ${architecture}.`);
      assertCondition(pinnedAsset.sha256.toLowerCase() === apiDigest, `Le digest de la release ${tag} ne correspond plus au manifeste pour ${architecture}.`);
    } else {
      const response = await fetchImpl(url);
      assertCondition(response.ok, `Échec HTTP ${response.status} pendant le téléchargement de ${fileName}`);
      const bytes = Buffer.from(await response.arrayBuffer());
      const downloadedDigest = createHash("sha256").update(bytes).digest("hex");
      assertCondition(downloadedDigest === apiDigest, `Le SHA-256 téléchargé ne correspond pas au digest GitHub pour ${fileName}.`);
      sha256 = downloadedDigest;
    }

    assets[architecture] = { fileName, url, sha256 };
  }

  return {
    tag,
    version: tag.slice(1),
    releaseUrl,
    assets
  };
}

export async function collectComponentVersions({ manifest, fetchImpl, today, githubToken }) {
  assertCondition(manifest !== null && typeof manifest === "object" && manifest.schemaVersion === 1, "Le schéma du manifeste de versions est invalide.");
  assertCondition(typeof fetchImpl === "function", "La fonction de récupération réseau est absente.");
  assertCondition(typeof today === "string", "La date de surveillance est absente.");

  const githubHeaders = {
    Accept: "application/vnd.github+json",
    "X-GitHub-Api-Version": "2022-11-28",
    "User-Agent": "PowerShell-MCP-Windows-component-monitor"
  };
  if (typeof githubToken === "string" && githubToken.length > 0) {
    githubHeaders.Authorization = `Bearer ${githubToken}`;
  }

  const [tunnelRelease, nodeSchedule, nodeIndex] = await Promise.all([
    fetchJson(fetchImpl, `https://api.github.com/repos/${tunnelRepository}/releases/latest`, githubHeaders),
    fetchJson(fetchImpl, nodeScheduleUrl, {}),
    fetchJson(fetchImpl, nodeIndexUrl, {})
  ]);

  const tunnelClient = await updateTunnelClientManifest(manifest.tunnelClient, tunnelRelease, fetchImpl);
  const node = selectNodeLtsVersions(nodeSchedule, nodeIndex, today);
  for (const currentLine of manifest.node.latestLtsVersions) {
    const nextLine = node.latestLtsVersions.find((entry) => entry.major === currentLine.major);
    if (nextLine !== undefined) {
      assertCondition(compareVersions(nextLine.version, currentLine.version) >= 0, `La version Node.js ${currentLine.major} détectée est antérieure au manifeste.`);
    }
  }

  return {
    ...manifest,
    tunnelClient,
    node
  };
}

export function readCiNodeMajors(ciWorkflowContent) {
  assertCondition(typeof ciWorkflowContent === "string", "Le workflow CI est absent.");
  const majors = [...ciWorkflowContent.matchAll(/node-version:\s*["']?(\d+)/g)]
    .map((match) => Number(match[1]));
  const uniqueMajors = [...new Set(majors)].sort((left, right) => left - right);
  assertCondition(uniqueMajors.length > 0, "Aucune version majeure Node.js n'est déclarée dans la CI.");
  return uniqueMajors;
}

export function renderComponentSummary(manifest, ciWorkflowContent, changed) {
  const ciMajors = readCiNodeMajors(ciWorkflowContent);
  const supportedMajors = manifest.node.ltsMajors;
  const matrixMatches = supportedMajors.length === ciMajors.length
    && supportedMajors.every((major, index) => major === ciMajors[index]);
  const nodeVersions = manifest.node.latestLtsVersions
    .map((entry) => `Node.js ${entry.major} : ${entry.version}`)
    .join("  \n");

  return [
    "## Surveillance hebdomadaire des composants",
    "",
    `- Client tunnel : ${manifest.tunnelClient.tag}`,
    `- Lignes LTS Node.js prises en charge : ${supportedMajors.join(", ")}`,
    `- Versions Node.js CI : ${ciMajors.join(", ")}`,
    "",
    nodeVersions,
    "",
    matrixMatches
      ? "Les versions testées par la CI couvrent toutes les lignes LTS Node.js actives."
      : "⚠️ La CI ne couvre pas toutes les lignes LTS actives. Arbitrage humain requis (#38) : https://github.com/Nabouna32/PowerShell-MCP-Windows/issues/38",
    "",
    changed
      ? "De nouvelles versions ou empreintes ont été détectées : une PR de maintenance sera créée ou actualisée."
      : "Aucune modification de version détectée. Aucune PR de maintenance nécessaire.",
    "",
    "Aucune mise à jour automatique n'est appliquée sur le PC. Aucune PR n'est fusionnée automatiquement."
  ].join("\n");
}
