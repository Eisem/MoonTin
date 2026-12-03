import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { checkLandxml, meshWkt, sampleLandxml } from '../_build/js/release/build/js/js.js';

const fixture = (name) => readFile(new URL(`../examples/${name}.xml`, import.meta.url), 'utf8');
const result = (text) => {
  const response = JSON.parse(text);
  assert.equal(response.ok, true, response.error);
  return response.value;
};

const terrain = await fixture('terrain');
assert.equal(result(checkLandxml(terrain)).status, 'passed');
assert.equal(result(checkLandxml(await fixture('missing-point'))).diagnostics[0].code, 'missing_point');
assert.equal(result(sampleLandxml(terrain, 100.25, 200.25)).hits[0].elevation, 10.75);
assert.deepEqual(result(sampleLandxml(terrain, 0, 0)).hits, []);
assert.equal(result(meshWkt(terrain)), 'TIN Z (((200 100 10, 201 100 11, 200 101 12, 200 100 10)))');
for (const response of [meshWkt('bad'), sampleLandxml(terrain, NaN, 200)]) {
  const failure = JSON.parse(response);
  assert.equal(failure.ok, false);
  assert.ok(failure.error.length > 0);
}
