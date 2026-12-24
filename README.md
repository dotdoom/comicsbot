# comicsbot

[![Code Style: Google](https://img.shields.io/badge/code%20style-google-blueviolet.svg)](https://github.com/google/gts)

## Description

Rendering script for DokuWiki (mainly http://comicslate.org) to render a subset
of pages.

## Installation

1. Copy `config/config.example.json` to `config/config.json` and edit it

2. `nix develop`

3. `npm ci`

4. `npm run start`

5. Navigate to `http://localhost:8081/comics/sci-fi:freefall/strips/0001/render`
