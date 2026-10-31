'use strict';
const fs = require('node:fs');
const path = require('node:path');
const runs = [];
const strings = obj => Object.fromEntries(Object.entries(obj).map(([k, v]) => [k, String(v)]));
for (const theta of [-0.8, -0.3, -0.1, 0, 0.2]) {
  for (const se of [0.02, 0.1, 0.3]) {
    for (const tau2 of [0, 0.01, 0.1, 0.5]) {
      for (const mcid of [-0.2, 0, theta]) {
        const j = runs.length;
        runs.push({id: 'G' + String(j).padStart(3, '0'), kind: 'grid', mode: 'summary', inputs: strings({
          theta, se, tau2, k: [2, 10, 40][Math.floor(j / 27) % 3],
          withinVar: [0.5, 4, 50][Math.floor(j / 3) % 3], mcid,
          population: [1, 10000, 1000000, 50000000][j % 4], horizon: [1, 5, 20][j % 3],
          cost: [0, 500, 5000][Math.floor(j / 9) % 3], discount: [0, 0.035][j % 2]
        }), clicks: []});
      }
    }
  }
}
for (const name of ['bcg', 'statin', 'sglt2']) {
  runs.push({id: 'E_' + name, kind: 'example', mode: 'summary', inputs: {}, clicks: ['ex-' + name]});
}
// Copied from examples.bcg in app/original/metavoi.html.
const bcg = strings({theta: -0.7141, se: 0.1787, tau2: 0.3084, k: 13, withinVar: 0.0441,
  mcid: -0.2, population: 1000000, horizon: 20, cost: 500, discount: 0.035});
for (const [id, key, value] of [
  ['P_h05', 'horizon', '0.5'], ['P_h25', 'horizon', '2.5'],
  ['P_pop1e6', 'population', '1e6'], ['P_pop25e4', 'population', '2.5e5'],
  ['P_se0', 'se', '0'], ['P_tau2neg', 'tau2', '-0.1'], ['P_thetaempty', 'theta', '']
]) runs.push({id, kind: 'probe', mode: 'summary', inputs: {...bcg, [key]: value}, clicks: []});
runs.push({id: 'P_onestudy', kind: 'probe', mode: 'study', inputs: {
  studydata: '-0.5, 0.04, A', ...Object.fromEntries(['mcid', 'population', 'horizon', 'cost', 'discount'].map(k => [k, bcg[k]]))
}, clicks: []});
fs.writeFileSync(path.join(__dirname, 'corpus.json'), JSON.stringify(runs, null, 2) + '\n');
console.log('Wrote ' + runs.length + ' runs to corpus/corpus.json');
