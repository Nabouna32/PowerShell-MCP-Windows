import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import test from "node:test";
import {
  compareVersions,
  readCiNodeMajors,
  renderComponentSummary,
  selectNodeLtsVersions,
  selectPowerShellVersions,
  updateTunnelClientManifest
} from "../scripts/component-version-monitor.mjs";

const currentTunnelClient = {
  tag: "v0.0.22",
  version: "0.0.22",
  releaseUrl: "https://github.com/openai/tunnel-client/releases/tag/v0.0.22",
  assets: {
    amd64: {
      fileName: "tunnel-client-v0.0.22-windows-amd64.zip",
      url: "https://github.com/openai/tunnel-client/releases/download/v0.0.22/tunnel-client-v0.0.22-windows-amd64.zip",
      sha256: "a".repeat(64)
    },
    arm64: {
      fileName: "tunnel-client-v0.0.22-windows-arm64.zip",
      url: "https://github.com/openai/tunnel-client/releases/download/v0.0.22/tunnel-client-v0.0.22-windows-arm64.zip",
      sha256: "b".repeat(64)
    }
  }
};

function createTunnelRelease(tag, digests) {
  return {
    tag_name: tag,
    draft: false,
    prerelease: false,
    assets: ["amd64", "arm64"].map((architecture) => {
      const fileName = `tunnel-client-${tag}-windows-${architecture}.zip`;
      return {
        name: fileName,
        browser_download_url: `https://github.com/openai/tunnel-client/releases/download/${tag}/${fileName}`,
        digest: `sha256:${digests[architecture]}`
      };
    })
  };
}

test("compareVersions compare les versions sémantiques", () => {
  assert.equal(compareVersions("v7.6.10", "7.6.9"), 1);
  assert.equal(compareVersions("22.23.5", "v22.23.5"), 0);
});

test("selectNodeLtsVersions retient uniquement les lignes LTS actives et leur dernier correctif", () => {
  const schedule = {
    v20: { lts: "2023-10-24", end: "2026-04-30" },
    v22: { lts: "2024-10-29", end: "2027-04-30" },
    v24: { lts: "2025-10-28", end: "2028-04-30" },
    v26: { lts: "2026-10-28", end: "2029-04-30" },
    v28: { lts: "2027-10-26", end: "2030-04-30" }
  };
  const index = [
    { version: "v22.23.5", lts: "Jod" },
    { version: "v22.22.0", lts: "Jod" },
    { version: "v24.23.0", lts: "Krypton" },
    { version: "v26.14.0", lts: "Iron" },
    { version: "v28.0.0", lts: false }
  ];

  assert.deepEqual(selectNodeLtsVersions(schedule, index, "2026-12-06"), {
    ltsMajors: [22, 24, 26],
    latestLtsVersions: [
      { major: 22, version: "22.23.5" },
      { major: 24, version: "24.23.0" },
      { major: 26, version: "26.14.0" }
    ]
  });
});

test("selectPowerShellVersions suit les séries LTS et stable et signale une nouvelle série", () => {
  const releases = [
    { tag_name: "v7.6.9", draft: false, prerelease: false },
    { tag_name: "v7.6.10", draft: false, prerelease: false },
    { tag_name: "v7.7.0", draft: false, prerelease: false },
    { tag_name: "v7.7.1", draft: false, prerelease: false },
    { tag_name: "v7.8.0", draft: false, prerelease: false },
    { tag_name: "v7.9.0-preview.1", draft: false, prerelease: true }
  ];
  const result = selectPowerShellVersions(releases, {
    lts: { series: "7.6", version: "7.6.9" },
    stable: { series: "7.7", version: "7.7.0" }
  });

  assert.equal(result.lts.version, "7.6.10");
  assert.equal(result.stable.version, "7.7.1");
  assert.deepEqual(result.candidateSeries, ["7.8"]);
});

