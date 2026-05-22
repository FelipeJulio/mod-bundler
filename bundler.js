import fs from "node:fs";
import path from "node:path";
import readline from "node:readline";
import { execSync, spawn } from "node:child_process";

// --- Constants ---

const CONFIG_FILE = "bundler.config.json";
const PACKAGE_FILE = "package.json";
const FOMOD_FILE = "fomod.json";

// --- Terminal Utilities ---

const colors = {
  reset: "\x1b[0m",
  bold: "\x1b[1m",
  dim: "\x1b[2m",
  green: "\x1b[32m",
  yellow: "\x1b[33m",
  orange: "\x1b[38;5;208m",
  red: "\x1b[31m",
  cyan: "\x1b[36m",
  magenta: "\x1b[35m",
};

function link(filePath) {
  const abs = path.resolve(filePath);
  const url = `file:///${abs.replace(/\\/g, "/")}`;
  return `\x1b]8;;${url}\x1b\\${abs.replace(/\\/g, "/")}\x1b]8;;\x1b\\`;
}

const log = {
  info: (msg) => console.log(`${colors.cyan}[INFO]${colors.reset} ${msg}`),
  success: (msg) =>
    console.log(
      `${colors.green}[SUCCESS]${colors.reset} ${colors.bold}${msg}${colors.reset}`,
    ),
  warn: (msg) => console.log(`${colors.yellow}[WARN]${colors.reset} ${msg}`),
  error: (msg) =>
    console.error(
      `${colors.red}[ERROR]${colors.reset} ${colors.bold}${msg}${colors.reset}`,
    ),
  header: (title) =>
    console.log(
      `\n${colors.bold}${colors.magenta}=== ${title} ===${colors.reset}`,
    ),
  subheader: (msg) => console.log(`${colors.magenta}${msg}${colors.reset}`),
};

// --- Interactive Query Helper ---

function askQuestion(query) {
  const rl = readline.createInterface({
    input: process.stdin,
    output: process.stdout,
  });
  return new Promise((resolve) => {
    rl.question(
      `${colors.bold}${colors.cyan}?${colors.reset} ${query}`,
      (answer) => {
        rl.close();
        resolve(answer.trim().toLowerCase());
      },
    );
  });
}

// --- Assembly Comment Stripper ---

function stripAssemblyComments(asmSource) {
  const lines = asmSource.split(/\r?\n/);
  const out = [];

  for (const line of lines) {
    const trimmed = line.trim();

    if (trimmed === "") {
      out.push("");
      continue;
    }
    if (trimmed.startsWith(";")) continue;

    let inQuote = false;
    let quoteChar = "";
    let commentIndex = -1;

    for (let j = 0; j < line.length; j++) {
      const c = line[j];
      if ((c === '"' || c === "'") && line[j - 1] !== "\\") {
        if (!inQuote) {
          inQuote = true;
          quoteChar = c;
        } else if (c === quoteChar) {
          inQuote = false;
        }
      } else if (c === ";" && !inQuote) {
        commentIndex = j;
        break;
      }
    }

    if (commentIndex !== -1) {
      const codePart = line.slice(0, commentIndex).trimEnd();
      if (codePart.trim() !== "") out.push(codePart);
    } else {
      out.push(line);
    }
  }

  return out.join("\n");
}

// --- Lua Comment Stripper ---

