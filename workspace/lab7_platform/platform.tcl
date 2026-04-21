# 
# Usage: To re-create this platform project launch xsct with below options.
# xsct C:\Users\giris\Desktop\lab_7\workspace\lab7_platform\platform.tcl
# 
# OR launch xsct and run below command.
# source C:\Users\giris\Desktop\lab_7\workspace\lab7_platform\platform.tcl
# 
# To create the platform in a different location, modify the -out option of "platform create" command.
# -out option specifies the output directory of the platform project.

platform create -name {lab7_platform}\
-hw {C:\Users\giris\Desktop\lab_7\mb_block_7_wrapper.xsa}\
-proc {microblaze_0} -os {standalone} -out {C:/Users/giris/Desktop/lab_7/workspace}

platform write
platform generate -domains 
platform active {lab7_platform}
platform generate
platform config -updatehw {C:/Users/giris/Desktop/lab_7/mb_block_7_wrapper.xsa}
platform generate -domains 
platform config -updatehw {C:/Users/giris/Desktop/lab_7/mb_block_7_wrapper.xsa}
platform generate -domains 
platform active {lab7_platform}
platform config -updatehw {C:/Users/giris/Desktop/lab_7/mb_block_7_wrapper.xsa}
platform generate
platform active {lab7_platform}
platform generate -domains 
