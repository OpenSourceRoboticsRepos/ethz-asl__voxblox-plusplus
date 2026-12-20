# System PCL 1.10 (same major/minor as pcl_catkin's pcl-1.10.1) instead of building it from source.
find_package(PCL REQUIRED)
list(APPEND pcl_catkin_INCLUDE_DIRS ${PCL_INCLUDE_DIRS})
list(APPEND pcl_catkin_LIBRARIES ${PCL_LIBRARIES})
add_definitions(${PCL_DEFINITIONS})
