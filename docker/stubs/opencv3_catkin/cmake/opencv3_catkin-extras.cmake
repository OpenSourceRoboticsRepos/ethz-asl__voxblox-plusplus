# System OpenCV 4.2 (+ libopencv-contrib-dev for the rgbd module) instead of OpenCV 3.4.2 from source.
find_package(OpenCV REQUIRED)
list(APPEND opencv3_catkin_INCLUDE_DIRS ${OpenCV_INCLUDE_DIRS})
list(APPEND opencv3_catkin_LIBRARIES ${OpenCV_LIBS})
