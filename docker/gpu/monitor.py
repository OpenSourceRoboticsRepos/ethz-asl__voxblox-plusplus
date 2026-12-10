#!/usr/bin/env python3
"""Record every Mask R-CNN result (stamp, classes, scores, latency in sim time) and write
<out>/detections.json on shutdown."""
import json
import time
import os
import rospy
from mask_rcnn_ros.msg import Result

dets = []


def on_result(m):
    dets.append({'stamp': m.header.stamp.to_sec(), 'frame': m.header.frame_id,
                 'wall': time.time(), 'latency_s': (rospy.Time.now() - m.header.stamp).to_sec(),
                 'classes': list(m.class_names), 'scores': [round(float(s), 3) for s in m.scores]})


rospy.init_node('monitor')
out = rospy.get_param('~output_dir', '/data/out_gpu')
rospy.Subscriber('/mask_rcnn/result', Result, on_result, queue_size=50)
rospy.on_shutdown(lambda: json.dump(dets, open(os.path.join(out, 'detections.json'), 'w'), indent=1))
rospy.spin()
