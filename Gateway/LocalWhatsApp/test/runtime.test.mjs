import test from 'node:test';
import assert from 'node:assert/strict';
import puppeteer from 'puppeteer';
import { WebDriver, resolveLinuxChromiumExecutable, resolveBrowserCacheDirectory, validateLinuxBrowserRuntime } from '../src/web-driver.mjs';
import { mkdtempSync, rmSync, mkdirSync, readFileSync, realpathSync, writeFileSync, statSync, symlinkSync } from 'node:fs';
import { dirname, join, basename } from 'node:path';
import { tmpdir } from 'node:os';

function restoreEnvironment(context, name) {
  const previous = process.env[name];
  context.after(() => {
    if (previous === undefined) delete process.env[name];
    else process.env[name] = previous;
  });
}

function browserFixture(context) {
  const root = mkdtempSync(join(tmpdir(), 'lumar-wa-browser-test-'));
  context.after(() => rmSync(root, { recursive: true, force: true }));
  const directory = join(root, 'session-data');
  const linux = process.platform === 'linux';
  const cacheDirectory = linux ? join(root, 'external-cache') : join(directory, 'web-cache');
  if (linux) {
    const name = 'LUMAR_LOCAL_BROWSER_CACHE_DIRECTORY';
    restoreEnvironment(context, name);
    process.env[name] = cacheDirectory;
  }
  return { root, directory, cacheDirectory };
}

test('WebDriver configures the platform cache without launching Chromium and keeps session data separate', context => {
  const { directory, cacheDirectory } = browserFixture(context);
  const authDirectory = join(directory, 'auth');
  const authMarker = join(authDirectory, 'test-marker');
  const statePath = join(directory, 'state.json');
  const state = '{"linked":true,"connect":true,"loggedOut":false}';
  mkdirSync(authDirectory, { recursive: true, mode: 0o700 });
  writeFileSync(authMarker, 'test auth data', { mode: 0o600 });
  writeFileSync(statePath, state, { mode: 0o600 });

  if (process.platform === 'win32') {
    const name = 'LUMAR_LOCAL_CHROMIUM_EXECUTABLE_PATH';
    restoreEnvironment(context, name);
    process.env[name] = 'relative/chromium';
  }
  const driver = new WebDriver(directory);
  assert.equal(driver.client.options.authStrategy.dataPath, authDirectory);
  assert.equal(driver.client.options.authStrategy.clientId, 'lumar');
  assert.equal(driver.client.options.webVersionCache.path, cacheDirectory);
  assert.equal(driver.client.pupBrowser, null);
  assert.equal(driver.client.options.puppeteer.headless, true);
  assert.equal(driver.client.options.puppeteer.args, undefined);
  if (process.platform === 'win32') {
    assert.equal(driver.client.options.puppeteer.executablePath, undefined);
    mkdirSync(cacheDirectory);
  } else {
    assert.equal(statSync(cacheDirectory).mode & 0o777, 0o700);
  }

  rmSync(cacheDirectory, { recursive: true });
  assert.equal(readFileSync(authMarker, 'utf8'), 'test auth data');
  assert.equal(readFileSync(statePath, 'utf8'), state);
  if (process.platform === 'linux') {
    const rebuilt = new WebDriver(directory);
    assert.equal(rebuilt.client.options.webVersionCache.path, cacheDirectory);
    assert.equal(statSync(cacheDirectory).mode & 0o777, 0o700);
    assert.equal(rebuilt.client.pupBrowser, null);
  }
});

test('installed Chromium runs with its sandbox and WebDriver disconnects it', async context => {
  const { root, directory } = browserFixture(context);
  const driver = new WebDriver(directory);
  const browser = await puppeteer.launch({ ...driver.client.options.puppeteer, userDataDir: join(root, 'probe') });
  try {
    const page = await browser.newPage();
    await page.setContent('<title>LUMAR local browser verification</title>');
    assert.equal(await page.title(), 'LUMAR local browser verification');
    driver.client.pupBrowser = browser;
    await driver.destroy();
    assert.equal(browser.connected, false);
    await driver.destroy();
  } finally { await browser.close(); }
});

test('Linux Chromium executable path is optional, uses a protected executable, and fails closed on unsafe paths', { skip: process.platform !== 'linux' }, context => {
  const { root, directory } = browserFixture(context);
  const name = 'LUMAR_LOCAL_CHROMIUM_EXECUTABLE_PATH';
  restoreEnvironment(context, name);
  const executable = realpathSync('/bin/sh');
  const writable = join(root, 'writable-executable');
  const linkedExecutable = join(root, 'linked-executable');
  const linkedDirectory = join(root, 'linked-directory');
  writeFileSync(writable, '#!/bin/sh\nexit 0\n', { mode: 0o700 });
  symlinkSync(executable, linkedExecutable);
  symlinkSync(dirname(executable), linkedDirectory);

  delete process.env[name];
  assert.equal(resolveLinuxChromiumExecutable(), undefined);

  for (const invalid of ['', 'relative/chromium', '/', join(root, 'missing-chromium'), writable,
    linkedExecutable, join(linkedDirectory, basename(executable))]) {
    process.env[name] = invalid;
    assert.throws(() => resolveLinuxChromiumExecutable(), { message: 'Configured Chromium path is invalid.' });
  }
  assert.throws(() => new WebDriver(directory), { message: 'Configured Chromium path is invalid.' });

  process.env[name] = executable;
  assert.equal(resolveLinuxChromiumExecutable(), executable);
  const driver = new WebDriver(directory);
  assert.equal(driver.client.options.puppeteer.executablePath, executable);
  assert.equal(driver.client.pupBrowser, null);
});

test('Linux runtime rejects root and cache inside session data', { skip: process.platform !== 'linux' }, context => {
  const dataDirectory = mkdtempSync(join(tmpdir(), 'lumar-wa-root-test-'));
  context.after(() => rmSync(dataDirectory, { recursive: true, force: true }));

  if (typeof process.geteuid === 'function' && process.geteuid() === 0) {
    assert.throws(() => validateLinuxBrowserRuntime(), /Gateway must not run as root/);
  } else {
    validateLinuxBrowserRuntime();
  }

  const name = 'LUMAR_LOCAL_BROWSER_CACHE_DIRECTORY';
  restoreEnvironment(context, name);
  process.env[name] = join(dataDirectory, 'web-cache');
  assert.throws(() => resolveBrowserCacheDirectory(dataDirectory), /Browser cache directory is unavailable/);
});