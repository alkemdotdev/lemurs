// Cloudflare builds the Git commit itself. This script only checks project settings.
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';

const account = process.env.CLOUDFLARE_ACCOUNT_ID;
const token = process.env.CLOUDFLARE_API_TOKEN;
if (!account || !token) throw new Error('Set CLOUDFLARE_ACCOUNT_ID and CLOUDFLARE_API_TOKEN');

const project = 'lemurs-site';
const domain = 'lemurs.alkem.dev';
const node = (await readFile(new URL('../site/.nvmrc', import.meta.url), 'utf8')).trim();
async function read(path) {
  const url = 'https://api.cloudflare.com/client/v4/accounts/' + account + '/pages/projects/' + project;
  const response = await fetch(url + path, {headers: {Authorization: 'Bearer ' + token}});
  if (!response.ok) throw new Error('Cloudflare returned HTTP ' + response.status);
  const body = await response.json();
  if (!body.success) throw new Error('Cloudflare could not read the Pages project');
  return body.result;
}

const pages = await read('');
assert.equal(pages.name, project);
assert.equal(pages.production_branch, 'main');
assert.equal(pages.source.type, 'github');
const git = pages.source.config;
assert.equal(git.owner, 'alkemdotdev');
assert.equal(git.repo_name, 'lemurs');
assert.equal(String(git.repo_id), '1517537333');
assert.equal(git.production_branch, 'main');
assert.equal(git.deployments_enabled, true);
assert.equal(git.production_deployments_enabled, true);
assert.equal(git.preview_deployment_setting, 'none');
assert.deepEqual(git.path_includes, ['*']);
assert.deepEqual(git.path_excludes, []);
assert.equal(pages.build_config.root_dir, 'site');
assert.equal(pages.build_config.build_command, 'npm ci && npm run check && npm run build');
assert.equal(pages.build_config.destination_dir, 'dist');
const config = pages.deployment_configs.production;
assert.equal(config.build_image_major_version, 3);
assert.equal(config.env_vars.NODE_VERSION.value, node);
assert.equal(config.env_vars.SKIP_DEPENDENCY_INSTALL.value, '1');
const binding = await read('/domains/' + domain);
assert.equal(binding.status, 'active');
console.log('Cloudflare Pages builds alkemdotdev/lemurs main for ' + domain + '. Previews are off.');
const live = pages.canonical_deployment;
assert.equal(live.environment, 'production');
assert.equal(live.latest_stage.status, 'success');
console.log('Live revision: ' + live.deployment_trigger.metadata.commit_hash);
