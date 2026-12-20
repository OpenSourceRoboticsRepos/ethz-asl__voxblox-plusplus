# Voxblox++ (RA-L 2019, "Volumetric Instance-Aware Semantic Mapping and 3D Object Discovery")
# ROS 1 Noetic catkin workspace: gsm_node (global segment map) + depth_segmentation (geometric
# RGB-D segmentation) + mask_rcnn_ros (messages only; the Mask R-CNN network is NOT run here).
#
# Build (from the repo root):
#   docker build --progress=plain -t osrr/ethz-asl__voxblox-plusplus:demo .
#
# Demo (CPU only, geometric-only Voxblox++ mode, i.e. semantic instance segmentation off):
# downloads the authors' asl_office_floor.zip (1.8 GB, ETH Research Collection) into /data if
# missing (mount a host dir to cache it), plays the first PLAY_SECONDS of the bag through
# depth_segmentation -> gsm_node, then saves the merged mesh + one PLY per segment and prints
# the number of integrated frames / segments / labels and a RESULT line:
#   docker run --rm --name osrr_vpp -e ROS_DOMAIN_ID=209 -e ROS_MASTER_PORT=11509 \
#       -v /path/to/cache:/data osrr/ethz-asl__voxblox-plusplus:demo
#   (env: PLAY_SECONDS=60, PLAY_RATE=0.4, START_SECONDS=0, CAMERA=both|ps_front|ps_table)
#
# Outputs land in /data/out: merged_vpp_mesh.ply, gsm_segments/*.ply, vpp_nodes.log.
# Whole bag (307 s, ~15 min wall): -e PLAY_SECONDS=310.
# Interactive shell:
#   docker run --rm -it osrr/ethz-asl__voxblox-plusplus:demo bash

FROM ros:noetic-ros-base-focal

# snapshots.ros.org (the apt source of this EOL ROS base image) answers 403 Forbidden since
# Dec 2026: drop it and use packages.ros.org with the current ROS signing key.
RUN for f in $(grep -rl 'snapshots.ros.org' /etc/apt/sources.list.d/ || true); do rm -f "$f"; done \
    && apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends curl ca-certificates \
    && curl -fsSL https://raw.githubusercontent.com/ros/rosdistro/master/ros.key \
       -o /usr/share/keyrings/ros-archive-keyring.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/ros-archive-keyring.gpg] http://packages.ros.org/ros/ubuntu focal main" \
       > /etc/apt/sources.list.d/ros-latest.list \
    && rm -rf /var/lib/apt/lists/*

ENV DEBIAN_FRONTEND=noninteractive
SHELL ["/bin/bash", "-c"]

RUN apt-get update && apt-get install -y --no-install-recommends \
        python3-wstool python3-catkin-tools git curl ca-certificates unzip \
        autoconf automake libtool dh-autoreconf protobuf-compiler libprotobuf-dev \
        libgoogle-glog-dev libgflags-dev ros-noetic-cmake-modules \
        libopencv-dev libopencv-contrib-dev libpcl-dev \
        ros-noetic-cv-bridge ros-noetic-image-transport ros-noetic-interactive-markers \
        ros-noetic-pcl-conversions ros-noetic-pcl-ros ros-noetic-tf ros-noetic-tf-conversions \
        ros-noetic-eigen-conversions ros-noetic-rviz ros-noetic-rosbag ros-noetic-rosservice \
        ros-noetic-dynamic-reconfigure ros-noetic-message-generation ros-noetic-std-srvs \
        ros-noetic-visualization-msgs ros-noetic-geometry-msgs \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /catkin_ws
COPY . /catkin_ws/src/voxblox-plusplus
# voxblox is a git submodule pinned at 0ceaf9f (May 2019). The other dependencies come from the
# upstream rosinstall, minus: opencv3_catkin / pcl_catkin (replaced by docker/stubs/*, which
# export the system OpenCV 4.2+contrib and PCL 1.10 instead of compiling them from source),
# approxmvbb_catkin (disabled in gsm_node's CMakeLists), numpy_eigen /
# catkin_boost_python_buildtool (not needed by any built package). protobuf_catkin is added
# because voxblox's package.xml requires it.
RUN cd src/voxblox-plusplus && rm -rf voxblox && git clone https://github.com/ethz-asl/voxblox.git \
    && git -C voxblox checkout 0ceaf9f8889754cc6edecf3ee67f942a3dbcce8e \
    && python3 - <<'PY'
import yaml
d = yaml.safe_load(open('/catkin_ws/src/voxblox-plusplus/voxblox-plusplus_https.rosinstall'))
skip = ('opencv3_catkin', 'pcl_catkin', 'approxmvbb_catkin', 'numpy_eigen', 'catkin_boost_python_buildtool')
d = [e for e in d if e['git']['local-name'] not in skip]
d.append({'git': {'local-name': 'protobuf_catkin', 'uri': 'https://github.com/ethz-asl/protobuf_catkin.git'}})
yaml.safe_dump(d, open('/tmp/deps.rosinstall', 'w'))
PY
RUN cd src && wstool init . /tmp/deps.rosinstall && wstool update -j4 \
    && for d in */ voxblox-plusplus/voxblox/; do (cd $d && [ -d .git ] && echo "$d $(git rev-parse --short HEAD)"); done | tee /catkin_ws/dep_commits.txt

# OpenCV 4 compatibility for depth_segmentation (written for OpenCV 3): the C API constants
# CV_BGR2GRAY / CV_FILLED / CV_CHAIN_APPROX_NONE now live in the *_c.h headers.
RUN f=src/depth_segmentation/depth_segmentation/include/depth_segmentation/depth_segmentation.h \
    && sed -i 's|#include <opencv2/rgbd.hpp>|#include <opencv2/rgbd.hpp>\n#include <opencv2/imgproc/imgproc_c.h>\n#include <opencv2/imgproc/types_c.h>|' $f \
    && grep -n opencv2 $f

ENV MAKEFLAGS=-j3
RUN source /opt/ros/noetic/setup.bash \
    && catkin init && catkin config --extend /opt/ros/noetic --merge-devel \
        --cmake-args -DCMAKE_BUILD_TYPE=Release -DCMAKE_CXX_STANDARD=14 \
    && catkin build --no-status -j3 mask_rcnn_ros depth_segmentation gsm_node 2>&1 | tail -n 80 \
    && ls /catkin_ws/devel/lib/gsm_node/gsm_node /catkin_ws/devel/lib/depth_segmentation/depth_segmentation_node

COPY docker /vpp_docker
RUN chmod +x /vpp_docker/*.sh
ENTRYPOINT ["/vpp_docker/entrypoint.sh"]
CMD ["/vpp_docker/run_demo.sh"]
