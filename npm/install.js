#!/usr/bin/env node
// Downloads the pre-built scaffold-pocket binary from GitHub releases.
// Only supports macOS (darwin) since iPhone Mirroring is a macOS feature.

const https = require("https");
const crypto = require("crypto");
const fs = require("fs");
const path = require("path");
const { execSync } = require("child_process");

const VERSION = "0.1.0";
const REPO = "aidan-liu/scaffold-pocket";
const BINARY = "scaffold-pocket";

function main() {
  if (process.platform !== "darwin") {
    console.error(
      "scaffold-pocket only supports macOS (requires iPhone Mirroring)"
    );
    process.exit(1);
  }

  if (process.arch !== "arm64") {
    console.error(
      "scaffold-pocket ships a pre-built binary for Apple Silicon only. " +
        "On an Intel Mac, build from source: https://github.com/aidan-liu/scaffold-pocket/blob/main/docs/install.md"
    );
    process.exit(1);
  }

  const arch = "arm64";
  const tarball = `${BINARY}-darwin-${arch}.tar.gz`;
  const url = `https://github.com/${REPO}/releases/download/v${VERSION}/${tarball}`;
  const binDir = path.join(__dirname, "bin");
  const nativeBin = path.join(binDir, "scaffold-pocket-native");

  // Skip if already downloaded
  if (fs.existsSync(nativeBin)) {
    return;
  }

  fs.mkdirSync(binDir, { recursive: true });

  const tmpFile = path.join(binDir, tarball);

  console.log(`Downloading ${BINARY} v${VERSION} (darwin-${arch})...`);

  // Save the JS wrapper before tar extraction (the tarball contains a native
  // binary with the same name that would overwrite it)
  const jsWrapper = path.join(binDir, "scaffold-pocket");
  const jsWrapperBackup = path.join(binDir, "scaffold-pocket.js.bak");
  if (fs.existsSync(jsWrapper)) {
    fs.copyFileSync(jsWrapper, jsWrapperBackup);
  }

  download(url, tmpFile, () => {
    verifyChecksum(tarball, tmpFile, () => {
    // Extract scaffold-pocket binary
    execSync(`tar xzf "${tmpFile}" -C "${binDir}"`, { stdio: "inherit" });

    // Rename native binary to -native to avoid conflicting with the JS wrapper
    fs.renameSync(path.join(binDir, "scaffold-pocket"), nativeBin);
    fs.chmodSync(nativeBin, 0o755);

    // Restore the JS wrapper that tar extraction overwrote
    if (fs.existsSync(jsWrapperBackup)) {
      fs.copyFileSync(jsWrapperBackup, jsWrapper);
      fs.chmodSync(jsWrapper, 0o755);
      fs.unlinkSync(jsWrapperBackup);
    }

    fs.unlinkSync(tmpFile);
    console.log(`Installed binaries to ${binDir}`);
    });
  });
}

function verifyChecksum(tarball, filePath, cb) {
  const checksumsUrl = `https://github.com/${REPO}/releases/download/v${VERSION}/SHA256SUMS`;
  const checksumsFile = filePath + ".sha256";

  download(checksumsUrl, checksumsFile, () => {
    const checksums = fs.readFileSync(checksumsFile, "utf8");
    fs.unlinkSync(checksumsFile);

    const expectedHash = checksums
      .split("\n")
      .map((line) => line.trim())
      .filter((line) => line.endsWith(tarball))
      .map((line) => line.split(/\s+/)[0])[0];

    if (!expectedHash) {
      console.error(
        `No checksum found for ${tarball} in SHA256SUMS — refusing to install an unverified binary.`
      );
      console.error(
        "Install from source instead: https://github.com/" + REPO
      );
      fs.unlinkSync(filePath);
      process.exit(1);
    }

    const fileBuffer = fs.readFileSync(filePath);
    const actualHash = crypto
      .createHash("sha256")
      .update(fileBuffer)
      .digest("hex");

    if (actualHash !== expectedHash) {
      console.error(
        `Checksum mismatch for ${tarball}:\n  expected: ${expectedHash}\n  got:      ${actualHash}`
      );
      console.error(
        "Install from source instead: https://github.com/" + REPO
      );
      fs.unlinkSync(filePath);
      process.exit(1);
    }

    console.log(`Checksum verified: ${tarball}`);
    cb();
  });
}

function download(url, dest, cb) {
  const file = fs.createWriteStream(dest);
  https
    .get(url, (res) => {
      // Follow redirects (GitHub releases redirect to S3)
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location) {
        file.close();
        fs.unlinkSync(dest);
        download(res.headers.location, dest, cb);
        return;
      }
      if (res.statusCode !== 200) {
        file.close();
        fs.unlinkSync(dest);
        console.error(`Download failed: HTTP ${res.statusCode}`);
        console.error(
          "Install from source instead: https://github.com/" + REPO
        );
        process.exit(1);
      }
      res.pipe(file);
      file.on("finish", () => {
        file.close(cb);
      });
    })
    .on("error", (err) => {
      fs.unlinkSync(dest);
      console.error(`Download failed: ${err.message}`);
      process.exit(1);
    });
}

main();
