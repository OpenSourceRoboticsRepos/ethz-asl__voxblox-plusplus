#!/bin/bash
# Voxblox++ headless demo (CPU, geometric-only mode) on the authors' ASL office floor bag.
set -u
set --; source /catkin_ws/devel/setup.bash
DATA=${DATA_DIR:-/data}; OUT=$DATA/out; mkdir -p "$OUT"
ZIP_URL=${ZIP_URL:-https://www.research-collection.ethz.ch/server/api/core/bitstreams/ebd7060a-6463-4f78-812e-3e16a744e893/content}
ZIP_BYTES=1834709882
PLAY_SECONDS=${PLAY_SECONDS:-60}; PLAY_RATE=${PLAY_RATE:-0.4}; START_SECONDS=${START_SECONDS:-0}
CAMERA=${CAMERA:-both}
BAG=$DATA/asl_office_floor.bag

echo "[demo] step 1/3: dataset (asl_office_floor.zip, 1.8 GB -> 6.3 GB bag)"
if [ ! -s "$BAG" ]; then
  ZIP=$DATA/asl_office_floor.zip
  if [ ! -s "$ZIP" ] || [ "$(stat -c %s "$ZIP")" -lt "$ZIP_BYTES" ]; then
    curl -fL -C - -o "$ZIP" "$ZIP_URL" || { echo "[demo] RESULT: FAIL (download)"; exit 1; }
  fi
  unzip -o -d "$DATA" "$ZIP" asl_office_floor.bag || { echo "[demo] RESULT: FAIL (unzip)"; exit 1; }
fi
rosbag info "$BAG" | head -n 40

echo "[demo] step 2/3: depth_segmentation + gsm_node on $CAMERA, ${PLAY_SECONDS}s of bag from t=${START_SECONDS}s at rate $PLAY_RATE"
RUN=$OUT/ros_home; rm -rf "$RUN"; mkdir -p "$RUN"
export ROS_HOME=$RUN     # gsm_node writes merged_vpp_mesh.ply and gsm_segments/ into its cwd = ROS_HOME
LOG=$OUT/vpp_nodes.log
roscore -p "$ROS_MASTER_PORT" >/dev/null 2>&1 & CORE=$!
sleep 4
roslaunch /vpp_docker/vpp_geometric.launch > "$LOG" 2>&1 & LAUNCH=$!
for i in $(seq 60); do rosservice list 2>/dev/null | grep -q /gsm_node/generate_mesh && break; sleep 1; done
rosservice list 2>/dev/null | grep -q /gsm_node/generate_mesh || { cat "$LOG"; echo "[demo] RESULT: FAIL (gsm_node did not start)"; exit 1; }
T0=$(date +%s)
# Upstream asl_office_floor_dataset.launch remaps both Primesense cameras onto /camera/*;
# CAMERA=ps_front or ps_table plays only one of them.
CAMS=(ps_front ps_table); [ "$CAMERA" != both ] && CAMS=($CAMERA)
TOPICS=(/tf); REMAPS=()
for c in "${CAMS[@]}"; do
  for t in rgb/image_raw rgb/camera_info depth_registered/image_raw depth_registered/camera_info; do
    TOPICS+=(/$c/$t); REMAPS+=(/$c/$t:=/camera/${t/depth_registered/depth})
  done
done
rosbag play -q --clock -r "$PLAY_RATE" -s "$START_SECONDS" -u "$PLAY_SECONDS" "$BAG" \
  --topics "${TOPICS[@]}" "${REMAPS[@]}"
# Let gsm_node drain the queued segments (it integrates a frame when the next one arrives).
prev=-1
for i in $(seq 120); do
  n=$(grep -c "Integrating frame n\." "$LOG"); [ "$n" = "$prev" ] && break; prev=$n; sleep 5
done
T1=$(date +%s)

echo "[demo] step 3/3: generate_mesh + save_segments_as_mesh"
timeout 600 rosservice call /gsm_node/generate_mesh
timeout 600 rosservice call /gsm_node/save_segments_as_mesh
sleep 2
kill -INT $LAUNCH; wait $LAUNCH 2>/dev/null; kill -INT $CORE; wait $CORE 2>/dev/null

NFR=$(grep -c "Integrating frame n\." "$LOG")
NSEG=$(grep "Integrated .* pointclouds" "$LOG" | awk '{for(i=1;i<=NF;i++) if($i=="Integrated") s+=$(i+1)} END{print s+0}')
echo "----- last timing table printed by gsm_node:"
awk '/Timings:/{buf=""; p=1} p{buf=buf"\n"$0} END{print buf}' "$LOG" | head -n 40
echo "----- integration log (last frame):"
grep -E "Integrating frame n\.|Decided labels|Integrated .* pointclouds|The map contains|Merged segments" "$LOG" | tail -n 5
MESH=$RUN/merged_vpp_mesh.ply; NVERT=0; NFACE=0
if [ -s "$MESH" ]; then
  NVERT=$(head -c 2000 "$MESH" | grep -a "element vertex" | awk '{print $3}')
  NFACE=$(head -c 2000 "$MESH" | grep -a "element face" | awk '{print $3}')
  mv "$MESH" "$OUT/"
fi
NPLY=$(ls "$RUN"/gsm_segments/*.ply 2>/dev/null | wc -l)
[ "$NPLY" -gt 0 ] && rm -rf "$OUT/gsm_segments" && mv "$RUN/gsm_segments" "$OUT/"
echo "[demo] frames integrated: $NFR; segment point clouds integrated: $NSEG; wall time $((T1-T0)) s"
echo "[demo] map labels (segments saved as PLY): $NPLY; merged mesh: vertices=$NVERT faces=$NFACE ($OUT/merged_vpp_mesh.ply)"
if [ "$NFR" -gt 0 ] && [ "${NVERT:-0}" -gt 0 ] && [ "$NPLY" -gt 0 ]; then
  echo "[demo] RESULT: PASS"; exit 0
else
  tail -n 40 "$LOG"; echo "[demo] RESULT: FAIL"; exit 1
fi