test("updateTunnelClientManifest conserve les hashes épinglés si la release est inchangée", async () => {
  const release = createTunnelRelease("v0.0.22", {
    amd64: "a".repeat(64),
    arm64: "b".repeat(64)
  });
  const result = await updateTunnelClientManifest(currentTunnelClient, release, async () => {
    throw new Error("Aucun téléchargement ne doit être effectué pour une version inchangée.");
  });

  assert.equal(result.tag, "v0.0.22");
  assert.equal(result.assets.amd64.sha256, "a".repeat(64));
});

test("updateTunnelClientManifest calcule et vérifie les hashes des nouveaux assets", async () => {
  const buffers = {
    amd64: Buffer.from("archive amd64"),
    arm64: Buffer.from("archive arm64")
  };
  const digests = Object.fromEntries(Object.entries(buffers).map(([architecture, bytes]) => [
    architecture,
    createHash("sha256").update(bytes).digest("hex")
  ]));
  const release = createTunnelRelease("v0.0.23", digests);
  const urls = new Map(Object.entries(buffers).map(([architecture, bytes]) => [
    `https://github.com/openai/tunnel-client/releases/download/v0.0.23/tunnel-client-v0.0.23-windows-${architecture}.zip`,
    bytes
  ]));

  const result = await updateTunnelClientManifest(currentTunnelClient, release, async (url) => {
    const bytes = urls.get(url);
    assert.ok(bytes);
    return new Response(bytes, { status: 200 });
  });

  assert.equal(result.tag, "v0.0.23");
  assert.equal(result.assets.amd64.sha256, digests.amd64);
  assert.equal(result.assets.arm64.sha256, digests.arm64);
});

test("updateTunnelClientManifest refuse une release antérieure au manifeste", async () => {
  const olderRelease = createTunnelRelease("v0.0.21", {
    amd64: "a".repeat(64),
    arm64: "b".repeat(64)
  });
  await assert.rejects(
    updateTunnelClientManifest(currentTunnelClient, olderRelease, fetch),
    /antérieure à la version épinglée/
  );
});

test("updateTunnelClientManifest refuse un asset absent ou un hash incohérent", async () => {
  const missingAssetRelease = {
    tag_name: "v0.0.23",
    draft: false,
    prerelease: false,
    assets: []
  };
  await assert.rejects(
    updateTunnelClientManifest(currentTunnelClient, missingAssetRelease, fetch),
    /Un seul asset officiel est attendu/
  );

  const duplicateAssetRelease = createTunnelRelease("v0.0.23", {
    amd64: "c".repeat(64),
    arm64: "d".repeat(64)
  });
  duplicateAssetRelease.assets.push({ ...duplicateAssetRelease.assets[0] });
  await assert.rejects(
    updateTunnelClientManifest(currentTunnelClient, duplicateAssetRelease, fetch),
    /Un seul asset officiel est attendu/
  );

  const bytes = Buffer.from("archive incorrecte");
  const incorrectRelease = createTunnelRelease("v0.0.23", {
    amd64: "c".repeat(64),
    arm64: "d".repeat(64)
  });
  await assert.rejects(
    updateTunnelClientManifest(currentTunnelClient, incorrectRelease, async () => new Response(bytes, { status: 200 })),
    /ne correspond pas au digest GitHub/
  );
});

test("readCiNodeMajors compare les lignes testées et signale les LTS manquantes", () => {
  const ciWorkflow = "node-version: 22\nnode-version: 24\n";
  assert.deepEqual(readCiNodeMajors(ciWorkflow), [22, 24]);

  const manifest = {
    tunnelClient: { tag: "v0.0.22" },
    node: {
      ltsMajors: [22, 24, 26],
      latestLtsVersions: [
        { major: 22, version: "22.23.5" },
        { major: 24, version: "24.23.0" },
        { major: 26, version: "26.14.0" }
      ]
    },
    powershell: {
      lts: { version: "7.6.10", series: "7.6" },
      stable: { version: "7.7.0", series: "7.7" },
      candidateSeries: []
    }
  };

  const summary = renderComponentSummary(manifest, ciWorkflow, false);
  assert.match(summary, /#38/);
  assert.match(summary, /Aucune modification de version détectée/);
});
