#!/usr/bin/env node
"use strict";

/*
 * Reproducible Yul build driver for MultiSignatureWallet.yul.
 *
 * This is a wrapper around the pinned Solidity 0.5.8 solc-js compiler,
 * not a newly implemented compiler. It intentionally does not claim to
 * reproduce the historical 311-byte artifact until the output is compared.
 */

const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
const solc = require("solc");

const ROOT = path.resolve(__dirname, "..");
const SOURCE = path.join(ROOT, "MultiSignatureWallet.yul");
const OUT = path.join(ROOT, ".build", "yul");
fs.mkdirSync(OUT, { recursive: true });
const EXPECTED_VERSION = "0.5.8+commit.23d335f2";

function sha256(data) {
  return crypto.createHash("sha256").update(data).digest("hex");
}

function writeFile(name, data) {
  fs.writeFileSync(path.join(OUT, name), data);
}

function fail(message) {
  process.stderr.write("BUILD REJECTED: " + message + "\n");
  process.exit(1);
}

if (!fs.existsSync(SOURCE)) fail("missing source: MultiSignatureWallet.yul");

const actualVersion = solc.version();
if (!actualVersion || !actualVersion.startsWith(EXPECTED_VERSION)) {
  fail("compiler version mismatch; expected " + EXPECTED_VERSION +
       ", received " + String(actualVersion));
}

const sourceBytes = fs.readFileSync(SOURCE);
const sourceText = sourceBytes.toString("utf8");
const compilerPayloadPath = require.resolve("solc/soljson.js");
const compilerPayload = fs.readFileSync(compilerPayloadPath);

const input = {
  language: "Yul",
  sources: {
    "MultiSignatureWallet.yul": { content: sourceText }
  },
  settings: {
    // Historical optimizer settings are not established. This initial
    // provenance build deliberately disables optimization and records it.
    optimizer: { enabled: false },
    outputSelection: {
      "*": {
        "*": [
          "evm.bytecode.object",
          "evm.deployedBytecode.object",
          "evm.assembly"
        ],
        "": ["ast"]
      }
    }
  }
};

const inputText = JSON.stringify(input, null, 2) + "\\n";
writeFile("compiler-input.json", inputText);

let output;
try {
  output = JSON.parse(solc.compile(JSON.stringify(input)));
} catch (error) {
  fail("compiler API threw: " + (error && error.message ? error.message : error));
}

const outputText = JSON.stringify(output, null, 2) + "\\n";
writeFile("compiler-output.json", outputText);

const diagnostics = Array.isArray(output.errors) ? output.errors : [];
const fatal = diagnostics.filter(item => item.severity === "error");
if (fatal.length) {
  writeFile("compiler-output.json", JSON.stringify(output, null, 2) + "\n");
  fail("compiler reported " + fatal.length + " error(s); see compiler-output.json");
}

const candidates = [];
const contracts = output.contracts || {};
for (const sourceName of Object.keys(contracts)) {
  const sourceContracts = contracts[sourceName] || {};
  for (const contractName of Object.keys(sourceContracts)) {
    const evm = sourceContracts[contractName].evm || {};
    const creation = evm.bytecode && evm.bytecode.object;
    const runtime = evm.deployedBytecode && evm.deployedBytecode.object;
    if (typeof creation === "string" && creation.length > 0) {
      candidates.push({
        sourceName,
        contractName,
        creation,
        runtime: typeof runtime === "string" ? runtime : ""
      });
    }
  }
}

if (candidates.length !== 1) {
  writeFile("compiler-output.json", JSON.stringify(output, null, 2) + "\n");
  fail("expected exactly one Yul bytecode object; found " + candidates.length +
       ". Inspect compiler-output.json before changing extraction logic.");
}

const artifact = candidates[0];
const normalizeHex = value => value.startsWith("0x") ? value.slice(2) : value;
const creationHex = normalizeHex(artifact.creation);
const runtimeHex = normalizeHex(artifact.runtime);

if (!/^(?:[0-9a-fA-F]{2})+$/.test(creationHex)) {
  fail("compiler returned malformed creation bytecode");
}
if (runtimeHex && !/^(?:[0-9a-fA-F]{2})+$/.test(runtimeHex)) {
  fail("compiler returned malformed runtime bytecode");
}

fs.mkdirSync(OUT, { recursive: true });
writeFile("creation-bytecode.hex", creationHex.toLowerCase() + "\n");
if (runtimeHex) writeFile("runtime-bytecode.hex", runtimeHex.toLowerCase() + "\n");
writeFile("compiler-input.json", JSON.stringify(input, null, 2) + "\n");
writeFile("compiler-output.json", JSON.stringify(output, null, 2) + "\n");

const runId = new Date().toISOString().replace(/[:.]/g, "-") +
              "-" + crypto.randomBytes(6).toString("hex");
const manifest = {
  schema: "asisbusiness.yul-build-manifest.v1",
  run_id: runId,
  status: "PROGRAM_OUTPUT",
  source: {
    path: "MultiSignatureWallet.yul",
    sha256: sha256(sourceBytes)
  },
  compiler: {
    package: "solc",
    version: actualVersion,
    expected_release: EXPECTED_VERSION,
    payload_path_relative: path.relative(ROOT, compilerPayloadPath),
    payload_sha256: sha256(compilerPayload)
  },
  settings: {
    language: "Yul",
    optimizer_enabled: false,
    evm_version: "not explicitly set; compiler 0.5.8 Yul mode documentation describes EVM 1.0 as the supported target"
  },
  compiler_input_sha256: sha256(Buffer.from(inputText, "utf8")),
  output: {
    source_name: artifact.sourceName,
    object_name: artifact.contractName,
    creation_bytecode_bytes: creationHex.length / 2,
    creation_bytecode_sha256: sha256(Buffer.from(creationHex, "hex")),
    runtime_bytecode_bytes: runtimeHex ? runtimeHex.length / 2 : null,
    runtime_bytecode_sha256: runtimeHex ? sha256(Buffer.from(runtimeHex, "hex")) : null,
    compiler_output_sha256: sha256(Buffer.from(outputText, "utf8"))
  },
  diagnostics: diagnostics.map(item => ({
    severity: item.severity,
    type: item.type,
    message: item.formattedMessage || item.message || ""
  })),
  limitations: [
    "This build has not been executed or validated by this repository change.",
    "The compiler version is a candidate based on the locked npm dependency, not proven historical provenance.",
    "Optimizer settings are explicit for this build but are not claimed to match historical settings.",
    "A successful build does not establish wallet security or production readiness."
  ]
};

writeFile("manifest.json", JSON.stringify(manifest, null, 2) + "\n");
process.stdout.write("YUL BUILD ARTIFACTS WRITTEN (not a security approval)\n");
process.stdout.write("compiler=" + actualVersion + "\n");
process.stdout.write("source_sha256=" + manifest.source.sha256 + "\n");
process.stdout.write("creation_bytes=" + manifest.output.creation_bytecode_bytes + "\n");
process.stdout.write("creation_sha256=" + manifest.output.creation_bytecode_sha256 + "\n");
process.stdout.write("manifest=.build/yul/manifest.json\n");
