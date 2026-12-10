#!/usr/bin/env python3
"""Best-effort 3D instance AP (IoU 0.5) of a Voxblox++ semantic map against SceneNN annotations.

usage: eval_scenenn_ap.py <run_out_dir> <gt_dir with NNN.ply + NNN.xml> [--assoc 0.05]

The authors' evaluation code is not released; this re-implements the protocol described in the
paper (Sec. IV-A) as closely as the text allows:
  * GT: the SceneNN 3DV-2016 annotation (NNN.ply vertices carry an instance `label`, NNN.xml maps
    label ids to free-text names). Names (trailing digits stripped) are mapped to the paper's 9
    NYUv2-40/COCO classes by exact match (see GT_MAP); unnamed/other instances are ignored.
  * Prediction: one PLY per Voxblox++ instance (extract_instances) + its COCO category
    (get_list_semantic_instances), mapped to the same 9 classes (see PRED_MAP).
  * Masks are compared on the GT mesh vertices: each GT vertex takes the instance of the nearest
    predicted instance-mesh vertex within --assoc metres (else none). IoU(pred, gt) =
    |V_gt & V_pred| / |V_gt | V_pred| over GT vertices.
  * AP per class: VOC-style (all-point interpolation), predictions ranked by size (Voxblox++ keeps
    no detection score), greedy matching at IoU >= 0.5; mAP over the classes present in the GT.
"""
import argparse
import collections
import glob
import os
import re
import sys
import xml.etree.ElementTree as ET

import numpy as np
import yaml
from scipy.spatial import cKDTree

# paper's 9 classes: bed chair sofa table books refrigerator television toilet bag
GT_MAP = [('chair', 'chair'), ('sofa', 'sofa'), ('couch', 'sofa'), ('bed', 'bed'), ('table', 'table'),
          ('book', 'books'), ('refregirator', 'refrigerator'), ('refrigerator', 'refrigerator'),
          ('fridge', 'refrigerator'), ('tv', 'television'), ('television', 'television'),
          ('monitor', 'television'), ('toilet', 'toilet'), ('backpack', 'bag'), ('bag', 'bag'),
          ('handbag', 'bag'), ('suitcase', 'bag')]
PRED_MAP = {'bed': 'bed', 'chair': 'chair', 'couch': 'sofa', 'dining table': 'table', 'book': 'books',
            'refrigerator': 'refrigerator', 'tv': 'television', 'toilet': 'toilet',
            'backpack': 'bag', 'handbag': 'bag', 'suitcase': 'bag'}

PLY_T = {'float': 'f4', 'float32': 'f4', 'double': 'f8', 'uchar': 'u1', 'uint8': 'u1', 'char': 'i1',
         'int': 'i4', 'int32': 'i4', 'uint': 'u4', 'uint32': 'u4', 'short': 'i2', 'ushort': 'u2'}


def read_ply_vertices(path):
    with open(path, 'rb') as f:
        fmt, nv, props, in_vertex = None, 0, [], False
        while True:
            line = f.readline().decode('ascii', 'replace').strip()
            if line.startswith('format'):
                fmt = line.split()[1]
            elif line.startswith('element'):
                in_vertex = line.split()[1] == 'vertex'
                if in_vertex:
                    nv = int(line.split()[2])
            elif line.startswith('property') and in_vertex:
                t, n = line.split()[1:3]
                props.append((n, PLY_T[t]))
            elif line == 'end_header':
                break
        if fmt == 'ascii':
            a = np.loadtxt(f, max_rows=nv, ndmin=2)
            return {n: a[:, i] for i, (n, _) in enumerate(props)}
        dt = np.dtype([(n, '<' + t) for n, t in props])
        a = np.frombuffer(f.read(dt.itemsize * nv), dtype=dt, count=nv)
        return {n: a[n] for n, _ in props}


def gt_class(name):
    name = re.sub(r'\d+$', '', name.strip().lower())
    for k, c in GT_MAP:
        if name == k or name == k + 's':
            return c
    return None


