const assert=require('node:assert/strict');
const t=require('../v6-trails.js');
let m=t.metrics([[[42,12,100],[42.01,12,120]],[[43,13,200],[43.01,13,190]]]);
assert.deepEqual(m,{meters:2224,up:20,down:10}); // no phantom connection between segments
assert.deepEqual(t.metrics([[[42,12,null],[42.01,12,null]]]),{meters:1112,up:null,down:null});
assert.throws(()=>t.validate([[[91,0,null],[1,1,null]]]));
assert.throws(()=>t.validate([[[0,0,Infinity],[1,1,null]]]));
assert.throws(()=>t.validate([[[0,0,null]]]));
assert.throws(()=>t.parseGPX('<!DOCTYPE gpx><gpx/>'));
assert.throws(()=>t.parseGPX('x'.repeat(t.maxBytes+1)));
assert.throws(()=>t.trim([[[0,0,null],[1,1,null]]],1,0));
const a=[[[0,0,null],[1,1,null],[2,2,null]],[[3,3,null],[4,4,null],[5,5,null]]];
assert.deepEqual(t.trim(a,1,1),[[[1,1,null],[2,2,null]],[[3,3,null],[4,4,null]]]);
const geometry=[{lat:42,lon:12},{lat:42.01,lon:12.01}];
const rows=t.osmCandidates({elements:[{type:'way',id:1,tags:{'mtb:scale':'1'},geometry},{type:'way',id:2,tags:{'mtb:scale':'1',access:'private'},geometry},{type:'way',id:3,tags:{'mtb:scale':'1',bicycle:'no'},geometry},{type:'way',id:4,tags:{},geometry}]});
assert.equal(rows.length,1);assert.equal(rows[0].external_id,'way/1');assert.equal(rows[0].license,'ODbL-1.0');
console.log('PASS geometry: multisegment distance, altitude, invalid coordinates, malformed limits, privacy trim, OSM filters');
