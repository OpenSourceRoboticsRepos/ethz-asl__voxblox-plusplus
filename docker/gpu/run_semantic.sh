#!/bin/bash
# Voxblox++ semantic (instance-aware) mapping with Mask R-CNN on the GPU, headless.
# SCENE=asl_office_floor (default; both Primesense cameras remapped onto /camera/*, as upstream
# asl_office_floor_dataset.launch) or SCENE=scenenn (/data/scenenn_231.bag, as upstream
# scenenn_dataset.launch). env: PLAY_SECONDS PLAY_RATE START_SECONDS CAMERA OUT_DIR
set -u
set --; source /catkin_ws/devel/setup.bash
DATA=${DATA_DIR:-/data}; SCENE=${SCENE:-asl_office_floor}
OUT=${OUT_DIR:-$DATA/out_gpu_$SCENE}; mkdir -p "$OUT"
PLAY_SECONDS=${PLAY_SECONDS:-60}; START_SECONDS=${START_SECONDS:-0}; CAMERA=${CAMERA:-both}
WEIGHTS=/weights/mask_rcnn_coco.h5
WEIGHTS_URL=https://github.com/matterport/Mask_RCNN/releases/download/v2.0/mask_rcnn_coco.h5

echo "[gpu] step 1/4: weights + dataset"
if [ ! -s "$WEIGHTS" ]; then
  curl -fL -o "$WEIGHTS" "$WEIGHTS_URL" || { echo "[gpu] RESULT: FAIL (mount mask_rcnn_coco.h5 at $WEIGHTS)"; exit 1; }
fi
ls -l "$WEIGHTS"
if [ "$SCENE" = scenenn ]; then
  BAG=$DATA/scenenn_231.bag; PLAY_RATE=${PLAY_RATE:-0.2}
  [ -s "$BAG" ] || unzip -o -j -d "$DATA" "$DATA/scenenn_231.zip" '*.bag' || { echo "[gpu] RESULT: FAIL (no $BAG)"; exit 1; }
else
  BAG=$DATA/asl_office_floor.bag; PLAY_RATE=${PLAY_RATE:-0.4}
  if [ ! -s "$BAG" ]; then
    ZIP_URL=https://www.research-collection.ethz.ch/server/api/core/bitstreams/ebd7060a-6463-4f78-812e-3e16a744e893/content
    curl -fL -C - -o "$DATA/asl_office_floor.zip" "$ZIP_URL" && unzip -o -d "$DATA" "$DATA/asl_office_floor.zip" asl_office_floor.bag \
      || { echo "[gpu] RESULT: FAIL (dataset)"; exit 1; }
  fi
fi
rosbag info "$BAG" | sed -n '1,12p;/topics:/,$p' | head -n 40
python3 -c "import tensorflow as tf; print('[gpu] TF', tf.__version__, 'GPU available:', tf.test.is_gpu_available())" 2>/dev/null

echo "[gpu] step 2/4: mask_rcnn + depth_segmentation (semantic) + gsm_node, scene=$SCENE, ${PLAY_SECONDS}s from t=${START_SECONDS}s at rate $PLAY_RATE"
RUN=$OUT/ros_home; rm -rf "$RUN"; mkdir -p "$RUN"
export ROS_HOME=$RUN
LOG=$OUT/vpp_nodes.log
roscore -p "$ROS_MASTER_PORT" >/dev/null 2>&1 & CORE=$!
sleep 4
roslaunch /vpp_docker/gpu/vpp_semantic.launch scene_name:=$SCENE > "$LOG" 2>&1 & LAUNCH=$!
for i in $(seq 60); do rosservice list 2>/dev/null | grep -q /gsm_node/generate_mesh && break; sleep 1; done
# Mask R-CNN subscribes to its input only after the weights are loaded.
for i in $(seq 240); do rostopic info /camera/rgb/image_raw 2>/dev/null | grep -q "/mask_rcnn" && break; sleep 1; done
if ! rostopic info /camera/rgb/image_raw 2>/dev/null | grep -q "/mask_rcnn"; then
  tail -n 40 $RUN/log/latest/mask_rcnn*.log; echo "[gpu] RESULT: FAIL (mask_rcnn node not up)"
  kill -INT $LAUNCH $CORE; wait; exit 1
fi
echo "[gpu] pipeline up"
python3 /vpp_docker/gpu/monitor.py _output_dir:=$OUT __name:=monitor & MON=$!
sleep 2
T0=$(date +%s)
if [ "$SCENE" = scenenn ]; then
  TOPICS=(); REMAPS=()   # upstream scenenn_dataset.launch plays the whole bag (topics already on /camera/*)
else
  CAMS=(ps_front ps_table); [ "$CAMERA" != both ] && CAMS=($CAMERA)
  TOPICS=(/tf); REMAPS=()
  for c in "${CAMS[@]}"; do
    for t in rgb/image_raw rgb/camera_info depth_registered/image_raw depth_registered/camera_info; do
      TOPICS+=(/$c/$t); REMAPS+=(/$c/$t:=/camera/${t/depth_registered/depth})
    done
  done
fi
TOPIC_ARGS=(); [ ${#TOPICS[@]} -gt 0 ] && TOPIC_ARGS=(--topics "${TOPICS[@]}")
rosbag play -q --clock -r "$PLAY_RATE" -s "$START_SECONDS" -u "$PLAY_SECONDS" "$BAG" \
  "${TOPIC_ARGS[@]}" "${REMAPS[@]}"
prev=-1
for i in $(seq 120); do
  n=$(grep -c "Integrating frame n\." "$LOG"); [ "$n" = "$prev" ] && break; prev=$n; sleep 5
done
T1=$(date +%s)
nvidia-smi --query-gpu=temperature.gpu,utilization.gpu,memory.used --format=csv,noheader 2>/dev/null | sed 's/^/[gpu] nvidia-smi: /'

echo "[gpu] step 3/4: generate_mesh, extract_instances, get_list_semantic_instances"
timeout 600 rosservice call /gsm_node/generate_mesh
timeout 600 rosservice call /gsm_node/extract_instances
timeout 120 rosservice call /gsm_node/get_list_semantic_instances > $OUT/semantic_instances.yaml
sleep 2
kill -INT $MON; wait $MON 2>/dev/null
cp $RUN/log/latest/mask_rcnn*.log $OUT/ 2>/dev/null
kill -INT $LAUNCH; wait $LAUNCH 2>/dev/null; kill -INT $CORE; wait $CORE 2>/dev/null

echo "[gpu] step 4/4: summary"
MESH=$RUN/merged_vpp_mesh.ply; NVERT=0
[ -s "$MESH" ] && NVERT=$(head -c 2000 "$MESH" | grep -a "element vertex" | awk '{print $3}') && mv "$MESH" "$OUT/"
rm -rf "$OUT/vpp_instances"; [ -d $RUN/vpp_instances ] && mv $RUN/vpp_instances "$OUT/"
NINSTPLY=$(ls "$OUT"/vpp_instances/*.ply 2>/dev/null | wc -l)
NFR=$(grep -c "Integrating frame n\." "$LOG")
echo "----- last timing table printed by gsm_node:"
awk '/Timings:/{buf=""; p=1} p{buf=buf"\n"$0} END{print buf}' "$LOG" | grep -E "SM Timing|integrate_frame|label_propagation|compute_label|merge_segments" | head -n 8
python3 /vpp_docker/gpu/summarize.py "$OUT" "$NFR" "$NVERT" "$NINSTPLY" "$((T1-T0))"
