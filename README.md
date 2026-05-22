# FF12 Mod Bundler

A development and packaging tool designed for Final Fantasy XII mods. This tool aims to make the modding workflow faster and more practical by providing several essential functionalities.

## Requirements

- Node.js is required to use this tool. If you do not have it installed, please download it from the official website: [https://nodejs.org/](https://nodejs.org/)

## Features

- Hot reload
- File synchronization
- Build system with automatic comment removal
- Structured folder distribution
- Automated packaging in ZIP or 7z formats

## Commands

### npm run new

Initializes a new mod project. This command will prompt you with choices to set up your project structure. It generates the necessary directories, the main `app.lua` script, and creates both `fomod.json` and `bundler.config.json` based on your answers.

### npm run dev

Starts the development mode with hot reload. It watches your source files and automatically synchronizes them on save. Note that the hot reload mechanism will only trigger if modifications are made specifically within the `src/scripts` or `src/ff12data/dist` directories. The terminal will display the synchronization path if a target directory was configured. It will also show the log file path and can open it automatically to facilitate debugging.

### npm run dist

Packages the mod for distribution. It cleans the code, structures the distribution folders, generates the FOMOD installer files, and compresses everything into a ZIP or 7z archive.

## Project Files

### fomod.json

This is the metadata file for the FOMOD installer. Simply fill in the information here (name, author, description) and the bundler will automatically handle generating and updating the FOMOD XML files during the build process. The files `fomod/Info.xml` and `fomod/ModuleConfig.xml` are preserved in the `fomod` directory specifically to allow for extra customizations beyond what `fomod.json` permits.

### package.json

The only field you need to change in this file is `"name": "my-mod"`, which should reflect your mod's internal name.

## Directory Structure

- `src`: The main directory for all your source files.
- `src/app.lua`: Your primary script code. In the final build, this will be renamed to `modName.lua`.
- `src/modules`: Files placed here are intended to be imported via `loadFile`. In the final build, this is placed under `modName/[files.lua]`.
- `src/config`: Contains configuration files imported via `loadFile`. In the final build, this is placed under `config/modName/[files.lua]`.
- `src/ff12data`: For files that will be placed in the game's `ff12data` folder. It contains two subdirectories: `src` (for your decompiled and modified files) and `dist` (for your compiled files). During the `dev` or `dist` processes, the bundler will exclusively copy files from the `dist` folder. You must maintain the exact same folder structure as the original game inside the `dist` folder.

## Configuration (bundler.config.json)

This file controls the behavior of the bundler during development and packaging.

### paths

- `game`: The path to your Steam game directory. Set this if you are developing directly in the game folder or using Vortex.
- `MO2`: The path to the `mods` folder in Mod Organizer 2, if you are using it.
- `MO2EFL`: The folder name where the External File Loader is installed in your MO2 environment. This is used exclusively to locate the log file.
- `7z`: The absolute path to your 7z executable, required if you want to package your mod in 7z format.

### dev

- `syncToGame`: Copies mod files directly to the game folder as a hot reload mechanism. Enable this if developing directly or with Vortex.
- `syncToMO2`: Copies mod files to the MO2 mods folder as a hot reload mechanism. Enable this if developing with Mod Organizer 2.
- `openLog`: If set to true, the bundler will automatically open the log file for you when starting development mode.

### minify

- `stripLuaComments`: Removes all Lua comments from your code during the build process.
- `stripAssemblyComments`: Removes assembly comments from your code during the build process.
- `cleanEmptyLines`: Removes excessive empty lines to keep the final output compact.

### beautify

- `indentSize`: Defines the number of spaces used for code indentation.
- `normalizeLineEndings`: Ensures all files have consistent line endings.

### archives

- `zip`: Set to true to generate a .zip archive during the build process.
- `7z`: Set to true to generate a .7z archive during the build process.