def ap_voc(tp, n_gt):
    if n_gt == 0:
        return None
    if len(tp) == 0:
        return 0.0
    tp = np.array(tp, float)
    ctp, cfp = np.cumsum(tp), np.cumsum(1 - tp)
    rec, prec = ctp / n_gt, ctp / np.maximum(ctp + cfp, 1e-9)
    mrec = np.concatenate([[0], rec, [1]])
    mpre = np.concatenate([[0], prec, [0]])
    for i in range(len(mpre) - 2, -1, -1):
        mpre[i] = max(mpre[i], mpre[i + 1])
    idx = np.where(mrec[1:] != mrec[:-1])[0]
    return float(np.sum((mrec[idx + 1] - mrec[idx]) * mpre[idx + 1]))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('run')
    ap.add_argument('gt')
    ap.add_argument('--assoc', type=float, default=0.05)
    ap.add_argument('--desk-as-table', action='store_true', help='count GT "desk" as table too')
    a = ap.parse_args()
    if a.desk_as_table:
        GT_MAP.append(('desk', 'table'))

    gply = glob.glob(os.path.join(a.gt, '*.ply'))[0]
    G = read_ply_vertices(gply)
    gxyz = np.stack([G['x'], G['y'], G['z']], 1).astype(np.float64)
    glab = G['label'].astype(np.int64)
    names = {int(l.get('id')): l.get('text', '') for l in ET.parse(glob.glob(os.path.join(a.gt, '*.xml'))[0]).getroot().iter('label')}
    gts = {}
    for lid, nm in names.items():
        c = gt_class(nm)
        if c:
            m = glab == lid
            if m.sum() > 0:
                gts[lid] = (c, nm, m)

    S = yaml.safe_load(open(os.path.join(a.run, 'semantic_instances.yaml'))) or {}
    cat = dict(zip(S.get('instance_ids') or [], S.get('semantic_categories') or []))
    pts, owner = [], []
    for p in glob.glob(os.path.join(a.run, 'vpp_instances', '*.ply')):
        iid = int(re.findall(r'(\d+)\.ply$', p)[0])
        try:
            V = read_ply_vertices(p)
        except Exception:
            continue
        if len(V.get('x', [])) == 0:
            continue
        pts.append(np.stack([V['x'], V['y'], V['z']], 1))
        owner.append(np.full(len(V['x']), iid))
    if not pts:
        print('[eval] no instance meshes'); return 1
    pts, owner = np.concatenate(pts), np.concatenate(owner)
    # alignment sanity: distance from the predicted instance vertices to the GT mesh
    dpred, _ = cKDTree(gxyz).query(pts, k=1)
    print('[eval] predicted instance vertices: %d (%d instances); median distance to GT mesh %.3f m, %.0f%% within %.2f m'
          % (len(pts), len(set(owner.tolist())), np.median(dpred), 100 * np.mean(dpred < a.assoc), a.assoc))
    d, j = cKDTree(pts).query(gxyz, k=1)
    gpred = np.where(d < a.assoc, owner[j], -1)

    preds = collections.defaultdict(list)  # class -> [(size, iid, mask)]
    for iid in set(owner.tolist()):
        c = PRED_MAP.get(cat.get(iid, ''), None)
        if c:
            m = gpred == iid
            preds[c].append((int(m.sum()), iid, m))
    classes = ['bed', 'chair', 'sofa', 'table', 'books', 'refrigerator', 'television', 'toilet', 'bag']
    res = {}
    for c in classes:
        g = [(lid, nm, m) for lid, (cc, nm, m) in gts.items() if cc == c]
        P = sorted(preds.get(c, []), key=lambda x: -x[0])
        used, tp, ious = set(), [], []
        for size, iid, pm in P:
            best, bl = 0.0, None
            for lid, nm, gm in g:
                if lid in used:
                    continue
                inter = np.logical_and(pm, gm).sum()
                iou = inter / max(np.logical_or(pm, gm).sum(), 1)
                if iou > best:
                    best, bl = iou, lid
            if best >= 0.5:
                used.add(bl); tp.append(1)
            else:
                tp.append(0)
            ious.append(round(float(best), 2))
        res[c] = ap_voc(tp, len(g))
        if g or P:
            print('[eval] %-12s GT %2d (%s) pred %2d best IoUs %s AP %s'
                  % (c, len(g), ','.join(sorted(nm for _, nm, _ in g)), len(P), ious,
                     '-' if res[c] is None else '%.1f' % (100 * res[c])))
    vals = [v for v in res.values() if v is not None]
    print('[eval] AP (IoU 0.5) per class: %s' % {k: (None if v is None else round(100 * v, 1)) for k, v in res.items()})
    print('[eval] mAP over %d GT classes: %.1f' % (len(vals), 100 * np.mean(vals) if vals else float('nan')))
    return 0


if __name__ == '__main__':
    sys.exit(main())