function stripLuaComments(source, config = {}) {
  const stripLua = config.stripLuaComments !== false;
  const stripAsm = config.stripAssemblyComments !== false;

  let i = 0;
  let result = "";
  const len = source.length;

  while (i < len) {
    const char = source[i];

    if (char === '"' || char === "'") {
      const quote = char;
      result += quote;
      i++;
      while (i < len) {
        const c = source[i];
        if (c === "\\") {
          result += c + (source[i + 1] || "");
          i += 2;
        } else if (c === quote) {
          result += c;
          i++;
          break;
        } else {
          result += c;
          i++;
        }
      }
      continue;
    }

    const longBracketMatch = source.slice(i).match(/^\[(=*)\[/);
    if (longBracketMatch) {
      const equals = longBracketMatch[1];
      const startTag = `[${equals}[`;
      const endTag = `]${equals}]`;
      const startIndex = i + startTag.length;
      const endIndex = source.indexOf(endTag, startIndex);

      if (endIndex !== -1) {
        let content = source.slice(startIndex, endIndex);
        if (stripAsm) content = stripAssemblyComments(content);
        result += startTag + content + endTag;
        i = endIndex + endTag.length;
      } else {
        result += source.slice(i);
        break;
      }
      continue;
    }

    if (char === "-" && source[i + 1] === "-") {
      if (stripLua) {
        i += 2;
        const commentLongMatch = source.slice(i).match(/^\[(=*)\[/);
        if (commentLongMatch) {
          const equals = commentLongMatch[1];
          const endTag = `]${equals}]`;
          const closeIndex = source.indexOf(endTag, i);
          if (closeIndex !== -1) i = closeIndex + endTag.length;
          else break;
        } else {
          const lastNewline = result.lastIndexOf("\n");
          const linePrefix =
            lastNewline === -1 ? result : result.slice(lastNewline + 1);
          const isCommentOnlyLine = linePrefix.trim() === "";
          while (i < len && source[i] !== "\n" && source[i] !== "\r") i++;
          if (isCommentOnlyLine) {
            result = lastNewline === -1 ? "" : result.slice(0, lastNewline + 1);
            if (source[i] === "\r") i++;
            if (source[i] === "\n") i++;
          }
        }
        continue;
      }
    }

    result += char;
    i++;
  }

  result = result
    .replace(/\r\n/g, "\n")
    .split("\n")
    .map((line) => line.trimEnd())
    .join("\n");

  if (config.cleanEmptyLines !== false) {
    result = result.replace(/\n{3,}/g, "\n\n").trim();
  }

  return result;
}

// --- File Utilities ---

function ensureDir(dirPath) {
  if (!fs.existsSync(dirPath)) fs.mkdirSync(dirPath, { recursive: true });
}

function cleanDir(dirPath) {
  if (fs.existsSync(dirPath))
    fs.rmSync(dirPath, { recursive: true, force: true });
  ensureDir(dirPath);
}

function copyRecursive(src, dest) {
  if (!fs.existsSync(src)) return;
  fs.cpSync(src, dest, { recursive: true });
}

function splitByCommaResilient(str) {
  const result = [];
  let current = "";
  let inDoubleQuote = false;
  let inSingleQuote = false;

  for (let j = 0; j < str.length; j++) {
    const c = str[j];
    if (c === '"' && str[j - 1] !== "\\") {
      inDoubleQuote = !inDoubleQuote;
      current += c;
    } else if (c === "'" && str[j - 1] !== "\\") {
      inSingleQuote = !inSingleQuote;
      current += c;
    } else if (c === "," && !inDoubleQuote && !inSingleQuote) {
      result.push(current);
      current = "";
    } else {
      current += c;
    }
  }

  if (current) result.push(current);
  return result;
}

function collapseSimpleTables(code) {
  return code.replace(/\{([^{}]+)\}/g, (match, content) => {
    if (!content.includes("\n") && !content.includes("\r")) return match;
    const items = splitByCommaResilient(content)
      .map((item) => item.trim())
      .filter(Boolean);
    const collapsed = items.join(", ");
    return collapsed.length < 100 ? `{${collapsed}}` : match;
  });
}

// --- Config & Package Parsers ---

function readJsonFile(filePath) {
  if (!fs.existsSync(filePath)) {
    log.error(`File '${filePath}' not found.`);
    process.exit(1);
  }
  try {
    return JSON.parse(fs.readFileSync(filePath, "utf-8"));
  } catch (err) {
    log.error(`Malformed JSON in '${filePath}': ${err.message}`);
    process.exit(1);
  }
}

const readConfig = () => readJsonFile(CONFIG_FILE);
const readPackageJson = () => readJsonFile(PACKAGE_FILE);
const readFomodJson = () => readJsonFile(FOMOD_FILE);

// --- Lua Processing ---

function getAuthorName(fomod, pkg) {
  return fomod?.author || pkg?.author || "";
}

function processLuaFile(srcPath, destPath, minifyConfig, authorName) {
  try {
    let code = stripLuaComments(
      fs.readFileSync(srcPath, "utf-8"),
      minifyConfig,
    );
    code = collapseSimpleTables(code).trim();
    if (code.startsWith("-- Made by"))
      code = code.replace(/^-- Made by[^\r\n]*\r?\n?/, "").trim();
    code = `-- Made by ${authorName}\n\n` + code;
    ensureDir(path.dirname(destPath));
    fs.writeFileSync(destPath, code, "utf-8");
  } catch (err) {
    log.error(`Failed to process Lua file ${srcPath}: ${err.message}`);
  }
}

function processDirectory(srcDir, destDir, minifyConfig, authorName) {
  if (!fs.existsSync(srcDir)) return;
  for (const entry of fs.readdirSync(srcDir, { withFileTypes: true })) {
    const srcPath = path.join(srcDir, entry.name);
    const destPath = path.join(destDir, entry.name);
    if (entry.isDirectory()) {
      processDirectory(srcPath, destPath, minifyConfig, authorName);
    } else if (entry.name.endsWith(".lua")) {
      processLuaFile(srcPath, destPath, minifyConfig, authorName);
    } else {
      ensureDir(path.dirname(destPath));
      fs.copyFileSync(srcPath, destPath);
    }
  }
}

// --- FOMOD Generator ---

function replaceTagContent(xml, tagName, newContent, tokenFallback = null) {
  const tagRegex = new RegExp(
    `<${tagName}([^>]*)>([\\s\\S]*?)<\/${tagName}>`,
    "i",
  );
  if (tagRegex.test(xml))
    return xml.replace(tagRegex, `<${tagName}$1>${newContent}</${tagName}>`);
  if (tokenFallback) {
    const fallbackRegex = new RegExp(
      tokenFallback.replace(/[-\/\\^$*+?.()|[\]{}]/g, "\\$&"),
      "g",
    );
    if (fallbackRegex.test(xml)) return xml.replace(fallbackRegex, newContent);
  }
  return xml;
}

function generateFOMOD(pkg, fomod, hasX64, hasMods, outputDir) {
  const fomodDir = path.join(outputDir, "fomod");
  const modName = fomod.name || pkg.name;
  ensureDir(fomodDir);

  for (const f of ["fomod/Info.xml", "fomod/ModuleConfig.xml"]) {
    if (!fs.existsSync(f)) {
      log.error(`Missing required file: '${f}'.`);
      process.exit(1);
    }
  }
  const infoTemplate = fs.readFileSync("fomod/Info.xml", "utf-8");
  const configTemplate = fs.readFileSync("fomod/ModuleConfig.xml", "utf-8");

  if (!fomod.requiredInstallFiles?.length) {
    log.error(`'requiredInstallFiles' is required in ${FOMOD_FILE}.`);
    process.exit(1);
  }

  const categories = Array.isArray(fomod.categories)
    ? fomod.categories
    : fomod.categories
      ? [fomod.categories]
      : [];
  const groupsBlock = categories.length
    ? `<Groups>\n${categories.map((cat) => `\t\t<element>${cat}</element>`).join("\n")}\n\t</Groups>`
    : "";
  const website = fomod.nexusId
    ? `https://www.nexusmods.com/finalfantasy12/mods/${fomod.nexusId}`
    : fomod.website || "";

  let infoXml = infoTemplate;
  infoXml = replaceTagContent(infoXml, "Name", modName, "{name}");
  infoXml = replaceTagContent(
    infoXml,
    "Author",
    fomod.author || "",
    "{author}",
  );
  infoXml = replaceTagContent(
    infoXml,
    "Version",
    fomod.version || "",
    "{version}",
  );
  infoXml = replaceTagContent(infoXml, "Website", website, "{url}");
  infoXml = replaceTagContent(
    infoXml,
    "Description",
    fomod.description || "",
    "{description}",
  );

  if (infoXml.includes("{categories}")) {
    infoXml = infoXml.replace(
      /\t?\{categories\}/g,
      groupsBlock ? `\t${groupsBlock}` : "",
    );
  } else {
    infoXml = infoXml.replace(/<Groups>([\s\S]*?)<\/Groups>/i, groupsBlock);
  }

  const filesBlock = fomod.requiredInstallFiles
    .map(
      (f) =>
        `\t\t<folder source="${f.source}" destination="${f.destination}" />`,
    )
    .join("\n");

  let moduleConfigXml = configTemplate;
  moduleConfigXml = replaceTagContent(
    moduleConfigXml,
    "moduleName",
    modName,
    "{name}",
  );
  moduleConfigXml = replaceTagContent(
    moduleConfigXml,
    "requiredInstallFiles",
    `\n${filesBlock}\n\t`,
    "{files}",
  );

  fs.writeFileSync(path.join(fomodDir, "Info.xml"), infoXml, "utf-8");
  fs.writeFileSync(
    path.join(fomodDir, "ModuleConfig.xml"),
    moduleConfigXml,
    "utf-8",
  );
}

// --- Asset Compilation (shared between dev and dist) ---

function compileAssets(config, sanitizedName, outDir, authorName) {
  let hasX64 = false;
  let hasMods = false;

  const scriptsSrc = "src/scripts";
  if (fs.existsSync(scriptsSrc)) {
    const entries = fs
      .readdirSync(scriptsSrc)
      .filter(
        (f) =>
          /^app.*\.lua$/.test(f) &&
          fs.statSync(path.join(scriptsSrc, f)).isFile(),
      );
    for (const entry of entries) {
      const destName = entry.replace(/^app/, sanitizedName);
      processLuaFile(
        path.join(scriptsSrc, entry),
        path.join(outDir, "x64/scripts", destName),
        config.minify,
        authorName,
      );
      hasX64 = true;
    }
  }

  const modulesSrc = "src/scripts/modules";
  if (fs.existsSync(modulesSrc) && fs.readdirSync(modulesSrc).length > 0) {
    processDirectory(
      modulesSrc,
      path.join(outDir, "x64/scripts", sanitizedName),
      config.minify,
      authorName,
    );
    hasX64 = true;
  }

  const configSrc = "src/scripts/config";
  if (fs.existsSync(configSrc) && fs.readdirSync(configSrc).length > 0) {
    processDirectory(
      configSrc,
      path.join(outDir, "x64/scripts/config", sanitizedName),
      config.minify,
      authorName,
    );
    hasX64 = true;
  }

  const ff12DistSrc = "src/ff12data/dist";
  if (fs.existsSync(ff12DistSrc) && fs.readdirSync(ff12DistSrc).length > 0) {
    copyRecursive(ff12DistSrc, path.join(outDir, "mods/deploy/ff12data"));
    hasMods = true;
  }



  return { hasX64, hasMods };
}

// --- Sync Helper (dev mode) ---

function syncToTargets(result, devDir, gameTarget, mo2Target) {
  if (gameTarget) {
    ensureDir(gameTarget);
    if (result.hasX64)
      copyRecursive(path.join(devDir, "x64"), path.join(gameTarget, "x64"));
    if (result.hasMods)
      copyRecursive(path.join(devDir, "mods"), path.join(gameTarget, "mods"));
  }
  if (mo2Target) {
    cleanDir(mo2Target);
    if (result.hasX64)
      copyRecursive(path.join(devDir, "x64"), path.join(mo2Target, "x64"));
    if (result.hasMods)
      copyRecursive(path.join(devDir, "mods"), path.join(mo2Target, "mods"));
  }
}

// --- CLI Commands ---

async function initCommand() {
  const SEP = `${colors.dim}${"=".repeat(34)}${colors.reset}`;
  console.log(`\n${SEP}`);
  console.log(
    `${colors.bold}${colors.cyan}Mod Bundler: New Project${colors.reset}`,
  );
  console.log(`${SEP}\n`);

  try {
    if (fs.existsSync("src")) {
      const overwrite = await askQuestion(
        "A source folder already exists. Do you want to overwrite it? This will delete everything (y/n): ",
      );
      if (overwrite !== "y") {
        log.warn("Initialization aborted.");
        return;
      }
      cleanDir("src");
    }

    let authorName = "";
    if (fs.existsSync(FOMOD_FILE)) authorName = readFomodJson().author || "";
    if (!authorName && fs.existsSync(PACKAGE_FILE))
      authorName = readPackageJson().author || "";
    if (!authorName) {
      authorName = await askQuestion("Author name: ");
    }

    const wantsScripts =
      (await askQuestion("Will there be a scripts folder? (y/n): ")) === "y";
    if (wantsScripts) {
      ensureDir("src/scripts");
      log.info(`Created directory: ${link("src/scripts")}`);

      const appFile = "src/scripts/app.lua";
      if (!fs.existsSync(appFile)) {
        fs.writeFileSync(
          appFile,
          `-- Made by ${authorName}\n\nprint("Hello world!")\n`,
          "utf-8",
        );
        log.info(`Created default entry script: ${link(appFile)}`);
      }

      if (
        (await askQuestion("Will there be a modules folder? (y/n): ")) === "y"
      ) {
        ensureDir("src/scripts/modules");
        log.info(`Created directory: ${link("src/scripts/modules")}`);
      }
    }

    if ((await askQuestion("Will there be a config folder? (y/n): ")) === "y") {
      ensureDir("src/scripts/config");
      log.info(`Created directory: ${link("src/scripts/config")}`);
    }

    const wantsFF12Data =
      (await askQuestion("Will there be a ff12data folder? (y/n): ")) === "y";
    if (wantsFF12Data) {
      ensureDir("src/ff12data/src");
      ensureDir("src/ff12data/dist");
      log.info(`Created directory: ${link("src/ff12data")} with src and dist`);
    }

    if (!fs.existsSync(FOMOD_FILE)) {
      const fomodName = await askQuestion("Mod name: ");
      const fomodDescription = await askQuestion("Description: ");
      const nexusIdAns = await askQuestion(
        "Nexus mod ID (leave blank if none): ",
      );

      const requiredInstallFiles = [];
      if (wantsScripts)
        requiredInstallFiles.push({ source: "data\\x64", destination: "x64" });
      if (wantsFF12Data)
        requiredInstallFiles.push({
          source: "data\\mods",
          destination: "mods",
        });

      const fomodData = {
        name: fomodName || "My Mod",
        author: authorName || "",
        description: fomodDescription || "",
        ...(nexusIdAns ? { nexusId: parseInt(nexusIdAns, 10) } : {}),
        categories: ["Gameplay"],
        requiredInstallFiles,
      };

      fs.writeFileSync(FOMOD_FILE, JSON.stringify(fomodData, null, 2), "utf-8");
      log.info(`Created mod metadata file: ${link(FOMOD_FILE)}`);
    }

    if (!fs.existsSync(CONFIG_FILE)) {
      const defaultConfig = {
        paths: {
          game: "",
          MO2: "",
          MO2EFL: "",
          "7z": "",
        },
        dev: { syncToGame: false, syncToMO2: false, openLog: false },
        minify: {
          stripLuaComments: true,
          stripAssemblyComments: true,
          cleanEmptyLines: true,
        },
        beautify: { indentSize: 4, normalizeLineEndings: true },
        archives: { zip: true, "7z": false },
      };
      fs.writeFileSync(
        CONFIG_FILE,
        JSON.stringify(defaultConfig, null, 2),
        "utf-8",
      );
      log.info(`Created developer configuration file: ${link(CONFIG_FILE)}`);
    }

    log.success("Initialization completed successfully.");
  } catch (err) {
    log.error(`Initialization failed: ${err.message}`);
  }
}

function releaseCommand() {
  const startTime = Date.now();
  const pkg = readPackageJson();
  const fomod = readFomodJson();
  const config = readConfig();
  const modName = fomod.name || pkg.name;
  const sanitizedName = modName.replace(/\s+/g, "");
  const authorName = getAuthorName(fomod, pkg);

  const releaseFolder = `${sanitizedName}-${fomod.version}`;
  const distDir = "dist";
  const pkgDir = path.join(distDir, releaseFolder);
  const dataDir = path.join(pkgDir, "data");
  cleanDir(distDir);
  ensureDir(dataDir);

  const { hasX64, hasMods } = compileAssets(
    config,
    sanitizedName,
    dataDir,
    authorName,
  );
  generateFOMOD(pkg, fomod, hasX64, hasMods, pkgDir);

  const archiveFormats = [];
  if (config.archives?.zip) archiveFormats.push("zip");
  if (config.archives?.["7z"]) archiveFormats.push("7z");
  if (archiveFormats.length === 0) archiveFormats.push("zip");

  const archives = [];
  for (const format of archiveFormats) {
    const lowerFormat = format.toLowerCase().trim();
    const archiveName = `${releaseFolder}.${lowerFormat}`;
    try {
      if (lowerFormat === "zip") {
        execSync(`tar -a -c -f "${archiveName}" "${releaseFolder}"`, {
          cwd: distDir,
          stdio: "ignore",
        });
        archives.push(archiveName);
      } else if (lowerFormat === "7z") {
        const cmd7z = config.paths?.["7z"];
        if (cmd7z && fs.existsSync(cmd7z)) {
          execSync(
            `"${cmd7z}" a -t7z -mx=9 "${archiveName}" "${releaseFolder}"`,
            { cwd: distDir, stdio: "ignore" },
          );
          archives.push(archiveName);
        } else {
          log.warn(
            `7-Zip not found at '${cmd7z || "(not configured)"}'. Set paths.7z in ${CONFIG_FILE}.`,
          );
        }
      }
    } catch (err) {
      log.error(
        `Failed to package ${lowerFormat.toUpperCase()}: ${err.message}`,
      );
    }
  }

  const buildMs = Date.now() - startTime;
  const SEP = `${colors.dim}${"=".repeat(34)}${colors.reset}`;
  const row = (k, v, c = colors.dim) =>
    console.log(
      `${colors.bold}${k.padEnd(10)}${colors.reset}${c}${v}${colors.reset}`,
    );
  console.log(`\n${SEP}`);
  console.log(
    `${colors.bold}${colors.green}${modName} v${fomod.version}${colors.reset}`,
  );
  console.log(SEP);
  row("Mode", `${colors.bold}Release${colors.reset}`, colors.green);
  row("Folder", `dist/${releaseFolder}/`);
  for (const a of archives) row("Archive", `dist/${a}`);
  row("Build", `${buildMs}ms`);
  console.log(`${SEP}\n`);
}

function devCommand() {
  const pkg = readPackageJson();
  const fomod = readFomodJson();
  const config = readConfig();
  const modName = fomod.name || pkg.name;
  const sanitizedName = modName.replace(/\s+/g, "");
  const authorName = getAuthorName(fomod, pkg);

  const paths = config.paths || {};
  const devCfg = config.dev || {};
  const syncToGame = devCfg.syncToGame === true;
  const syncToMO2 = devCfg.syncToMO2 === true;
  const openLog = devCfg.openLog === true;

  let gameTarget = null;
  if (syncToGame && paths.game) {
    if (fs.existsSync(paths.game)) gameTarget = paths.game;
    else log.warn(`Game folder not found: '${paths.game}'. Skipping sync.`);
  }

  let mo2Target = null;
  if (syncToMO2 && paths.MO2) {
    if (fs.existsSync(paths.MO2)) mo2Target = path.join(paths.MO2, modName);
    else log.warn(`MO2 folder not found: '${paths.MO2}'. Skipping sync.`);
  }

  let logPath = null;
  if (openLog) {
    if (paths.MO2 && paths.MO2EFL)
      logPath = path.join(paths.MO2, paths.MO2EFL, "x64/hook.log");
    else if (paths.game) logPath = path.join(paths.game, "x64/hook.log");
    if (logPath && !fs.existsSync(logPath)) {
      log.warn(`Log file not found: '${logPath}'.`);
      logPath = null;
    }
  }

  const devDir = "dev";
  cleanDir(devDir);

  const initialStart = Date.now();
  const initialResult = compileAssets(
    config,
    sanitizedName,
    devDir,
    authorName,
  );
  syncToTargets(initialResult, devDir, gameTarget, mo2Target);
  const buildMs = Date.now() - initialStart;

  const toSlash = (p) => p.replace(/\\/g, "/");
  const SEP = `${colors.dim}${"=".repeat(34)}${colors.reset}`;
  const row = (k, v, c = colors.dim) =>
    console.log(
      `${colors.bold}${k.padEnd(10)}${colors.reset}${c}${v}${colors.reset}`,
    );
  console.log(`\n${SEP}`);
  console.log(
    `${colors.bold}${colors.orange}${modName} v${fomod.version}${colors.reset}`,
  );
  console.log(SEP);
  row("Mode", `${colors.bold}Dev${colors.reset}`, colors.orange);
  if (gameTarget) row("Sync", toSlash(gameTarget));
  if (mo2Target) row("Sync", link(mo2Target));
  if (logPath) row("Log", toSlash(logPath));
  row("Build", `${buildMs}ms`);
  console.log(`${SEP}\n`);

  if (logPath) {
    spawn("cmd", ["/c", "code", "--reuse-window", logPath], {
      detached: true,
      stdio: "ignore",
    }).unref();
  }

  if (!gameTarget && !mo2Target) {
    log.warn(
      "No sync targets configured. Only local dev folder will be updated.",
    );
  }

  let changeTimeout = null;

  try {
    fs.watch("src", { recursive: true }, (eventType, filename) => {
      if (!filename) return;
      const normalized = filename.replace(/\\/g, "/");
      if (!normalized.startsWith("scripts") && !normalized.startsWith("ff12data/dist")) return;

      if (changeTimeout) clearTimeout(changeTimeout);

      changeTimeout = setTimeout(() => {
        const start = Date.now();
        try {
          cleanDir(devDir);
          const result = compileAssets(
            config,
            sanitizedName,
            devDir,
            authorName,
          );
          syncToTargets(result, devDir, gameTarget, mo2Target);
          console.log(
            `${colors.green}[sync]${colors.reset} src/${filename.replace(/\\/g, "/")} ${colors.dim}${Date.now() - start}ms${colors.reset}`,
          );
        } catch (err) {
          console.log(
            `${colors.red}[fail]${colors.reset} src/${filename.replace(/\\/g, "/")} ${colors.dim}${err.message}${colors.reset}`,
          );
        }
      }, 100);
    });
  } catch (err) {
    log.error(`Failed to start file watcher: ${err.message}`);
  }
}

// --- Main CLI Entrypoint ---

const command = process.argv[2] || "dist";

switch (command) {
  case "new":
    initCommand();
    break;
  case "dist":
  case "release":
    releaseCommand();
    break;
  case "dev":
  case "watch":
    devCommand();
    break;
  case "build":
    log.warn(
      "The 'build' command has been renamed to 'dist'. Running 'dist'...",
    );
    releaseCommand();
    break;
  default:
    log.error(
      `Unknown command: '${command}'. Valid commands are: new, dev, dist`,
    );
    process.exit(1);
}
