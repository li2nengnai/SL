import test from "node:test";
import assert from "node:assert/strict";
import { createPrivateKey, createPublicKey, sign, verify } from "node:crypto";
import { writeFileSync, readFileSync, lstatSync, mkdtempSync, renameSync, unlinkSync, rmdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { resolve, join } from "node:path";

const publicVector = "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a";
// RFC 8032 public test seed (not production material).
const seed = "9d61b19deffd5a60ba844af492ec2cc4" + "4449c5697b326919703bac031cae7f60";
const signer = createPrivateKey({ key: Buffer.from("302e020100300506032b657004220420" + seed, "hex"), type: "pkcs8", format: "der" });
const verifier = createPublicKey(signer);
const magic = Buffer.from([0x53, 0x4c, 0x58, 0x55, 1, 0]);
const packet = (revision, density = "spacious", minimumBuild = 4) => Buffer.from(
  JSON.stringify({ format: "sl-experience-update", schema: 1, revision, minimumBuild, density }),
);
function signPacket(payload) {
  return Buffer.concat([magic, sign(null, Buffer.concat([magic, payload]), signer), payload]);
}
function readFixture(bytes, build = 4) {
  if (bytes.length < 71 || bytes.length > 4166 || !bytes.subarray(0, 6).equals(magic) ||
      !verify(null, Buffer.concat([magic, bytes.subarray(70)]), verifier, bytes.subarray(6, 70))) throw Error("integrity");
  const chars = bytes.subarray(70).toString("utf8");
  if (/[^\t\n\r\x20-\x7e]|\\/.test(chars)) throw Error("schema");
  const keyMatches = [...chars.matchAll(/"([^"]+)"\s*:/g)].map((m) => m[1]);
  if (keyMatches.length !== 5 || new Set(keyMatches).size !== 5) throw Error("schema");
  const value = JSON.parse(chars);
  if (value.format !== "sl-experience-update" || value.schema !== 1 ||
      !Number.isInteger(value.revision) || value.revision < 1 || value.revision > 999999 ||
      !Number.isInteger(value.minimumBuild) || value.minimumBuild < 1 ||
      !["standard", "spacious"].includes(value.density)) throw Error("schema");
  if (value.minimumBuild > build) throw Error("build");
  return value;
}

const v7 = signPacket(packet(7));
const v8 = signPacket(packet(8, "standard"));
const v6 = signPacket(packet(6, "standard"));
const conflict = signPacket(packet(7, "standard"));
const corrupt = Buffer.from(v7);
corrupt[corrupt.length - 1] ^= 1;
const duplicate = signPacket(Buffer.from(packet(7).toString().replace('"density":', '"d\\u0065nsity":"standard","density":')));
const future = signPacket(packet(9, "standard", 55));

const scratch = process.env.SL_HOT_TEST_FIXTURE_DIR;
if (scratch) {
  const d = resolve(scratch);
  if (!lstatSync(d).isDirectory() || lstatSync(d).isSymbolicLink()) throw Error("fixture directory");
  for (const [n, bytes] of Object.entries({ v6, v7, v8, conflict, corrupt, duplicate, future }))
    writeFileSync(join(d, n + ".slx"), bytes, { flag: "wx" });
}

test("public Ed25519 vector and scope prefix", () => {
  assert.equal(verifier.export({ type: "spki", format: "der" }).subarray(-32).toString("hex"), publicVector);
  assert.equal(sign(null, Buffer.alloc(0), signer).toString("hex"),
    "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155" +
    "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b");
  assert.deepEqual(readFixture(v7), { format: "sl-experience-update", schema: 1, revision: 7, minimumBuild: 4, density: "spacious" });
});
test("reject reframe, altered bytes, extra tail, overlong and truncated envelope", () => {
  for (const bytes of [corrupt, v7.subarray(0, 69), Buffer.concat([v7, Buffer.from("\n")]), signPacket(Buffer.alloc(4097))])
    assert.throws(() => readFixture(bytes), /integrity/);
});
test("independent verifier rejects signed bad schema and new build", () => {
  assert.throws(() => readFixture(duplicate), /schema/);
  assert.throws(() => readFixture(future), /build/);
});

// Independent reference state machine, not a replacement for the Swift/runtime suite.
function decide(state, envelope) {
  const next = readFixture(envelope);
  if (next.revision < state.signed) throw Error("old");
  if (next.revision === state.signed) {
    if (state.signedDensity !== next.density) throw Error("conflict");
    if (state.active.channel === "online" && state.active.revision === next.revision) return ["current", state];
    throw Error("used");
  }
  return ["apply", { ...state, signed: next.revision, signedDensity: next.density,
    previous: state.active, active: { channel: "online", revision: next.revision, density: next.density } }];
}
const local = { local: 90000, signed: 0, active: { channel: "local", revision: 90000, density: "standard" } };
test("high manual revision does not prevent signed release, identical retry becomes current", () => {
  const [status, next] = decide(local, v7);
  assert.equal(status, "apply");
  assert.equal(next.local, 90000);
  assert.deepEqual(next.active, { channel: "online", revision: 7, density: "spacious" });
  assert.equal(decide(next, v7)[0], "current");
});
test("restart/rollback retain signed watermark, stale and conflict never apply", () => {
  const [, next] = decide(local, v7);
  const rebooted = JSON.parse(JSON.stringify(next));
  const back = { ...rebooted, active: rebooted.previous, previous: null };
  assert.deepEqual(back.active, local.active);
  assert.throws(() => decide(back, v7), /used/);
  assert.throws(() => decide(back, v6), /old/);
  assert.throws(() => decide(back, conflict), /conflict/);
  assert.equal(decide(back, v8)[1].active.revision, 8);
});
test("injection-independent source and UI scope are fixed; no preset production configuration", () => {
  const gh = readFileSync("App/ExperienceContentGitHub.swift", "utf8");
  const ui = readFileSync("App/ExperienceContentOnlineView.swift", "utf8");
  const config = readFileSync("project.yml", "utf8");
  const panel = readFileSync("App/Panel.swift", "utf8");
  const settings = readFileSync("App/ExperienceUpdateView.swift", "utf8");
  assert.match(gh, /https:\/\/api\.github\.com\/repos\/li2nengnai\/SL\/contents\/ExperienceUpdates\/latest\.slx\?ref=main/);
  assert.match(gh, /completionHandler\(nil\)/);
  assert.match(gh, /kSecAttrAccessibleWhenUnlockedThisDeviceOnly/);
  assert.doesNotMatch(config, /SLContentGitHubClientID|SLContentSigningPublicKey/);
  assert.match(ui, /Button\("更新资料库间距"/);
  assert.match(ui, /let outcome = try await updates\.applyOnline\(\)/);
  assert.match(panel, /experienceUpdates\.density/);
  assert.match(settings, /var writesBlocked: Bool \{ onlineConfigured && cacheUnavailable \}/);
  assert.match(settings, /accessibilityIdentifier\("experience-import"\)\s*\.disabled\(updates\.writesBlocked\)/);
  assert.match(settings, /if let pending, !updates\.writesBlocked/);
  assert.match(settings, /if updates\.history\.previous != nil, !updates\.writesBlocked/);
  assert.match(ui, /重试清除本机授权/);
  assert.match(ui, /未能打开 GitHub 官方授权页面/);
});

test("noncanonical Base64 can denote the identical known test public key", () => {
  const canonical = Buffer.from(publicVector, "hex").toString("base64");
  const gh = readFileSync("App/ExperienceContentGitHub.swift", "utf8");
  assert.equal(canonical, "11qYAYKxCrfVS/7TyWQHOg7hcvPapiMlrwIaaPcHURo=");
  for (const end of ["o", "p", "q", "r"]) {
    assert.deepEqual(Buffer.from(canonical.slice(0,-2) + end + "=", "base64"), Buffer.from(publicVector, "hex"));
  }
  assert.match(gh, /let key = Data\(base64Encoded: base64\), key.count == 32, key != publicFixture/);
});
test("reference persisted intent survives failed deletion and blocks restores until retry", () => {
  const directory = mkdtempSync(join(tmpdir(), "sl-hot-r2-reference-"));
  const target = join(directory, "intent"), staging = join(directory, "write.tmp");
  let keychain = { mocked: true }, readCount = 0;
  function persist(value) { writeFileSync(staging, value, {flag:"wx"}); renameSync(staging, target); }
  function coldStart() { if (readFileSync(target, "utf8") !== "allowed-v1") return null; readCount++; return keychain; }
  function disconnect(denied) {
    persist("clear-before-reconnect-v1");
    if (denied) throw Error("Keychain unavailable");
    keychain = null;
    persist("signed-out-v1");
  }
  try {
    persist("allowed-v1");
    assert.deepEqual(coldStart(), { mocked: true });
    assert.throws(() => disconnect(true), /unavailable/);
    assert.deepEqual(keychain, { mocked: true });
    assert.equal(coldStart(), null);
    assert.equal(readCount, 1);
    disconnect(false);
    assert.equal(coldStart(), null);
    assert.equal(keychain, null);
    assert.equal(readFileSync(target, "utf8"), "signed-out-v1");
    const session = readFileSync("App/ExperienceContentSession.swift", "utf8");
    assert.ok(session.indexOf("try setIntent(.clearing)") < session.indexOf("try erase()"));
    assert.match(session, /case \.clearing: needsCleanup = true\s+case \.allowed: token = try restore\(\)/);
  } finally {
    unlinkSync(target);
    rmdirSync(directory);
  }
});
