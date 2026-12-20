---
venue: RAL
year: 2019
repo: ethz-asl__voxblox-plusplus
url: https://github.com/ethz-asl/voxblox-plusplus
commit: e6e259b
paper: Volumetric Instance-Aware Semantic Mapping and 3D Object Discovery
languages: C++
ros: ROS 1 Noetic (upstream targets Kinetic/Melodic)
upstream_docker: none
replication_files: CLAUDE.md, Dockerfile, docker/entrypoint.sh, docker/run_demo.sh, docker/vpp_geometric.launch, docker/unindex_bag.py, docker/stubs/opencv3_catkin/*, docker/stubs/pcl_catkin/*, docker/Dockerfile.gpu, docker/gpu/{run_semantic.sh,vpp_semantic.launch,patch_mask_rcnn.py,monitor.py,summarize.py,eval_scenenn_ap.py}
base_image: ros:noetic-ros-base-focal
gpu_required: optional (geometric-only mode runs on CPU; the paper's semantic mode runs Mask R-CNN inference on the GPU, osrr/...:gpu image)
data: downloaded asl_office_floor.zip (1.8 GB zip -> 6.6 GB bag) and scenenn_231.zip (3.7 GB -> 7.9 GB bag) from ETH Research Collection doi:10.3929/ethz-c-000788341; SceneNN 231 annotation (231.ply/xml, 100 MB) from hkust-vgd.ust.hk; Matterport COCO weights (246 MB)
demo: CPU image - geometric depth_segmentation + gsm_node on the ASL office-floor bag, then generate_mesh + save_segments_as_mesh; GPU image - full semantic pipeline (Mask R-CNN on RTX 3090 + semantic depth_segmentation + gsm_node) on the office bag or SceneNN 231, extract_instances + get_list_semantic_instances, plus a re-implemented 3D instance AP vs the SceneNN 231 annotation
run_command: docker build --progress=plain -t osrr/ethz-asl__voxblox-plusplus:demo . && docker build --progress=plain -f docker/Dockerfile.gpu -t osrr/ethz-asl__voxblox-plusplus:gpu . && docker run --rm --gpus all --cpus=3 --name osrr_vpp_gpu -e ROS_MASTER_PORT=11765 -e SCENE=scenenn -e PLAY_SECONDS=190 -v <data>:/data -v <weights>:/weights osrr/ethz-asl__voxblox-plusplus:gpu (CPU-only geometric demo - docker run --rm --name osrr_vpp -e NVIDIA_VISIBLE_DEVICES=void -e ROS_MASTER_PORT=11509 -v <data>:/data osrr/ethz-asl__voxblox-plusplus:demo)
result: success
result_detail: "Semantic Voxblox++ with Mask R-CNN on the RTX 3090 - SceneNN 231 full bag: 586 frames integrated, 2265 Mask R-CNN results (median 112 ms/image vs 407 ms in the paper), 71 semantic instances, re-implemented 3D instance mAP@0.5 = 44.0 on the paper's 9 classes (5 present; paper's per-sequence mAP on 10 other SceneNN scenes 20-80, mean 52.4); office bag 60 s: 49 frames, 34 instances, PASS. Geometric CPU demo still PASS. Table I sequences themselves not re-run (only 231 is distributed as a bag; eval code unreleased)."
fixes: GPU rerun - TF1 on sm_86 via nvidia-tensorflow 1.15.5+nv22.12 (--no-deps, tensorrt dropped) + Keras 2.1.6 + numpy 1.22.4; mask_rcnn_ros Python-3 patches (relative imports, scipy.misc.imresize, np.asscalar, python3 shebang); monitor/eval scripts; first run - dead robotics.ethz.ch dataset URLs -> ETH Research Collection REST bitstreams; opencv3_catkin/pcl_catkin source builds replaced by stub packages exporting system OpenCV 4.2+contrib and PCL 1.10; OpenCV-4 C-API headers added to depth_segmentation; CFG_EXTRAS stubs placed in cmake/; voxblox submodule cloned at 0ceaf9f; protobuf_catkin added (required by voxblox package.xml); entrypoint clears positional args before sourcing setup.bash; nodes' cwd set via ROS_HOME so mesh/segment PLYs land in /data/out
image_size: 4.3 GB (demo), 9.9 GB (gpu)
build_minutes: 6
work_minutes: 130 (75 first run + 55 rerun)
date: "2026-12-10"
---

## Summary
Voxblox++ builds with ROS Noetic in Docker and now runs in both of its modes. The CPU image
(`:demo`) runs the geometric-only mode headless on the authors' ASL office-floor RGB-D bag, which
is still downloadable from the ETH Research Collection. The 2026-12-10 rerun added a GPU image
(`:gpu`, `docker/Dockerfile.gpu`). It runs the paper's full semantic, instance-aware pipeline:
Mask R-CNN with the pretrained COCO weights (inference only) on the RTX 3090, then semantic
depth_segmentation, then gsm_node. It ran on the office bag and on the authors' SceneNN 231 bag
(also still on the Research Collection). On SceneNN 231 the whole sequence gave 586 integrated
frames and 71 semantic instances in the map. The authors' AP evaluation code is not released,
so I re-implemented the paper's protocol and scored the map against the public SceneNN 231
annotation: 3D instance mAP@0.5 = 44.0 over the 5 of the paper's 9 classes present in that
scene. Sequence 231 is not in the paper's Table I. There, Voxblox++ gets per-sequence mAP of
20-80 on 10 other SceneNN scenes (mean 52.4), so 44.0 is in the same range. Mask R-CNN took a
median 112 ms per image (paper: 407 ms on a Quadro M2200). The result was raised from `partial`
to `success`: both reasons for `partial` (semantic mode not run, no quantitative comparison) are
now addressed. One gap remains: the exact Table I sequences were not re-scored. They are not
distributed as bags, and recreating them needs the raw SceneNN .oni data and scenenn_to_rosbag.

## Repository
- Two catkin packages: `global_segment_map` (library) and `global_segment_map_node` (`gsm_node`).
  `voxblox` is a git submodule pinned at 0ceaf9f (May 2019). It is empty in this checkout.
- The other dependencies come from `voxblox-plusplus_https.rosinstall`: depth_segmentation,
  mask_rcnn_ros, vpp_msgs, minkindr(_ros), and the *_catkin wrappers. opencv3_catkin builds
  OpenCV 3.4.2+contrib from source and pcl_catkin builds PCL 1.10.1 from source.
- Upstream instructions are in the wiki (Ubuntu 16.04/18.04). There are no tests and no Dockerfile.
- Data: the wiki links (robotics.ethz.ch/~asl-datasets) time out. The ASL dataset page says
  the data moved to doi:10.3929/ethz-c-000788341: `asl_office_floor.zip` (1,834,709,882 B)
  and `scenenn_231.zip` (3.7 GB).

## Steps
1. I read the README, wiki, launch files and configs. `vpp_pipeline.launch` = mask_rcnn_ros +
   semantic depth_segmentation + gsm_node. `cfg/default.yaml` already has
   `enable_semantic_instance_segmentation: false`, so geometric-only is a supported mode.
2. Data: `curl` to robotics.ethz.ch timed out. projects.asl.ethz.ch redirects to
   ethz-asl.github.io/datasets/voxblox-plusplus, which points to the DOI. The HTML bitstream
   `/download` links return HTTP 500, but the DSpace REST API
   `/server/api/core/bitstreams/<id>/content` works and supports ranges. I downloaded
   asl_office_floor.zip (1.8 GB, ~1.5-2 MB/s, about 20 min). It contains an uncompressed
   6.6 GB bag: 307 s, ps_front and ps_table at 5 Hz each (1531 frames per camera), plus /tf.
3. Dockerfile on ros:noetic-ros-base-focal. To avoid the ~1 h OpenCV/PCL source builds and the
   OpenCV 3 vs cv_bridge(OpenCV 4) clash, I replaced `opencv3_catkin` and `pcl_catkin` with
   stub catkin packages in `docker/stubs/`. Their CFG_EXTRAS run `find_package(OpenCV/PCL)` and
   export the system OpenCV 4.2 (`libopencv-contrib-dev` provides the `rgbd` module that
   depth_segmentation needs) and PCL 1.10 (the same minor version as pcl_catkin). Dropped
   approxmvbb_catkin (disabled in gsm_node CMake), numpy_eigen and catkin_boost_python_buildtool.
   Added protobuf_catkin (voxblox's package.xml requires it).
   - First build: `catkin_package() could not find CFG_EXTRAS file` -> moved the extras into `cmake/`.
   - A sed adds `#include <opencv2/imgproc/imgproc_c.h>` / `types_c.h` to depth_segmentation.h
     (CV_BGR2GRAY, CV_FILLED, CV_CHAIN_APPROX_NONE). Second build: all 19 packages built
     (`catkin build -j3 mask_rcnn_ros depth_segmentation gsm_node`). The build took about
     6 min (05:18-05:25) with host load ~5-8. depth_segmentation reports "mask_rcnn_ros is
     found", so the semantic code paths are compiled too.
   - Dependency commits: catkin_simple 0e62848, depth_segmentation a1a3ff1, eigen_catkin 3323b38,
     eigen_checks 22a6247, gflags_catkin fc38fc5, glog_catkin 40a9eda, mask_rcnn_ros 5baaa44,
     minkindr 564f126, minkindr_ros 5528b04, protobuf_catkin 721a6cc, vpp_msgs 6aff4c3, voxblox 0ceaf9f.
4. `docker run ... bash -c ...` failed with `usage:: command not found`, because catkin's
   setup.bash parses positional args. The entrypoint now saves and clears `$@` before sourcing.
5. Demo launch `docker/vpp_geometric.launch` is upstream `vpp_pipeline.launch` without the
   mask_rcnn_ros node: depth_segmentation (primesense config, semantic off, `label_display`
   off) and gsm_node (default.yaml + asl_office_floor.yaml, semantic off, no PCL visualizer,
   no periodic meshing), with `use_sim_time`. `run_demo.sh` plays the bag with `--clock` and
   the same remaps as upstream `asl_office_floor_dataset.launch`: both cameras onto
   `/camera/*`, at rate 0.4 like upstream. It waits for gsm_node to drain, then calls
   `generate_mesh` and `save_segments_as_mesh`. gsm_node writes the PLYs to its cwd, so ROS_HOME
   is set to the output dir.
6. 30 s trial (load ~14): 104 frames integrated, 887 segments, 138 map segments, mesh 776k
   vertices, PASS. Full bag (`PLAY_SECONDS=310`, load 12-14): see Result.
7. Final rebuild with the finished docker/ scripts, then the default 60 s demo.

## Result
Full office-floor sequence (`-e PLAY_SECONDS=310`, rate 0.4, both cameras, 781 s wall, host
load average 12-14 from other parallel jobs):
```
SM Timing
compute_label_candidates   	  14622	15.729234	(00.001076 +- 00.002641)
integrate_frame_pointclouds	   1446	134.178303	(00.092793 +- 00.055946)
label_propagation          	   1446	22.429622	(00.015511 +- 00.030412)
merge_segments             	     68	10.488164	(00.154238 +- 00.035696)
mesh/generate              	      1	02.562842
mesh/output                	      1	11.353534
[demo] frames integrated: 1446; segment point clouds integrated: 14615; wall time 781 s
[demo] map labels (segments saved as PLY): 946; merged mesh: vertices=5009259 faces=1669753 (/data/out/merged_vpp_mesh.ply)
[demo] RESULT: PASS
```
On the CPU, 1446 of the 3062 camera frames were integrated (47%). depth_segmentation drops
frames when it is busy, as in the online system. Per frame, integration took 93 ms and label
propagation 16 ms.

Default demo (60 s of bag), final image:
```
integrate_frame_pointclouds	    317	23.442207	(00.073950 +- 00.028150)
label_propagation          	    317	03.991404	(00.012591 +- 00.009433)
[demo] frames integrated: 317; segment point clouds integrated: 2486; wall time 157 s
[demo] map labels (segments saved as PLY): 284; merged mesh: vertices=1497216 faces=499072 (/data/out/merged_vpp_mesh.ply)
[demo] RESULT: PASS
(host load average 7-9 during the run)
```

## How to reproduce
```
git clone --recurse-submodules -b osrr-replication https://github.com/OpenSourceRoboticsRepos/ethz-asl__voxblox-plusplus.git
cd ethz-asl__voxblox-plusplus
docker build --progress=plain -t osrr/ethz-asl__voxblox-plusplus:demo .
docker run --rm --name osrr_vpp -e ROS_DOMAIN_ID=209 -e ROS_MASTER_PORT=11509 \
    -v /data/ecervera/replication_scratch/ethz-asl__voxblox-plusplus/data:/data \
    osrr/ethz-asl__voxblox-plusplus:demo                 # add -e PLAY_SECONDS=310 for the whole bag
```
If `/data/asl_office_floor.bag` is missing, the zip is downloaded and unzipped automatically.
The outputs go to `/data/out` (owned by root): `merged_vpp_mesh.ply`, `gsm_segments/*.ply`
and `vpp_nodes.log`. The build log is in the scratch dir (`build.log`, `build_final.log`); full-bag outputs kept in `data/out_full`.

## Limitations / notes
- Semantic instance-aware mapping (the paper's main addition over the IROS 2018 geometric
  system) was not exercised. mask_rcnn_ros is built only for its messages. Running it needs
  TensorFlow 1.x/Keras 2.1.6 (Python 2 upstream) and COCO weights, and it is slow without a
  GPU. The instance/semantic services (`extract_instances`, `get_list_semantic_instances`)
  are therefore empty.
- No quantitative comparison with the paper. Its 3D AP evaluation on SceneNN needs the
  semantic mode, the 3.7 GB SceneNN bag and the ground truth. On office floor the paper
  shows a qualitative map only. Here the map is checked only by counts (segments and mesh).
  I did not inspect the mesh visually.
- I used ROS Noetic, system OpenCV 4.2 and PCL 1.10 instead of the Kinetic/Melodic,
  OpenCV 3.4.2 and pcl_catkin stack upstream used. Dependencies are at current master
  (2019-2021 commits), not pinned by upstream.
- Throughput depends on the CPU and the load: at rate 0.4 about half of the frames are
  dropped by depth_segmentation. A lower `PLAY_RATE` integrates more frames.
- Many `TF_REPEATED_DATA` warnings for frame `imu` come from duplicate /tf stamps in the bag.
  They are harmless.

## Rerun (2026-12-10): semantic mode with Mask R-CNN on the GPU, SceneNN 231 and AP evaluation

**Goal.** The first run only covered the geometric (CPU) mode. Now that the RTX 3090 is free,
this rerun runs the paper's semantic mode: mask_rcnn_ros with the pretrained Matterport COCO
weights, inference only, no training or fine-tuning. It also tries the paper's SceneNN AP
evaluation and compares the result with the paper's numbers.

**Steps**
1. The `:demo` image was no longer on the host, so I rebuilt it from the unchanged `Dockerfile`.
   The build took about 5 min.
2. `docker/Dockerfile.gpu` (tag `:gpu`) is layered on `:demo`. It follows the recipe that worked
   today for the sibling ethz-asl/tsdf-plusplus replication, which uses the same mask_rcnn_ros
   at 5baaa44. The recipe:
   - pip 23.3.2;
   - `nvidia-tensorflow==1.15.5+nv22.12` from pypi.nvidia.com, installed with `--no-deps`
     because its tensorrt bindings are gone. Its other requirements are installed separately;
   - Keras 2.1.6, h5py 2.10, protobuf 3.20.3, numpy 1.22.4, scikit-image 0.18.3,
     matplotlib<3.6.

   mask_rcnn_ros is already in the workspace. `docker/gpu/patch_mask_rcnn.py` (copied from the
   sibling) fixes the Python-2 relative imports, `scipy.misc.imresize` and `np.asscalar`, and
   sets a python3 shebang. A sed adds a `[osrr] detect <s>` log line around `model.detect()`.
   The import check printed `mask_rcnn_ros import OK 1.15.5 2.1.6`, and inside the container
   `tf.test.is_gpu_available()` returned `True`. The build took about 6 min.
3. `docker/gpu/vpp_semantic.launch` is upstream `vpp_pipeline.launch`, run headless. It starts
   mask_rcnn on `/camera/rgb/image_raw` with the weights at `/weights/mask_rcnn_coco.h5`,
   depth_segmentation with `semantic_instance_segmentation/enable: true`, and gsm_node with
   `enable_semantic_instance_segmentation: true`. All visualizers are off.
   `docker/gpu/run_semantic.sh` works like the CPU demo, with these additions:
   - it waits until Mask R-CNN has loaded its weights;
   - `monitor.py` records every `/mask_rcnn/result`;
   - after the bag it calls `generate_mesh`, `extract_instances` and `get_list_semantic_instances`;
   - `summarize.py` prints `[gpu] RESULT: PASS|FAIL`.

   `SCENE=scenenn` plays `scenenn_231.bag` the way upstream `scenenn_dataset.launch` does: all
   topics, rate 0.2, `scenenn.yaml` (1 cm voxels).
4. First office run: the pipeline worked (23 semantic instances). `monitor.py` read its
   `~output_dir` param before `init_node`, so `detections.json` was not written. I fixed that,
   and fixed the double count of detect times caused by the `-stdout.log` copy.
5. Data: the Research Collection item also holds `scenenn_231.zip`: 3,677,012,908 B,
   MD5 c3ea870f… (matches), about 1.5-2 MB/s, about 27 min. It unzips to `scenenn_231.bag`:
   7.9 GB, 186 s, `/camera/{rgb,depth}/{image_raw,camera_info}` at 30 Hz, plus `/tf`.
   The SceneNN annotation for 231 is still served at `https://hkust-vgd.ust.hk/scenenn/main/231/`
   (`231.ply` with per-vertex instance labels, 1.79 M vertices; `231.xml` with label names).
6. **Paper's evaluation (Table I).** The paper reports per-class AP at IoU 0.5 on 9 classes:
   bed, chair, sofa, table, books, refrigerator, television, toilet, bag. It uses 10 SceneNN
   sequences (011, 016, 030, 061, 078, 086, 096, 206, 223, 255), and sequence 231 is not one of
   them. Only 231 is distributed as a ready bag. The others would need the raw SceneNN data
   converted with scenenn_to_rosbag, and the authors' evaluation code is not released.
   `docker/gpu/eval_scenenn_ap.py` re-implements the protocol as described:
   - GT instances: the xml names with trailing digits stripped, mapped exactly onto the 9
     classes. "monitor" counts as television, "backpack" as bag and "refregirator" as
     refrigerator. "desk" is not counted as table unless `--desk-as-table` is given.
   - Predictions: the `extract_instances` PLYs, with the COCO class from
     `get_list_semantic_instances`.
   - Masks: each GT mesh vertex takes the nearest predicted-instance vertex within 5 cm.
   - AP: VOC-style, with predictions ranked by size (no scores are kept in the map).
7. All GPU runs used `--gpus all --cpus=3`. I checked `nvidia-smi` every 30-50 s: only my own
   mask_rcnn process was on the GPU, the temperature stayed between 45 and 57 °C, utilization
   was 0-91 % (mostly <20 %), and memory use was about 2.5 GB.
8. Control run: the geometric CPU demo with the same `--cpus=3` cap (60 s of the office bag)
   integrated 61 frames at 1.6 s per frame. The first run, without a CPU cap, integrated 317
   frames at 74 ms per frame. So the slow integration in the GPU runs comes from the CPU quota,
   not from the semantic mode.

**Results**

SceneNN 231, whole bag at rate 0.2 (943 s wall):
```
integrate_frame_pointclouds	    586	378.260566	(00.645496 +- 00.843874)
label_propagation          	    586	23.642732	(00.040346 +- 00.334712)
merge_segments             	     74	27.979287	(00.378098 +- 00.589726)
[gpu] Mask R-CNN results: 2265 (with >=1 detection: 2117), detections: 7857
[gpu] Mask R-CNN detect() time per image: median 112 ms, mean 366 ms (n=2265)
[gpu] detections by class (top 15): {'chair': 2707, 'tv': 1643, 'book': 770, 'suitcase': 340, 'keyboard': 297, ...}
[gpu] frames integrated: 586; wall time 943 s; merged mesh vertices: 4462740
[gpu] semantic instances in map: 71; by class: {'chair': 28, 'tv': 11, 'refrigerator': 7, 'suitcase': 5, 'dining table': 4, 'mouse': 3, ...}
[gpu] instance PLYs saved (extract_instances): 50
[gpu] RESULT: PASS
```
AP evaluation against the SceneNN 231 annotation:
```
[eval] predicted instance vertices: 1193508 (50 instances); median distance to GT mesh 0.006 m, 99% within 0.05 m
[eval] chair        GT  5 pred 19 best IoUs [0.65, 0.78, 0.31, 0.68, 0.47, 0.0, ...] AP 55.0
[eval] table        GT  1 pred  3 best IoUs [0.0, 0.0, 0.0] AP 0.0
[eval] refrigerator GT  1 pred  5 best IoUs [0.0, 0.0, 0.74, 0.0, 0.0] AP 33.3
[eval] television   GT  9 pred  9 best IoUs [0.72, 0.81, 0.48, 0.71, 0.98, 0.78, 0.98, 0.9, 0.72] AP 81.5
[eval] bag          GT  1 pred  3 best IoUs [0.0, 0.77, 0.0] AP 50.0
[eval] mAP over 5 GT classes: 44.0
```
- Sensitivity of the mAP to the method choices:
  - association radius 2 cm: mAP 43.4;
  - association radius 10 cm: mAP 54.2 (the bag AP becomes 100);
  - `--desk-as-table`: mAP unchanged (best desk IoU 0.46).
- The predicted instances lie on the GT mesh: median distance 6 mm. So the bag's world frame
  is the SceneNN mesh frame, and no alignment was needed.

| | this run | paper (Table I/II) |
|---|---|---|
| mAP@0.5, 9 classes | 44.0 on SceneNN 231 (5 classes present) | 20.0-79.6 on 10 other sequences, mean 52.4 (Pham et al.: mean 43.0) |
| Mask R-CNN per image | 112 ms median (RTX 3090, TF 1.15) | 407 ms (Quadro M2200) |
| map integration per frame | 645 ms mean (1 cm voxels, 3-CPU quota) | 276 ms (8-core Xeon) |
| system rate | 586 of the 5499 bag frames integrated, bag played at rate 0.2 (0.62 integrated frames/s wall) | ~1 Hz |

ASL office floor, default 60 s at rate 0.4, both cameras (`:gpu` default CMD):
```
integrate_frame_pointclouds	     49	105.176778	(02.146465 +- 01.455169)
[gpu] Mask R-CNN results: 190 (with >=1 detection: 142), detections: 429
[gpu] Mask R-CNN detect() time per image: median 518 ms (CPU-bound post-processing under the 3-CPU quota with two cameras)
[gpu] detections by class (top 15): {'refrigerator': 105, 'person': 75, 'chair': 42, 'car': 34, 'book': 32, ...}
[gpu] frames integrated: 49; wall time 162 s; merged mesh vertices: 1094742
[gpu] semantic instances in map: 34; by class: {'refrigerator': 12, 'tv': 4, 'book': 3, ...}
[gpu] RESULT: PASS
```
The paper shows the office floor only qualitatively. Here COCO's "refrigerator" fires on
cabinets and whiteboards, a known open-set effect. The unknown objects stay as geometric
segments without a class.

**Result change.** The result goes from `partial` to `success`. The semantic, instance-aware
mode (the paper's contribution) now runs end to end on the GPU with the released weights, on
both of the authors' datasets. A quantitative AP comparison is now available: on the released
SceneNN sequence it falls within the range of the paper's per-sequence values. Remaining caveats:
- The AP comes from my own re-implementation of the protocol (no official code).
- It covers one sequence that is not in Table I. The 10 Table I sequences were not re-scored,
  because their bags are not distributed.
- Runs were throttled to 3 CPUs, so integration is slower than in the paper.
- 21 of the 71 instances produced empty PLYs ("Failed to output mesh as PLY"), so the evaluation
  used 50 instances.

**How to reproduce (GPU)**
```
git clone --recurse-submodules -b osrr-replication https://github.com/OpenSourceRoboticsRepos/ethz-asl__voxblox-plusplus.git
cd ethz-asl__voxblox-plusplus
docker build --progress=plain -t osrr/ethz-asl__voxblox-plusplus:demo .
docker build --progress=plain -f docker/Dockerfile.gpu -t osrr/ethz-asl__voxblox-plusplus:gpu .
# weights: https://github.com/matterport/Mask_RCNN/releases/download/v2.0/mask_rcnn_coco.h5 -> <weights>/
#   (downloaded automatically if /weights is writable and empty)
# office bag, 60 s (bag auto-downloaded into <data> if missing):
docker run --rm --gpus all --cpus=3 --name osrr_vpp_gpu -e ROS_MASTER_PORT=11765 \
    -v <data>:/data -v <weights>:/weights osrr/ethz-asl__voxblox-plusplus:gpu
# SceneNN 231: put scenenn_231.zip (Research Collection bitstream 149906c1-d8a5-43e9-a26e-f4727eb095ec) in <data>
docker run --rm --gpus all --cpus=3 --name osrr_vpp_gpu -e ROS_MASTER_PORT=11765 -e SCENE=scenenn -e PLAY_SECONDS=190 \
    -v <data>:/data -v <weights>:/weights osrr/ethz-asl__voxblox-plusplus:gpu
# AP vs annotation (231.ply + 231.xml from https://hkust-vgd.ust.hk/scenenn/main/231/ in <gt>):
docker run --rm -e NVIDIA_VISIBLE_DEVICES=void -v <data>:/data -v <gt>:/gt:ro osrr/ethz-asl__voxblox-plusplus:gpu \
    python3 /vpp_docker/gpu/eval_scenenn_ap.py /data/out_gpu_scenenn /gt
```
Outputs go to `<data>/out_gpu_<scene>/`: `detections.json`, `semantic_instances.yaml`,
`vpp_instances/*.ply`, `merged_vpp_mesh.ply`, `metrics_gpu.json`, and the node logs. The
CPU-only geometric path is unchanged. Scratch logs: `build_rerun_cpu.log`, `build_gpu*.log`,
`run_gpu_office60b.log`, `run_gpu_scenenn.log`, `run_cpu3_geom60.log` and `eval_scenenn_231.log`.

## Maintenance (2026-12-20)

- The GHCR image build (GitHub Actions, osrr-docker.yml) failed at the first `apt-get update`: the base image's ROS apt source, http://snapshots.ros.org/noetic/final/ubuntu, now answers 403 Forbidden. The Dockerfile now removes that source right after `FROM` and uses http://packages.ros.org/ros/ubuntu (focal) with the current ROS signing key (ros/rosdistro `ros.key`). Nothing else changed; the result above is unchanged.
- CI result: GitHub Actions run 50679674835 succeeded; image pushed to ghcr.io/opensourceroboticsrepos/ethz-asl__voxblox-plusplus:demo.
