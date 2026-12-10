#!/usr/bin/env python3
"""Summarise a semantic Voxblox++ run: Mask R-CNN detections and semantic instances in the map."""
import collections
import glob
import json
import os
import re
import statistics
import sys

import yaml

out, nfr, nvert, ninst_ply, wall = sys.argv[1], int(sys.argv[2]), int(sys.argv[3] or 0), int(sys.argv[4]), int(sys.argv[5])
try:
    D = json.load(open(os.path.join(out, 'detections.json')))
except Exception:
    D = []
try:
    S = yaml.safe_load(open(os.path.join(out, 'semantic_instances.yaml'))) or {}
except Exception:
    S = {}
ids, cats = S.get('instance_ids') or [], S.get('semantic_categories') or []
det_cls = collections.Counter(c for d in D for c in d['classes'])
map_cls = collections.Counter(cats)
print('[gpu] Mask R-CNN results: %d (with >=1 detection: %d), detections: %d'
      % (len(D), sum(1 for d in D if d['classes']), sum(det_cls.values())))
if D:
    print('[gpu] Mask R-CNN result latency (sim time, image stamp -> result): median %.2f s'
          % statistics.median(d['latency_s'] for d in D))
dt = []
for f in [f for f in glob.glob(os.path.join(out, 'mask_rcnn*.log')) if not f.endswith('-stdout.log')]:
    dt += [float(x) for x in re.findall(r'\[osrr\] detect ([\d.]+) s', open(f, errors='replace').read())]
if dt:
    print('[gpu] Mask R-CNN detect() time per image: median %.0f ms, mean %.0f ms (n=%d)'
          % (1000 * statistics.median(dt), 1000 * statistics.mean(dt), len(dt)))
if len(D) > 1:
    print('[gpu] Mask R-CNN result rate: %.2f Hz (wall)' % ((len(D) - 1) / max(D[-1]['wall'] - D[0]['wall'], 1e-6)))
print('[gpu] detections by class (top 15): %s' % dict(det_cls.most_common(15)))
print('[gpu] frames integrated: %d; wall time %d s; merged mesh vertices: %d' % (nfr, wall, nvert))
print('[gpu] semantic instances in map: %d; by class: %s' % (len(ids), dict(map_cls.most_common())))
print('[gpu] instance PLYs saved (extract_instances): %d' % ninst_ply)
json.dump({'maskrcnn_results': len(D), 'detections_by_class': dict(det_cls), 'frames_integrated': nfr,
           'wall_s': wall, 'mesh_vertices': nvert, 'instances': len(ids), 'instances_by_class': dict(map_cls),
           'instance_plys': ninst_ply}, open(os.path.join(out, 'metrics_gpu.json'), 'w'), indent=1)
ok = len(D) > 0 and sum(det_cls.values()) > 0 and nfr > 0 and nvert > 0 and len(ids) > 0 and ninst_ply > 0
print('[gpu] RESULT: %s' % ('PASS' if ok else 'FAIL'))
sys.exit(0 if ok else 1)
