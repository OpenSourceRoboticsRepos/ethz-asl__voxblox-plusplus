# CLAUDE.md

## What this is
Voxblox++ (Grinvald et al., RA-L 2019, "Volumetric Instance-Aware Semantic Mapping and 3D Object
Discovery"): incremental, object-centric volumetric mapping from a localized RGB-D camera. Each
frame is segmented (geometric convexity-based depth segmentation, optionally fused with Mask R-CNN
instance masks); the per-frame segments are integrated into a TSDF map extended with a label layer
(the "global segment map", GSM), where segment labels are propagated/merged across frames
(pairwise confidence merging) and, with semantics on, instance and class labels are fused.

## Layout
- `global_segment_map/` (C++ library, catkin): `LabelTsdfMap`, `LabelTsdfIntegrator`
  (label propagation, `decideLabelPointClouds`, `mergeLabels`), `SemanticInstanceLabelFusion`,
  label/instance/semantic mesh integrators, PCL visualizer.
- `global_segment_map_node/` (package `gsm_node`): ROS node `gsm_node` (`src/controller.cpp`).
  Subscribes `segment_point_cloud_topic` (`/depth_segmentation_node/object_segment`), integrates
  a frame when the segment timestamp changes, looks up TF `segment frame -> world_frame_id`.
  Services: `generate_mesh`, `save_segments_as_mesh` (PLY per label into `./gsm_segments/`),
  `extract_instances`, `get_list_semantic_instances`, `get_scene_pointcloud`, `reset_map`, ...
  Config: `cfg/default.yaml` + per-scene yaml; launch files in `launch/`
  (`vpp_pipeline.launch` = mask_rcnn_ros + depth_segmentation + gsm_node).
- `voxblox/`: git submodule (ethz-asl/voxblox @ 0ceaf9f) - empty in this checkout.
- Other deps via `voxblox-plusplus_https.rosinstall` (wstool): depth_segmentation,
  mask_rcnn_ros (python TF/Keras network), vpp_msgs, minkindr(_ros), *_catkin wrappers.

## Build (upstream way)
ROS Kinetic/Melodic catkin workspace, `wstool merge` the rosinstall,
`catkin build mask_rcnn_ros depth_segmentation gsm_node`. opencv3_catkin and pcl_catkin build
OpenCV 3.4.2(+contrib) and PCL 1.10.1 from source.

## Run (upstream way)
`roslaunch gsm_node asl_office_floor_dataset.launch bag_file:=/path/asl_office_floor.bag`
(or `scenenn_dataset.launch`). Data: ETH Research Collection doi:10.3929/ethz-c-000788341
(`asl_office_floor.zip` 1.8 GB, `scenenn_231.zip` 3.7 GB; old robotics.ethz.ch URLs are dead).

## Docker (replication)
- `Dockerfile`: ROS Noetic (focal). voxblox cloned at the submodule commit; deps from the
  rosinstall; `docker/stubs/{opencv3_catkin,pcl_catkin}` replace the source builds with system
  OpenCV 4.2 + contrib (rgbd module) and PCL 1.10; a sed adds the OpenCV-4 C-API headers to
  depth_segmentation. Built with `-j3`.
- `docker/run_demo.sh` (default CMD): downloads/unzips `asl_office_floor.bag` into `/data`,
  runs `docker/vpp_geometric.launch` (depth_segmentation geometric-only + gsm_node with
  `enable_semantic_instance_segmentation: false`, no visualizer), plays part of the bag, calls
  `generate_mesh` and `save_segments_as_mesh`, prints counts and `[demo] RESULT: PASS|FAIL`.
- Semantic mode (GPU): `docker/Dockerfile.gpu` layers on the `:demo` image (tag `:gpu`) with
  nvidia-tensorflow 1.15.5+nv22.12 (Py3.8, CUDA 11.8 wheels, sm_86), Keras 2.1.6 and Python-3
  patches for mask_rcnn_ros (`docker/gpu/patch_mask_rcnn.py`). `docker/gpu/run_semantic.sh`
  (default CMD) runs `docker/gpu/vpp_semantic.launch` (mask_rcnn + semantic depth_segmentation +
  gsm_node) on the office bag (default) or `SCENE=scenenn` (scenenn_231.bag), then
  `extract_instances` / `get_list_semantic_instances`; `summarize.py` prints `[gpu] RESULT`.
  COCO weights at `/weights/mask_rcnn_coco.h5`. `docker/gpu/eval_scenenn_ap.py` computes a
  best-effort 3D instance AP vs the SceneNN 231 annotation (the authors' eval code is unreleased).
- ROS master port via `ROS_MASTER_PORT` (default 11509).

```
docker build --progress=plain -t osrr/ethz-asl__voxblox-plusplus:demo .
docker run --rm --name osrr_vpp -e ROS_DOMAIN_ID=209 -e ROS_MASTER_PORT=11509 \
    -v /path/to/cache:/data osrr/ethz-asl__voxblox-plusplus:demo
docker build --progress=plain -f docker/Dockerfile.gpu -t osrr/ethz-asl__voxblox-plusplus:gpu .
docker run --rm --gpus all --cpus=3 --name osrr_vpp_gpu -e ROS_MASTER_PORT=11765 \
    -v /path/to/cache:/data -v /path/to/weights:/weights osrr/ethz-asl__voxblox-plusplus:gpu
```

<!-- osrr-prebuilt-image -->
- Prebuilt image (instead of building): the fork's GitHub Actions workflow (`.github/workflows/osrr-docker.yml`)
  builds this Dockerfile on every push to `osrr-replication` and publishes it as a public package (linux/amd64):
  `docker pull ghcr.io/opensourceroboticsrepos/ethz-asl__voxblox-plusplus:demo`
  `docker tag ghcr.io/opensourceroboticsrepos/ethz-asl__voxblox-plusplus:demo osrr/ethz-asl__voxblox-plusplus:gpu`
  then use the same `docker run` command as above. The demo itself still runs locally (data/GPU as noted above).
