#!/usr/bin/env node
'use strict';

const fs = require('node:fs');
const path = require('node:path');

const build = ['release', 'debug'].map(mode =>
  path.join(__dirname, '..', '_build', 'js', mode, 'build', 'cmd', 'main', 'main.js'),
).find(file => fs.existsSync(file));

if (!build) {
  console.error('Run moon build --target js first.');
  process.exitCode = 2;
} else {
  globalThis.moonMoveHost = require('./filesystem.cjs');
  try {
    require(build);
  } catch (error) {
    console.error(error.message);
    process.exitCode = 2;
  }
}
